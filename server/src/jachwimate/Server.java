package jachwimate;

import com.sun.net.httpserver.HttpServer;
import jachwimate.chat.ChatApi;
import jachwimate.stock.StockApi;
import java.net.InetSocketAddress;
import java.util.concurrent.Executors;

public final class Server {
    public static void main(String[] args) throws Exception {
        var address = new InetSocketAddress(System.getenv().getOrDefault("HOST", "127.0.0.1"),
                Integer.parseInt(System.getenv().getOrDefault("PORT", "8787")));
        var server = HttpServer.create(address, 0);
        StockApi.initialize();
        server.createContext("/api/stock", StockApi::handle);
        server.createContext("/api/chat", new ChatApi());
        server.createContext("/api/recipes", new jachwimate.recipes.RecipesApi("jdbc:sqlite:" + StockApi.database));
        server.createContext("/api/shopping", new jachwimate.shopping.ShoppingApi("jdbc:sqlite:" + StockApi.database));
        server.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        server.start();
        System.out.println("Stock and chat API listening on " + server.getAddress());
    }
}
