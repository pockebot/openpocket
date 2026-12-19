package ai.openpocket.standalone;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.cert.Certificate;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.HttpsURLConnection;

/** Offline on both the host JVM and TestLab. No socket or global URL handler is used. */
public final class CloudPlannerTest {
    private static final String CALC = "{\"app\":\"calculator\",\"expression\":\"23+12\"}";
    private static final String LAB = "{\"app\":\"lab\",\"text\":\"hello\"}";
    private static final String UNSUPPORTED = "{\"app\":\"unsupported\"}";
    private static final String SERVER = "https://fixture.invalid/v1";
    private static final ModelConfig CONFIG = new ModelConfig(SERVER, "fixture", "synthetic", "计算 \"23+12\"");
    private static final String OAUTH = "https://api.openai.com/v1/responses";

    private static void check(boolean ok) {
        if (!ok) throw new AssertionError("CloudPlanner contract failed");
    }

    private static final class Exchange implements CloudPlanner.Transport {
        final ByteArrayOutputStream sent = new ByteArrayOutputStream();
        final CountDownLatch closed = new CountDownLatch(1);
        final boolean subscription;
        InputStream input;
        int status = 200, opens, reads;
        String type;
        long declared = -1;
        Exchange(boolean subscription, String body) {
            this.subscription = subscription;
            type = subscription ? "text/event-stream; charset=utf-8" : "application/json";
            input = new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8)) {
                @Override public synchronized int read(byte[] b, int off, int len) {
                    return super.read(b, off, Math.min(len, 7)); // fragment UTF-8, field names and framing
                }
            };
        }
        @Override public HttpsURLConnection open(URL target) {
            check(++opens == 1);
            check((subscription ? OAUTH : SERVER + "/chat/completions").equals(target.toString()));
            return new HttpsURLConnection(target) {
                @Override public OutputStream getOutputStream() {
                    check(getDoOutput() && "POST".equals(getRequestMethod()));
                    check(!getInstanceFollowRedirects() && !getUseCaches());
                    check(getReadTimeout() > 0 && getConnectTimeout() > 0);
                    check("Bearer synthetic".equals(getRequestProperty("Authorization")));
                    check((subscription ? "text/event-stream" : "application/json").equals(getRequestProperty("Accept")));
                    return sent;
                }
                @Override public int getResponseCode() { return status; }
                @Override public long getContentLengthLong() { return declared; }
                @Override public String getContentType() { return type; }
                @Override public InputStream getInputStream() { reads++; return input; }
                @Override public void connect() { throw new AssertionError("No network allowed"); }
                @Override public void disconnect() { closed.countDown(); }
                @Override public boolean usingProxy() { return false; }
                @Override public String getCipherSuite() { return "synthetic"; }
                @Override public Certificate[] getLocalCertificates() { return null; }
                @Override public Certificate[] getServerCertificates() { return null; }
            };
        }
    }

    private static String chat(String plan) {
        return "{\"choices\":[{\"finish_reason\":\"stop\",\"message\":{\"role\":\"assistant\",\"content\":"
                + CloudPlanner.quote(plan) + "}}]}";
    }

    private static String delta(String part) {
        return "event: response.output_text.delta\ndata: {\"type\":\"response.output_text.delta\",\"delta\":"
                + CloudPlanner.quote(part) + "}\n\n";
    }

    private static String completed(String plan) {
        return "event: response.completed\ndata: {\"type\":\"response.completed\",\"response\":{\n"
                + "data: \"status\":\"completed\",\"error\":null,\"output\":[{\"type\":\"reasoning\"},"
                + "{\"type\":\"message\",\"role\":\"assistant\",\"status\":\"completed\","
                + "\"content\":[{\"type\":\"output_text\",\"text\":" + CloudPlanner.quote(plan) + "}]}]}}\n\n";
    }

    private static String success(Exchange x) throws Exception {
        String answer = new CloudPlanner(x).request(CONFIG, x.subscription);
        String body = x.sent.toString("UTF-8");
        check(x.closed.getCount() == 0 && x.reads == 1 && x.opens == 1);
        check(body.contains("\"content\":\"计算 \\\"23+12\\\"\"") && !body.contains("synthetic"));
        check(!body.contains("\"tools\"") && !body.contains("\"previous_response_id\""));
        if (x.subscription) {
            check(body.contains("\"store\":false") && body.contains("\"stream\":true"));
            check(body.contains("\"input\":[") && body.contains("\"instructions\""));
            check(!body.contains("\"messages\"") && !body.contains("\"max_output_tokens\""));
        } else check(body.contains("\"messages\":[") && body.contains("\"stream\":false"));
        return answer;
    }

    private static void rejects(Exchange x) throws Exception {
        try {
            new CloudPlanner(x).request(CONFIG, x.subscription);
            throw new AssertionError("Invalid response was accepted");
        } catch (IOException expected) {
            check(x.opens == 1 && x.closed.getCount() == 0);
            check(!String.valueOf(expected.getMessage()).contains(CONFIG.key));
        }
    }

    public static void run() throws Exception {
        String stream = ": keepalive\n\ndata: {\"type\":\"response.created\"}\n\n"
                + delta(CALC.substring(0, 8)) + delta(CALC.substring(8)) + completed(CALC);
        check(CALC.equals(success(new Exchange(true, stream.replace("\n", "\r\n")))));
        check(LAB.equals(success(new Exchange(true, completed(LAB) + "data: [DONE]\n\n"))));
        check(UNSUPPORTED.equals(success(new Exchange(false, chat(UNSUPPORTED)))));
        check(CALC.equals(success(new Exchange(false, chat("{\"expression\":\"23+12\", \"app\":\"calculator\"}")))));
        String unicode = LAB.replace("hello", "你好");
        check(unicode.equals(success(new Exchange(true, delta(unicode) + completed(unicode)))));
        for (String bad : new String[]{
                delta(CALC), delta(LAB) + completed(CALC), completed(CALC) + completed(CALC),
                delta(LAB) + "data: [DONE]\n\n", "event: response.completed\n\n",
                "data: {\"type\":\"response.failed\"}\n\n" + completed(LAB),
                delta(LAB) + "data: {\"type\":\"response.incomplete\"}\n\n",
                completed(CALC) + "data: {\"type\":\"error\"}\n\n",
                completed(CALC).replace("\"type\":\"message\"", "\"type\":\"function_call\""),
                completed(CALC).replace("\"assistant\"", "\"user\""),
                completed(CALC).replace("\"completed\"", "\"failed\""),
                completed(CALC).replace("\"error\":null", "\"error\":{\"code\":403}"),
                completed(CALC).replace("\"type\":\"response.completed\"", "\"type\":\"error\",\"type\":\"response.completed\""),
                completed(CALC).replace("event: response.completed", "event: error"),
                completed(CALC).trim(), "data: {\"type\":\"response.completed\"}\n\n",
                "data: {\"type\":\"response.refusal.done\"}\n\n" + completed(CALC)
        }) rejects(new Exchange(true, bad));
        for (String bad : new String[]{
                CALC + "{}", CALC.replace("23+12", "35"), CALC.replace("23+12", "1+2*3"),
                CALC.replace("23+12", "1000+1"), CALC.replace("23+12", "01+2"),
                CALC.replace("23+12", "4/0"), LAB.replace("hello", "two words"),
                LAB.replace("hello", "a123456789abcdefghijklmno"),
                LAB.replace("\"app\"", "\"app\":null,\"app\""),
                LAB.replace("\"text\"", "\"t\\u0065xt\":\"bad\",\"text\""),
                LAB.replace("\"hello\"", "5"), LAB.replace("\"hello\"", "\"\\uD800\""),
                LAB.replace("\"hello\"", "\"hello\",\"x\":\"other\""),
                "{\"app\":\"unsupported\",\"text\":\"hello\"}", "{'app':'unsupported'}",
                "{\"app\":\"calculator\",\"text\":\"23+12\"}", "plan:\n" + LAB
        }) {
            rejects(new Exchange(false, chat(bad)));
            rejects(new Exchange(true, completed(bad)));
        }
        for (String bad : new String[]{
                chat(LAB).replace("\"stop\"", "\"length\""),
                chat(LAB).replace("\"assistant\"", "\"assistant\",\"tool_calls\":[]"),
                chat(LAB).replace("\"choices\"", "\"choices\":[],\"choices\""),
                chat(LAB).replace("\"content\":", "\"content\":null,\"content\":"),
                chat(LAB).replace("\"assistant\"", "\"user\""),
                chat(LAB).replace("\"assistant\"", "\"assistant\",\"refusal\":\"no\"")
        }) rejects(new Exchange(false, bad));
        for (int status : new int[]{301, 302, 307, 308, 401, 429, 503}) {
            Exchange x = new Exchange(true, stream);
            x.status = status;
            rejects(x);
            check(x.reads == 0);
        }
        Exchange mime = new Exchange(true, stream);
        mime.type = "text/html";
        rejects(mime);
        Exchange large = new Exchange(true, stream);
        large.declared = 262145;
        rejects(large);
        check(large.reads == 0);
        char[] pad = new char[262145];
        Arrays.fill(pad, ' ');
        rejects(new Exchange(false, new String(pad) + chat(LAB)));
        rejects(new Exchange(true, ":" + new String(pad) + "\n" + stream));
        Exchange invalidUtf8 = new Exchange(true, "");
        invalidUtf8.input = new ByteArrayInputStream(new byte[]{(byte)0xc3});
        rejects(invalidUtf8);
        Exchange timeout = new Exchange(true, "");
        timeout.input = new InputStream() {
            @Override public int read() throws IOException { throw new java.net.SocketTimeoutException(); }
        };
        rejects(timeout);
        Exchange once = new Exchange(false, chat(LAB));
        CloudPlanner singleUse = new CloudPlanner(once);
        check(LAB.equals(singleUse.request(CONFIG, false)));
        try {
            singleUse.request(CONFIG, false);
            throw new AssertionError("A second request was allowed");
        } catch (IOException expected) { check(once.opens == 1); }
        Exchange early = new Exchange(true, stream);
        CloudPlanner stopped = new CloudPlanner(early);
        stopped.cancel();
        try {
            stopped.request(CONFIG, true);
            throw new AssertionError("Cancellation ignored");
        } catch (IOException expected) { check(early.opens == 0); }
        Exchange late = new Exchange(true, stream);
        CloudPlanner running = new CloudPlanner(late);
        late.input = new InputStream() {
            @Override public int read() throws IOException {
                running.cancel();
                try { check(late.closed.await(2, TimeUnit.SECONDS)); }
                catch (InterruptedException interrupted) { throw new IOException(); }
                return -1;
            }
        };
        try {
            running.request(CONFIG, true);
            throw new AssertionError("In-flight cancellation ignored");
        } catch (IOException expected) { check(late.reads == 1 && late.opens == 1); }
    }

    public static void main(String[] args) throws Exception { run(); }
}
