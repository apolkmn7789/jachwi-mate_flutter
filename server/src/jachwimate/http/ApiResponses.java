package jachwimate.http;

import com.sun.net.httpserver.HttpExchange;
import java.io.IOException;
import static java.nio.charset.StandardCharsets.UTF_8;

public final class ApiResponses {
    private static final String origin = System.getenv().getOrDefault("APP_ORIGIN", "http://localhost:7357");

    private ApiResponses() {}

    public static void send(HttpExchange ex, int status, String body) throws IOException {
        byte[] bytes = body.getBytes(UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.sendResponseHeaders(status, bytes.length == 0 ? -1 : bytes.length);
        if (bytes.length > 0) ex.getResponseBody().write(bytes);
    }

    public static boolean allowOrigin(HttpExchange ex) throws IOException {
        String source = ex.getRequestHeaders().getFirst("Origin");
        if (source != null && !source.equals(origin)) { send(ex, 403, "{}"); return false; }
        ex.getResponseHeaders().set("Access-Control-Allow-Origin", origin);
        ex.getResponseHeaders().set("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS");
        ex.getResponseHeaders().set("Access-Control-Allow-Headers", "Content-Type, If-Match");
        return true;
    }
}
