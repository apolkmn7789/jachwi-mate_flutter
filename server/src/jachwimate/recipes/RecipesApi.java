package jachwimate.recipes;

import com.google.gson.Gson;
import com.google.gson.JsonParseException;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import java.io.IOException;
import java.sql.*;
import java.util.*;
import static java.nio.charset.StandardCharsets.UTF_8;
import static jachwimate.http.ApiResponses.*;

/** Positive identifiers are the bundled recipes; negative identifiers belong to personal recipes. */
public final class RecipesApi implements HttpHandler {
    private final Connection db;
    private final Gson json = new Gson();
    private static final int PHOTO_LIMIT = 5 * 1024 * 1024;
    private static final int BODY_LIMIT = (PHOTO_LIMIT * 4 / 3) + 256 * 1024;

    public RecipesApi(String url) throws SQLException {
        db = DriverManager.getConnection(url);
        try (var stmt = db.createStatement()) {
            stmt.execute("PRAGMA busy_timeout=5000");
            stmt.execute("""
                CREATE TABLE IF NOT EXISTS personal_recipe (
                    id INTEGER PRIMARY KEY AUTOINCREMENT, create_token TEXT NOT NULL UNIQUE,
                    body TEXT NOT NULL, photo BLOB, version INTEGER NOT NULL DEFAULT 1)
                """);
            stmt.execute("CREATE TABLE IF NOT EXISTS recipe_bookmark (recipe_id INTEGER PRIMARY KEY)");
            stmt.execute("""
                CREATE TRIGGER IF NOT EXISTS remove_recipe_bookmark AFTER DELETE ON personal_recipe
                BEGIN DELETE FROM recipe_bookmark WHERE recipe_id=-OLD.id; END
                """);
        }
    }

    record Amount(String name, double qty, String unit) {}
    record Body(String title, String description, List<Amount> needs, List<String> steps,
                int minutes, String difficulty, String video) {
        void validate() {
            if (!text(title, 120) || description == null || description.length() > 2000 ||
                needs == null || needs.isEmpty() || needs.size() > 100 ||
                steps == null || steps.isEmpty() || steps.size() > 100 ||
                minutes < 1 || minutes > 10080 || difficulty == null ||
                !Set.of("쉬움","보통","어려움").contains(difficulty)) throw new IllegalArgumentException();
            for (Amount n : needs) {
                if (n == null || !text(n.name,80) || !Double.isFinite(n.qty) || n.qty <= 0 ||
                    n.qty > 1e12 || n.unit == null || !Set.of("g","ml","개").contains(n.unit))
                    throw new IllegalArgumentException();
            }
            if (steps.stream().anyMatch(s -> !text(s, 2000))) throw new IllegalArgumentException();
            if (video != null && !video.matches("https://www\\.youtube\\.com/watch\\?v=[a-zA-Z0-9_-]{11}"))
                throw new IllegalArgumentException();
        }
    }
    record Save(Body recipe, String createToken, int version, String photo, boolean removePhoto) {}
    record Bookmark(Boolean saved) {}
    record Row(long id, Body recipe, int version, boolean hasPhoto) {}

    private static boolean text(String s, int limit) {
        return s != null && !s.isBlank() && s.length() <= limit;
    }

    private static String mediaType(byte[] bytes) {
        if (bytes.length >= 3 && bytes[0] == (byte)0xff && bytes[1] == (byte)0xd8 && bytes[2] == (byte)0xff)
            return "image/jpeg";
        byte[] png = {(byte)137,80,78,71,13,10,26,10};
        if (bytes.length >= png.length && Arrays.equals(bytes,0,png.length,png,0,png.length))
            return "image/png";
        throw new IllegalArgumentException();
    }

    private <T> T read(HttpExchange ex, int limit, Class<T> type) throws IOException {
        byte[] body = ex.getRequestBody().readNBytes(limit + 1);
        if (body.length > limit) throw new TooLarge();
        T value = json.fromJson(new String(body,UTF_8),type);
        if (value == null) throw new IllegalArgumentException();
        return value;
    }

    private static final class TooLarge extends IllegalArgumentException {}

    private void list(HttpExchange ex) throws SQLException, IOException {
        var recipes = new ArrayList<Row>();
        var bookmarks = new ArrayList<Long>();
        try (var stmt = db.createStatement()) {
            try (var r = stmt.executeQuery("SELECT id,body,version,photo IS NOT NULL FROM personal_recipe ORDER BY id DESC")) {
                while (r.next()) recipes.add(new Row(-r.getLong(1),json.fromJson(r.getString(2),Body.class),
                        r.getInt(3),r.getBoolean(4)));
            }
            try (var r = stmt.executeQuery("SELECT recipe_id FROM recipe_bookmark ORDER BY rowid DESC")) {
                while (r.next()) bookmarks.add(r.getLong(1));
            }
        }
        send(ex,200,json.toJson(Map.of("recipes",recipes,"bookmarks",bookmarks)));
    }

    private void save(HttpExchange ex,long id) throws IOException, SQLException {
        Save request = read(ex,BODY_LIMIT,Save.class);
        if (request.recipe == null) throw new IllegalArgumentException();
        request.recipe.validate();
        byte[] bytes = request.photo == null ? null : Base64.getDecoder().decode(request.photo);
        if (bytes != null) {
            if (bytes.length > PHOTO_LIMIT) throw new TooLarge();
            mediaType(bytes);
        }
        String body = json.toJson(request.recipe);
        if (id == 0) {
            if (!text(request.createToken,80)) throw new IllegalArgumentException();
            try (var insert = db.prepareStatement("INSERT INTO personal_recipe(create_token,body,photo) VALUES(?,?,?) ON CONFLICT(create_token) DO NOTHING")) {
                insert.setString(1,request.createToken);
                insert.setString(2,body);
                insert.setBytes(3,bytes);
                insert.executeUpdate();
            }
            send(ex,201,"{}");
        } else {
            try (var update = db.prepareStatement("""
                    UPDATE personal_recipe SET body=?, photo=CASE WHEN ? THEN ? ELSE photo END, version=version+1
                    WHERE id=? AND version=?
                    """)) {
                update.setString(1,body);
                update.setBoolean(2,request.removePhoto || bytes != null);
                update.setBytes(3,bytes);
                update.setLong(4,-id);
                update.setInt(5,request.version);
                int count = update.executeUpdate();
                send(ex,count==1 ? 204 : 409,"");
            }
        }
    }

    private void bookmark(HttpExchange ex,long id) throws IOException, SQLException {
        var request = read(ex,512,Bookmark.class);
        if (request.saved == null) throw new IllegalArgumentException();
        if (id < 0 && request.saved) {
            try (var exists = db.prepareStatement("SELECT id FROM personal_recipe WHERE id=?")) {
                exists.setLong(1,-id);
                try (var r = exists.executeQuery()) { if (!r.next()) { send(ex,404,"{}"); return; } }
            }
        }
        String sql = request.saved ? "INSERT OR IGNORE INTO recipe_bookmark VALUES(?)" :
                "DELETE FROM recipe_bookmark WHERE recipe_id=?";
        try (var stmt = db.prepareStatement(sql)) {
            stmt.setLong(1,id);
            stmt.executeUpdate();
        }
        send(ex,204,"");
    }

    private void photo(HttpExchange ex,long id) throws IOException, SQLException {
        try (var stmt = db.prepareStatement("SELECT photo FROM personal_recipe WHERE id=?")) {
            stmt.setLong(1,-id);
            try (var r = stmt.executeQuery()) {
                byte[] bytes = r.next() ? r.getBytes(1) : null;
                if (bytes == null) { send(ex,404,"{}"); return; }
                ex.getResponseHeaders().set("Content-Type",mediaType(bytes));
                ex.getResponseHeaders().set("Cache-Control","private, no-cache");
                ex.sendResponseHeaders(200,bytes.length);
                ex.getResponseBody().write(bytes);
            }
        }
    }

    public synchronized void handle(HttpExchange ex) throws IOException {
        try (ex) {
            if (!allowOrigin(ex)) return;
            String path = ex.getRequestURI().getPath();
            String method = ex.getRequestMethod();
            try {
                if ("OPTIONS".equals(method)) { send(ex,204,""); return; }
                if (path.equals("/api/recipes")) {
                    if (method.equals("GET")) list(ex);
                    else if (method.equals("POST")) save(ex,0);
                    else send(ex,405,"{}");
                    return;
                }
                if (!path.matches("/api/recipes/-?[1-9][0-9]*(/(bookmark|photo))?")) { send(ex,404,"{}"); return; }
                String[] parts = path.split("/");
                long id = Long.parseLong(parts[3]);
                if (parts.length == 5 && parts[4].equals("bookmark") && method.equals("PUT")) bookmark(ex,id);
                else if (parts.length == 5 && parts[4].equals("photo") && method.equals("GET")) photo(ex,id);
                else if (parts.length == 4 && id > 0) send(ex,403,"{}");
                else if (parts.length == 4 && method.equals("PUT")) save(ex,id);
                else if (parts.length == 4 && method.equals("DELETE")) {
                    String tag = Objects.toString(ex.getRequestHeaders().getFirst("If-Match"), "0");
                    if (tag.matches("\"[0-9]+\"")) tag = tag.substring(1, tag.length()-1);
                    int version = Integer.parseInt(tag);
                    try (var stmt = db.prepareStatement("DELETE FROM personal_recipe WHERE id=? AND version=?")) {
                        stmt.setLong(1,-id);
                        stmt.setInt(2,version);
                        send(ex,stmt.executeUpdate()==1 ? 204 : 409,"");
                    }
                } else send(ex,405,"{}");
            } catch (TooLarge e) { send(ex,413,"{}"); }
            catch (IllegalArgumentException | JsonParseException e) { send(ex,400,"{}"); }
            catch (SQLException e) { send(ex,500,"{}"); }
        }
    }
}
