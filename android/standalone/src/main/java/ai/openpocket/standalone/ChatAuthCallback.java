package ai.openpocket.standalone;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.IOException;
import java.net.Socket;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/** One exact loopback origin, no reflected parameters, scripts, redirects or subresources. */
final class ChatAuthCallback {
    final String code;
    final String client;
    final boolean denied;

    private ChatAuthCallback(String code, String client, boolean denied) {
        this.code = code;
        this.client = client;
        this.denied = denied;
    }

    static ChatAuthCallback read(InputStream stream, int port, String state, String selected) throws IOException {
        BufferedInputStream input = new BufferedInputStream(stream);
        String[] line = line(input, 16384).split(" ", -1);
        ChatAuth.check(line.length == 3 && line[0].equals("GET") && line[1].startsWith("/auth/callback?")
                && !line[1].contains("#") && line[2].equals("HTTP/1.1"));
        boolean host = false;
        for (int budget = 32768; ; ) {
            String header = line(input, budget);
            if (header.isEmpty()) break;
            budget -= header.length() + 2;
            int colon = header.indexOf(':');
            ChatAuth.check(colon > 0 && header.charAt(0) != ' ');
            if ("host".equalsIgnoreCase(header.substring(0, colon).trim())) {
                ChatAuth.check(!host && ("127.0.0.1:" + port).equals(header.substring(colon + 1).trim()));
                host = true;
            }
        }
        ChatAuth.check(host);
        Map<String, String> parameters = new HashMap<>();
        for (String pair : line[1].substring("/auth/callback?".length()).split("&", -1)) {
            int equals = pair.indexOf('=');
            ChatAuth.check(equals > 0);
            String key = URLDecoder.decode(pair.substring(0, equals), "UTF-8");
            String value = URLDecoder.decode(pair.substring(equals + 1), "UTF-8");
            ChatAuth.check(parameters.put(key, value) == null);
        }
        ChatAuth.check(state.equals(parameters.get("state")));
        if (parameters.containsKey("iss")) ChatAuth.check(ChatAuth.ISSUER.equals(parameters.get("iss")));
        if (parameters.containsKey("error")) return new ChatAuthCallback(null, null, true);
        String client = parameters.getOrDefault("client_id", selected);
        ChatAuth.check(ChatAuth.validClient(client) && (selected.isEmpty() || selected.equals(client)));
        String code = parameters.get("code");
        ChatAuth.check(code != null && code.matches("[!-~]{1,8192}"));
        return new ChatAuthCallback(code, client, false);
    }

    private static String line(InputStream in, int limit) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        while (bytes.size() < limit) {
            int c = in.read();
            if (c == '\r' && in.read() == '\n') return bytes.toString("US-ASCII");
            if (c < 32 || c > 126) throw new IOException();
            bytes.write(c);
        }
        throw new IOException();
    }

    static void reply(Socket socket, boolean valid) {
        String text = valid ? "OpenPocket 已收到授权回调，请手动返回应用查看登录结果。"
                : "请求无效。请返回 OpenPocket。";
        byte[] body = text.getBytes(StandardCharsets.UTF_8);
        String headers = "HTTP/1.1 " + (valid ? "200 OK" : "400 Bad Request")
                + "\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store"
                + "\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff"
                + "\r\nContent-Security-Policy: default-src 'none'; frame-ancestors 'none'"
                + "\r\nConnection: close\r\nContent-Length: " + body.length + "\r\n\r\n";
        try {
            socket.getOutputStream().write(headers.getBytes(StandardCharsets.US_ASCII));
            socket.getOutputStream().write(body);
        } catch (IOException ignored) { /* Browser may have left. */ }
    }
}
