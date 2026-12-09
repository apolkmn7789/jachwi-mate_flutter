package jachwimate.shopping;

import com.google.gson.Gson;
import com.google.gson.JsonParseException;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import java.io.IOException;
import java.sql.*;
import java.time.DateTimeException;
import java.util.*;
import jachwimate.stock.StockApi;
import static java.nio.charset.StandardCharsets.UTF_8;
import static jachwimate.http.ApiResponses.*;

public final class ShoppingApi implements HttpHandler {
    private final Connection db;
    private final Gson json = new Gson();

    public ShoppingApi(String databaseUrl) throws SQLException {
        db = DriverManager.getConnection(databaseUrl);
        try (var stmt = db.createStatement()) {
            stmt.execute("PRAGMA busy_timeout=5000");
            stmt.execute("CREATE TABLE IF NOT EXISTS shopping(id INTEGER PRIMARY KEY, name TEXT NOT NULL, item_key TEXT NOT NULL, qty REAL NOT NULL, unit TEXT NOT NULL, done INTEGER NOT NULL DEFAULT 0)");
            stmt.execute("CREATE UNIQUE INDEX IF NOT EXISTS shopping_pending ON shopping(item_key,unit) WHERE done=0");
            stmt.execute("CREATE TABLE IF NOT EXISTS purchase_operations (id TEXT PRIMARY KEY, item_id INTEGER NOT NULL, payload TEXT NOT NULL)");
        }
    }

    record Amount(String name, double qty, String unit) {
        void bind(PreparedStatement stmt) throws SQLException {
            if (name == null || name.isBlank() || name.length() > 80 ||
                    !Double.isFinite(qty) || qty <= 0 || qty > 1e12 ||
                    unit == null || !Set.of("개","g","ml").contains(unit)) throw new IllegalArgumentException();
            stmt.setString(1,name.strip());
            stmt.setString(2,jachwimate.stock.StockApi.nameKey(name));
            stmt.setDouble(3,qty);
            stmt.setString(4,unit);
        }
    }

    record Purchase(String operationId, Map<String,String> stock) {}

    private int complete(long itemId, Purchase request) throws SQLException {
        if (request == null || request.operationId() == null ||
                !request.operationId().matches("[a-f0-9]{32}")) throw new IllegalArgumentException();
        StockApi.Ingredient item = null;
        if (request.stock() != null) {
            var fields = new HashMap<>(request.stock());
            fields.values().removeIf(Objects::isNull);
            item = StockApi.Ingredient.parse(fields);
            if (item.qty() <= 0 || item.baseQty().signum() == 0) throw new IllegalArgumentException();
        }
        String payload = json.toJson(item);
        db.setAutoCommit(false);
        try {
            try (var op = db.prepareStatement("INSERT INTO purchase_operations(id,item_id,payload) VALUES(?,?,?) ON CONFLICT(id) DO NOTHING")) {
                op.setString(1, request.operationId());
                op.setLong(2, itemId);
                op.setString(3, payload);
                if (op.executeUpdate() == 0) {
                    try (var select = db.prepareStatement("SELECT item_id,payload FROM purchase_operations WHERE id=?")) {
                        select.setString(1, request.operationId());
                        try (var rs = select.executeQuery()) {
                            boolean same = rs.next() && rs.getLong(1) == itemId && payload.equals(rs.getString(2));
                            db.rollback();
                            return same ? 204 : 409;
                        }
                    }
                }
            }
            try (var finish = db.prepareStatement("UPDATE shopping SET done=1 WHERE id=? AND done=0 AND (? IS NULL OR item_key=?)")) {
                String key = item == null ? null : StockApi.nameKey(item.name());
                finish.setLong(1, itemId);
                finish.setString(2, key);
                finish.setString(3, key);
                if (finish.executeUpdate() == 0) {
                    db.rollback();
                    return 409;
                }
            }
            if (item != null) {
                try (var insert = db.prepareStatement("INSERT INTO stock(name,qty,unit,location,expiry) VALUES(?,?,?,?,?)")) {
                    item.bind(insert);
                    insert.executeUpdate();
                }
            }
            db.commit();
            return 204;
        } catch (SQLException | RuntimeException failure) {
            db.rollback();
            throw failure;
        } finally {
            db.setAutoCommit(true);
        }
    }

    private void add(Amount[] rows) throws SQLException {
        if (rows == null || rows.length == 0 || rows.length > 100) throw new IllegalArgumentException();
        db.setAutoCommit(false);
        try (var stmt = db.prepareStatement("""
                INSERT INTO shopping(name,item_key,qty,unit) VALUES(?,?,?,?)
                ON CONFLICT(item_key,unit) WHERE done=0 DO UPDATE SET qty=max(qty,excluded.qty)
                """)) {
            for (var row : rows) {
                if (row == null) throw new IllegalArgumentException();
                row.bind(stmt);
                stmt.addBatch();
            }
            stmt.executeBatch();
            db.commit();
        } catch (SQLException | RuntimeException e) {
            db.rollback();
            throw e;
        } finally {
            db.setAutoCommit(true);
        }
    }

    public synchronized void handle(HttpExchange ex) throws IOException {
        try (ex) {
            if (!allowOrigin(ex)) return;
            var path = ex.getRequestURI().getPath();
            boolean collection = path.equals("/api/shopping");
            boolean details = path.matches("/api/shopping/[1-9][0-9]*/details");
            boolean purchase = path.matches("/api/shopping/[1-9][0-9]*/complete");
            if (!purchase && !details && !collection && !path.matches("/api/shopping/[1-9][0-9]*")) { send(ex,404,"{}"); return; }
            String method = ex.getRequestMethod();
            try {
                if (method.equals("OPTIONS")) { send(ex,204,""); return; }
                if (purchase) {
                    if (!method.equals("POST")) { send(ex,405,"{}"); return; }
                    byte[] body = ex.getRequestBody().readNBytes(4097);
                    if (body.length > 4096) { send(ex,413,"{}"); return; }
                    Purchase request = json.fromJson(new String(body,UTF_8), Purchase.class);
                    send(ex,complete(Long.parseLong(path.split("/")[3]), request),"");
                } else if (details) {
                    if (!method.equals("PUT")) { send(ex,405,"{}"); return; }
                    var body = ex.getRequestBody().readNBytes(4097);
                    if (body.length > 4096) { send(ex,413,"{}"); return; }
                    var amount = json.fromJson(new String(body,UTF_8), Amount.class);
                    if (amount == null) throw new IllegalArgumentException();
                    try (var stmt = db.prepareStatement("UPDATE OR IGNORE shopping SET name=?, item_key=?, qty=?, unit=? WHERE id=?")) {
                        amount.bind(stmt);
                        stmt.setLong(5,Long.parseLong(path.split("/")[3]));
                        send(ex,stmt.executeUpdate()==1 ? 204 : 409,"");
                    }
                } else if (collection && method.equals("GET")) {
                    var rows = new ArrayList<Map<String,Object>>();
                    try (var stmt = db.createStatement(); var rs = stmt.executeQuery("SELECT * FROM shopping ORDER BY done,id DESC")) {
                        while (rs.next()) rows.add(Map.of("id",rs.getLong("id"),"name",rs.getString("name"),
                                "qty",rs.getDouble("qty"),"unit",rs.getString("unit"),"done",rs.getInt("done")));
                    }
                    send(ex,200,json.toJson(rows));
                } else if (collection && method.equals("POST")) {
                    var body = ex.getRequestBody().readNBytes(16385);
                    if (body.length > 16384) { send(ex,413,"{}"); return; }
                    add(json.fromJson(new String(body,UTF_8), Amount[].class));
                    send(ex,204,"");
                } else if (!collection && (method.equals("PUT") || method.equals("DELETE"))) {
                    String sql = method.equals("PUT") ? "UPDATE shopping SET done=1 WHERE id=?" : "DELETE FROM shopping WHERE id=?";
                    try (var stmt = db.prepareStatement(sql)) {
                        stmt.setLong(1,Long.parseLong(path.substring(path.lastIndexOf('/')+1)));
                        stmt.executeUpdate();
                    }
                    send(ex,204,"");
                } else send(ex,405,"{}");
            } catch (IllegalArgumentException | JsonParseException | DateTimeException invalid) { send(ex,400,"{}"); }
            catch (SQLException failure) { send(ex,500,"{}"); }
        }
    }
}
