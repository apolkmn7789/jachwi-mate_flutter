import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.*;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.*;
import static java.nio.charset.StandardCharsets.UTF_8;

/** Single-household API backed by SQLite. */
public class StockServer {
    static final Path database = Path.of(System.getenv().getOrDefault("STOCK_DB", ".server-data/stock.sqlite")).toAbsolutePath();
    static final String origin = System.getenv().getOrDefault("APP_ORIGIN", "http://localhost:7357");
    static final Set<String> units = Set.of("g", "kg", "ml", "L", "개");
    static final Map<String,String> aliases = Map.of("계란", "달걀", "파", "대파", "쌀밥", "밥", "참치캔", "참치");
    static final String stockColumns = "name,qty,unit,location,expiry";
    static Connection db;

    public static void main(String[] args) throws IOException, SQLException {
        Files.createDirectories(database.getParent());
        db = DriverManager.getConnection("jdbc:sqlite:" + database);
        initialize();
        var address = new InetSocketAddress(System.getenv().getOrDefault("HOST", "127.0.0.1"),
                Integer.parseInt(System.getenv().getOrDefault("PORT", "8787")));
        var server = HttpServer.create(address, 0);
        server.createContext("/api/stock", StockServer::handle);
        server.start();
        System.out.println("Stock API listening on " + server.getAddress());
    }

    static void initialize() throws SQLException, IOException {
        try (var stmt = db.createStatement()) {
            stmt.execute("PRAGMA busy_timeout = 5000");
            stmt.execute("CREATE TABLE IF NOT EXISTS stock (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, qty REAL NOT NULL CHECK(qty >= 0), unit TEXT NOT NULL, location TEXT NOT NULL, expiry TEXT)");
            stmt.execute("CREATE TABLE IF NOT EXISTS cook_operations (id TEXT PRIMARY KEY, payload TEXT NOT NULL)");
            try (var version = stmt.executeQuery("PRAGMA user_version")) {
                if (version.next() && version.getInt(1) >= 1) return;
            }
        }
        Path legacy = database.resolveSibling("stock.xml");
        var old = new Properties();
        if (database.getFileName().toString().equals("stock.sqlite") && Files.exists(legacy)) {
            try (var in = Files.newInputStream(legacy)) { old.loadFromXML(in); }
        }
        transaction(() -> {
            try (var insert = db.prepareStatement("INSERT INTO stock (" + stockColumns + ",id) VALUES (?,?,?,?,?,?)")) {
                for (String id : old.stringPropertyNames()) {
                    if (!id.matches("[1-9][0-9]*")) continue;
                    Ingredient.parse(parseForm(old.getProperty(id))).bind(insert);
                    insert.setLong(6, Long.parseLong(id));
                    insert.executeUpdate();
                }
            }
            try (var stmt = db.createStatement()) {
                stmt.execute("PRAGMA user_version = 1");
            }
            String sequence = old.getProperty("sequence");
            if (sequence != null) {
                try (var stmt = db.prepareStatement("UPDATE sqlite_sequence SET seq=max(seq,?) WHERE name='stock'")) {
                    stmt.setLong(1, Long.parseLong(sequence));
                    stmt.executeUpdate();
                }
            }
            return null;
        });
    }

    @FunctionalInterface
    interface SqlOperation<T> { T execute() throws SQLException; }

    static <T> T transaction(SqlOperation<T> work) throws SQLException {
        db.setAutoCommit(false);
        try {
            T result = work.execute();
            db.commit();
            return result;
        } catch (SQLException | RuntimeException failure) {
            db.rollback();
            throw failure;
        } finally {
            db.setAutoCommit(true);
        }
    }

    static Map<String,String> parseForm(String form) {
        var fields = new HashMap<String,String>();
        for (String pair : form.split("&")) {
            String[] field = pair.split("=", 2);
            if (field.length == 2) fields.put(URLDecoder.decode(field[0], UTF_8), URLDecoder.decode(field[1], UTF_8));
        }
        return fields;
    }

    static String nameKey(String value) {
        String key = value.toLowerCase(Locale.ROOT).replaceAll("(?U)\\s+", "");
        return aliases.getOrDefault(key, key);
    }

    static String baseUnit(String unit) {
        return switch (unit) { case "kg" -> "g"; case "L" -> "ml"; default -> unit; };
    }

    record Ingredient(String name, double qty, String unit, String location, String expiry) {
        static Ingredient parse(Map<String,String> fields) {
            String name = fields.getOrDefault("name", "").strip();
            double qty = Double.parseDouble(fields.getOrDefault("qty", ""));
            String unit = fields.getOrDefault("unit", "");
            String location = fields.getOrDefault("location", "");
            String expiry = fields.getOrDefault("expiry", "");
            if (nameKey(name).isEmpty() || name.length() > 80 || name.chars().anyMatch(Character::isISOControl)
                    || !(qty >= 0 && qty <= 1e9) || !units.contains(unit)
                    || !Set.of("냉장", "냉동", "실온").contains(location)) throw new IllegalArgumentException();
            if (!expiry.isEmpty()) {
                if (!expiry.matches("\\d{4}-\\d{2}-\\d{2}")) throw new IllegalArgumentException();
                LocalDate.parse(expiry);
            }
            return new Ingredient(name, qty, unit, location, expiry.isEmpty() ? null : expiry);
        }

        void bind(PreparedStatement stmt) throws SQLException {
            stmt.setString(1, name);
            stmt.setDouble(2, qty);
            stmt.setString(3, unit);
            stmt.setString(4, location);
            stmt.setString(5, expiry);
        }

        BigDecimal baseQty() {
            var value = BigDecimal.valueOf(qty);
            if (!unit.equals(baseUnit(unit))) value = value.movePointRight(3);
            return value.setScale(3, RoundingMode.HALF_UP);
        }

        String json(long id) {
            String escaped = name.replace("\\", "\\\\").replace("\"", "\\\"");
            return "{\"id\":" + id + ",\"name\":\"" + escaped + "\",\"qty\":" + qty +
                    ",\"unit\":\"" + unit + "\",\"location\":\"" + location + "\",\"expiry\":" +
                    (expiry == null ? "null" : "\"" + expiry + "\"") + "}";
        }
    }

    record StockRow(long id, Ingredient item) {}

    static List<StockRow> stockRows(boolean forCooking) throws SQLException {
        String suffix = forCooking
                ? " WHERE qty > 0 AND (expiry IS NULL OR expiry >= ?) ORDER BY expiry IS NULL, expiry, id"
                : " ORDER BY id DESC";
        try (var stmt = db.prepareStatement("SELECT id," + stockColumns + " FROM stock" + suffix)) {
            if (forCooking) stmt.setString(1, LocalDate.now(ZoneId.of("Asia/Seoul")).toString());
            try (var results = stmt.executeQuery()) {
                var stock = new ArrayList<StockRow>();
                while (results.next()) {
                    stock.add(new StockRow(results.getLong(1), new Ingredient(results.getString(2),
                            results.getDouble(3), results.getString(4), results.getString(5), results.getString(6))));
                }
                return stock;
            }
        }
    }

    record Use(String name, String unit, BigDecimal qty) {
        static Use parse(Map<String,String> fields, int index) {
            String name = nameKey(fields.getOrDefault("name." + index, ""));
            String unit = fields.getOrDefault("unit." + index, "");
            String raw = fields.getOrDefault("qty." + index, "");
            if (name.isEmpty() || !Set.of("g", "ml", "개").contains(unit)
                    || !raw.matches("[0-9]{1,13}(\\.[0-9]{1,3})?")) throw new IllegalArgumentException();
            var qty = new BigDecimal(raw);
            if (qty.signum() <= 0 || qty.compareTo(BigDecimal.valueOf(1e12)) > 0) throw new IllegalArgumentException();
            return new Use(name, unit, qty);
        }
    }

    static int cook(String form, Map<String,String> fields) throws SQLException {
        String operation = fields.getOrDefault("operation", "");
        int count = Integer.parseInt(fields.getOrDefault("count", ""));
        if (!operation.matches("[0-9a-f]{32}") || count < 1 || count > 64) throw new IllegalArgumentException();
        var used = new ArrayList<Use>();
        for (int i = 0; i < count; i++) used.add(Use.parse(fields, i));
        return transaction(() -> {
            try (var lookup = db.prepareStatement("SELECT payload FROM cook_operations WHERE id=?")) {
                lookup.setString(1, operation);
                try (var result = lookup.executeQuery()) {
                    if (result.next()) return form.equals(result.getString(1)) ? 204 : 422;
                }
            }
            var available = stockRows(true);
            var balances = new HashMap<Long,BigDecimal>();
            for (Use use : used) {
                var remaining = use.qty();
                for (StockRow row : available) {
                    Ingredient ingredient = row.item();
                    if (!use.name().equals(nameKey(ingredient.name())) || !use.unit().equals(baseUnit(ingredient.unit()))) continue;
                    var before = balances.getOrDefault(row.id(), ingredient.baseQty());
                    var deduction = remaining.min(before);
                    if (deduction.signum() > 0) balances.put(row.id(), before.subtract(deduction));
                    remaining = remaining.subtract(deduction);
                    if (remaining.signum() == 0) break;
                }
                if (remaining.signum() > 0) return 409;
            }
            try (var update = db.prepareStatement("UPDATE stock SET qty=?,unit=? WHERE id=?")) {
                for (StockRow row : available) {
                    var balance = balances.get(row.id());
                    if (balance == null) continue;
                    String unit = baseUnit(row.item().unit());
                    if (balance.compareTo(BigDecimal.valueOf(1e9)) > 0 && !unit.equals(row.item().unit())) {
                        unit = row.item().unit();
                        balance = balance.movePointLeft(3);
                    }
                    update.setBigDecimal(1, balance);
                    update.setString(2, unit);
                    update.setLong(3, row.id());
                    update.executeUpdate();
                }
            }
            try (var insert = db.prepareStatement("INSERT INTO cook_operations (id,payload) VALUES (?,?)")) {
                insert.setString(1, operation);
                insert.setString(2, form);
                insert.executeUpdate();
            }
            return 204;
        });
    }

    static void send(HttpExchange ex, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.sendResponseHeaders(status, bytes.length == 0 ? -1 : bytes.length);
        if (bytes.length > 0) ex.getResponseBody().write(bytes);
    }

    static void handle(HttpExchange ex) throws IOException {
        try (ex) {
            try { route(ex); }
            catch (IllegalArgumentException | java.time.DateTimeException invalid) {
                send(ex, 400, "{\"error\":\"재료명, 수량, 단위와 소비기한을 확인해 주세요.\"}");
            } catch (SQLException failure) {
                failure.printStackTrace();
                send(ex, 500, "{\"error\":\"재고 저장소에 접근할 수 없습니다.\"}");
            }
        }
    }

    static synchronized void route(HttpExchange ex) throws IOException, SQLException {
        String source = ex.getRequestHeaders().getFirst("Origin");
        if (source != null && !source.equals(origin)) { send(ex, 403, "{}"); return; }
        ex.getResponseHeaders().set("Access-Control-Allow-Origin", origin);
        ex.getResponseHeaders().set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS");
        ex.getResponseHeaders().set("Access-Control-Allow-Headers", "Content-Type");
        String path = ex.getRequestURI().getPath();
        boolean collection = path.equals("/api/stock");
        boolean cooking = path.equals("/api/stock/cook");
        if (!collection && !cooking && !path.matches("/api/stock/[1-9][0-9]*")) { send(ex, 404, "{}"); return; }
        String method = ex.getRequestMethod();
        if (method.equals("OPTIONS")) { send(ex, 204, ""); return; }
        if (collection && method.equals("GET")) {
            var result = new StringJoiner(",", "[", "]");
            for (StockRow row : stockRows(false)) result.add(row.item().json(row.id()));
            send(ex, 200, result.toString());
            return;
        }
        boolean item = !collection && !cooking;
        if (item && method.equals("DELETE")) {
            try (var stmt = db.prepareStatement("DELETE FROM stock WHERE id=?")) {
                stmt.setLong(1, Long.parseLong(path.substring(path.lastIndexOf('/') + 1)));
                if (stmt.executeUpdate() == 0) send(ex, 404, "{\"error\":\"재고가 이미 삭제됐습니다.\"}");
                else send(ex, 204, "");
            }
            return;
        }
        if (!((collection || cooking) && method.equals("POST") || item && method.equals("PUT"))) {
            send(ex, 405, "{}");
            return;
        }
        byte[] body = ex.getRequestBody().readNBytes(8193);
        if (body.length > 8192) { send(ex, 413, "{}"); return; }
        String form = new String(body, UTF_8);
        var fields = parseForm(form);
        if (cooking) {
            int status = cook(form, fields);
            String error = switch (status) {
                case 409 -> "{\"error\":\"재고가 바뀌었거나 사용량이 부족해요. 냉장고를 새로고침해 주세요.\"}";
                case 422 -> "{\"error\":\"이미 처리된 조리 요청입니다.\"}";
                default -> "";
            };
            send(ex, status, error);
            return;
        }
        Ingredient ingredient = Ingredient.parse(fields);
        if (ingredient.qty() == 0) throw new IllegalArgumentException();
        if (collection) {
            long id;
            try (var stmt = db.prepareStatement("INSERT INTO stock (" + stockColumns + ") VALUES (?,?,?,?,?) RETURNING id")) {
                ingredient.bind(stmt);
                try (var result = stmt.executeQuery()) {
                    if (!result.next()) throw new SQLException("Missing new stock ID");
                    id = result.getLong(1);
                }
            }
            send(ex, 201, ingredient.json(id));
        } else {
            long id = Long.parseLong(path.substring(path.lastIndexOf('/') + 1));
            try (var stmt = db.prepareStatement("UPDATE stock SET name=?,qty=?,unit=?,location=?,expiry=? WHERE id=?")) {
                ingredient.bind(stmt);
                stmt.setLong(6, id);
                if (stmt.executeUpdate() == 0) send(ex, 404, "{\"error\":\"재고가 이미 삭제됐습니다.\"}");
                else send(ex, 200, ingredient.json(id));
            }
        }
    }
}
