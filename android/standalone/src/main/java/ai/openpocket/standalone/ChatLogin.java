package ai.openpocket.standalone;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.SystemClock;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.function.Consumer;

import javax.net.ssl.HttpsURLConnection;

/** OpenAI OSS public-client sign-in. Only a verified, still-active attempt can publish tokens. */
final class ChatLogin {
    private static final String CANCELLED = "已取消 ChatGPT 登录。";
    private static final String FAILED = "未能验证 ChatGPT 登录，请检查网络、系统时间和授权后重试。";
    private static final long WINDOW_MS = 10 * 60_000L;
    private static volatile ChatLogin current;
    // After invalid_grant retain only the issued public ID for one user-initiated
    // retry. Never persist an unverified identity or reuse an authorization code.
    private static String retryClient = "";
    private static long retryUntil;

    private final Activity activity;
    private final Consumer<String> status;
    private volatile ServerSocket listener;
    private volatile Socket peer;
    private volatile HttpsURLConnection request;

    private ChatLogin(Activity activity, Consumer<String> status) {
        this.activity = activity;
        this.status = status;
    }

    static void signIn(Activity activity, Consumer<String> status) {
        ChatLogin login = new ChatLogin(activity, status);
        synchronized (ChatLogin.class) {
            if (current != null) {
                activity.runOnUiThread(() -> status.accept("登录正在进行中，请先取消再重试。"));
                return;
            }
            current = login;
        }
        new Thread(login::run, "OpenPocket-ChatGPT").start();
    }

    static void cancel() {
        ChatLogin login = current;
        if (login != null) login.finish(CANCELLED);
    }

    private void finish(String message) {
        synchronized (ChatLogin.class) {
            if (current != this) return;
            current = null;
        }
        // Disconnect may block; do not call it from the UI thread.
        new Thread(() -> {
            ServerSocket server = listener;
            Socket browser = peer;
            HttpsURLConnection connection = request;
            try { if (server != null) server.close(); } catch (IOException ignored) {}
            try { if (browser != null) browser.close(); } catch (IOException ignored) {}
            if (connection != null) connection.disconnect();
        }, "OpenPocket-LoginClose").start();
        activity.runOnUiThread(() -> {
            if (!activity.isDestroyed() && !activity.isFinishing()) status.accept(message);
        });
    }

    private void active() throws IOException {
        if (current != this) throw new IOException();
    }

    private void run() {
        try {
            Context context = activity.getApplicationContext();
            String client = ChatSession.clientId(context);
            String subject = ChatSession.subject(context);
            String hint = ChatSession.idToken(context);
            String host = ChatSession.hostId(context);
            ChatAuth.check(client.isEmpty() == subject.isEmpty() && !host.isEmpty());
            if (client.isEmpty()) {
                synchronized (ChatLogin.class) {
                    active();
                    if (SystemClock.elapsedRealtime() < retryUntil) client = retryClient;
                    retryClient = "";
                }
            }
            String state = ChatAuth.random(), verifier = ChatAuth.random(), nonce = ChatAuth.random();
            ChatAuthCallback result;
            String redirect;
            try (ServerSocket server = new ServerSocket()) {
                listener = server;
                active();
                server.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0), 4);
                redirect = "http://127.0.0.1:" + server.getLocalPort() + "/auth/callback";
                String url = authorization(client, host, hint, redirect, state, nonce, verifier);
                activity.runOnUiThread(() -> {
                    if (current != this) return;
                    if (activity.isFinishing() || activity.isDestroyed()) { finish(CANCELLED); return; }
                    try {
                        activity.startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                .addCategory(Intent.CATEGORY_BROWSABLE));
                    } catch (RuntimeException unavailable) {
                        finish("无法打开系统浏览器，请设置默认浏览器后重试。");
                    }
                });
                result = callback(server, state, client);
            } finally { listener = null; }
            if (result.denied) { finish("未获得 ChatGPT 授权。"); return; }

            String form = "grant_type=authorization_code&client_id=" + encode(result.client)
                    + "&code=" + encode(result.code) + "&code_verifier=" + encode(verifier)
                    + "&redirect_uri=" + encode(redirect) + "&resource=" + encode(ChatAuth.RESOURCE);
            JSONObject tokens;
            try {
                tokens = https(ChatAuth.TOKEN, form);
            } catch (InvalidGrant invalid) {
                synchronized (ChatLogin.class) {
                    active();
                    if (subject.isEmpty()) {
                        retryClient = result.client;
                        retryUntil = SystemClock.elapsedRealtime() + WINDOW_MS;
                    }
                }
                finish("授权码已失效，请重新开始 ChatGPT 登录。");
                return;
            }
            JSONObject keys = https(ChatAuth.KEYS, null);
            String verified = ChatAuth.validate(tokens, keys, result.client, nonce, subject,
                    System.currentTimeMillis() / 1000L);
            synchronized (ChatLogin.class) {
                active();
                ChatSession.save(context, result.client, verified, tokens);
                finish("已连接 ChatGPT。");
            }
        } catch (ChatAuth.MissingGrant missing) {
            finish("未获得 ChatGPT 套餐使用权限，请重新登录并检查授权。");
        } catch (SocketTimeoutException timeout) {
            finish("ChatGPT 登录超时，请重新开始。");
        } catch (Exception failure) {
            // URLs, query parameters, tokens and error bodies must not reach logs or UI.
            finish(FAILED);
        }
    }

    static String authorization(String client, String host, String hint, String redirect,
                                String state, String nonce, String verifier) throws Exception {
        boolean first = client.isEmpty();
        ChatAuth.check(first || ChatAuth.validClient(client));
        return ChatAuth.AUTHORIZE + "?response_type=code&client_id=" + encode(first ? ChatAuth.REGISTER : client)
                + (first ? "&agent_name_hint=OpenPocket" : hint.isEmpty() ? "" : "&id_token_hint=" + encode(hint))
                + "&ext_agent_host_id=" + encode(host) + "&redirect_uri=" + encode(redirect)
                + "&scope=" + encode(ChatAuth.SCOPE) + "&resource=" + encode(ChatAuth.RESOURCE)
                + "&state=" + encode(state) + "&nonce=" + encode(nonce)
                + "&code_challenge_method=S256&code_challenge=" + ChatAuth.challenge(verifier);
    }

    private static String encode(String input) throws Exception {
        return URLEncoder.encode(input, "UTF-8");
    }

    private ChatAuthCallback callback(ServerSocket server, String state, String client) throws IOException {
        long end = SystemClock.elapsedRealtime() + WINDOW_MS;
        while (SystemClock.elapsedRealtime() < end) {
            active();
            server.setSoTimeout((int) Math.max(1, end - SystemClock.elapsedRealtime()));
            try (Socket socket = server.accept()) {
                peer = socket;
                active();
                if (!socket.getInetAddress().isLoopbackAddress()) continue;
                socket.setSoTimeout(2000);
                try {
                    ChatAuthCallback result = ChatAuthCallback.read(socket.getInputStream(), server.getLocalPort(),
                            state, client);
                    if (SystemClock.elapsedRealtime() >= end) break;
                    ChatAuthCallback.reply(socket, true);
                    return result;
                } catch (IllegalArgumentException | IOException invalid) {
                    // Browser preconnects, favicon requests and unrelated traffic cannot consume the state.
                    ChatAuthCallback.reply(socket, false);
                }
            } finally { peer = null; }
        }
        throw new SocketTimeoutException();
    }

    private static final class InvalidGrant extends IOException {
        private static final long serialVersionUID = 1L;
    }

    private JSONObject https(String endpoint, String form) throws Exception {
        active();
        HttpsURLConnection http = (HttpsURLConnection) new URL(endpoint).openConnection();
        request = http;
        try {
            active();
            http.setInstanceFollowRedirects(false);
            http.setUseCaches(false);
            http.setConnectTimeout(10000);
            http.setReadTimeout(15000);
            http.setRequestProperty("Accept", "application/json");
            if (form != null) {
                byte[] data = form.getBytes(StandardCharsets.UTF_8);
                http.setRequestMethod("POST");
                http.setDoOutput(true);
                http.setFixedLengthStreamingMode(data.length);
                http.setRequestProperty("Content-Type", "application/x-www-form-urlencoded");
                try (OutputStream out = http.getOutputStream()) {
                    active();
                    out.write(data);
                }
            }
            int statusCode = http.getResponseCode();
            if (statusCode != 200 && !(form != null && statusCode == 400)) throw new IOException();
            try (InputStream in = statusCode == 200 ? http.getInputStream() : http.getErrorStream();
                 ByteArrayOutputStream bytes = new ByteArrayOutputStream()) {
                if (in == null) throw new IOException();
                byte[] buf = new byte[4096];
                int count;
                while ((count = in.read(buf)) != -1) {
                    active();
                    if (count + bytes.size() > 262144) throw new IOException();
                    bytes.write(buf, 0, count);
                }
                JSONObject json = ChatAuthJson.parse(StandardCharsets.UTF_8.newDecoder()
                        .decode(ByteBuffer.wrap(bytes.toByteArray())).toString());
                if (statusCode == 400 && "invalid_grant".equals(json.opt("error"))) throw new InvalidGrant();
                if (statusCode != 200) throw new IOException();
                return json;
            }
        } finally {
            request = null;
            http.disconnect();
        }
    }
}
