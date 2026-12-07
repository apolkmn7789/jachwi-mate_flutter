package jachwimate.chat;

import com.google.gson.Gson;
import com.google.gson.JsonParseException;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpHandler;
import jachwimate.stock.StockApi;
import java.io.IOException;
import java.sql.SQLException;
import java.util.Map;
import static java.nio.charset.StandardCharsets.UTF_8;
import static jachwimate.http.ApiResponses.allowOrigin;
import static jachwimate.http.ApiResponses.send;

public final class ChatApi implements HttpHandler {
    record Turn(String role, String text) {}

    private final Gson json = new Gson();
    private final GeminiClient gemini = new GeminiClient();

    @Override
    public void handle(HttpExchange exchange) throws IOException {
        try (exchange) {
            if (!allowOrigin(exchange)) return;
            if (!exchange.getRequestURI().getPath().equals("/api/chat")) {
                send(exchange, 404, "{}");
                return;
            }
            if (exchange.getRequestMethod().equals("OPTIONS")) {
                send(exchange, 204, "");
                return;
            }
            if (!exchange.getRequestMethod().equals("POST")) {
                send(exchange, 405, "{}");
                return;
            }
            byte[] body = exchange.getRequestBody().readNBytes(16_385);
            if (body.length > 16_384) {
                error(exchange, 413, "대화가 너무 길어요.");
                return;
            }

            Turn[] turns;
            try {
                turns = parseTurns(body);
            } catch (JsonParseException | IllegalArgumentException invalid) {
                error(exchange, 400, "질문 내용을 확인해 주세요.");
                return;
            }
            if (!gemini.isConfigured()) {
                error(exchange, 503, "백엔드에 Gemini API 키를 설정해 주세요.");
                return;
            }

            String reply;
            try {
                reply = gemini.reply(turns, StockApi.chatStock());
            } catch (GeminiClient.RequestFailure failure) {
                error(exchange, failure.status, failure.getMessage());
                return;
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                error(exchange, 503, "Gemini 요청이 중단됐어요. 다시 시도해 주세요.");
                return;
            } catch (IOException | SQLException | JsonParseException failure) {
                error(exchange, 502, "Gemini 답변을 받지 못했어요. 다시 시도해 주세요.");
                return;
            }
            send(exchange, 200, json.toJson(Map.of("reply", reply)));
        }
    }

    private Turn[] parseTurns(byte[] body) {
        Turn[] turns = json.fromJson(new String(body, UTF_8), Turn[].class);
        if (turns == null || turns.length > 7 || turns.length % 2 == 0) {
            throw new IllegalArgumentException();
        }
        for (int i = 0; i < turns.length; i++) {
            Turn turn = turns[i];
            boolean user = i % 2 == 0;
            if (turn == null || !(user ? "user" : "model").equals(turn.role())
                    || turn.text() == null || turn.text().isBlank()
                    || turn.text().length() > (user ? 300 : 1200)) {
                throw new IllegalArgumentException();
            }
        }
        return turns;
    }

    private void error(HttpExchange exchange, int status, String message) throws IOException {
        send(exchange, status, json.toJson(Map.of("error", message)));
    }
}
