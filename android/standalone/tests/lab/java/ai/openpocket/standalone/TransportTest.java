package ai.openpocket.standalone;

import android.os.SystemClock;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.SocketTimeoutException;
import java.net.URL;
import java.net.URLConnection;
import java.net.URLStreamHandler;
import java.nio.charset.StandardCharsets;
import java.security.cert.Certificate;
import java.util.Collections;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

import javax.net.ssl.HttpsURLConnection;

/**
 * One fresh TestLab :transport process per independent run. ModelClient and its validators
 * are the production sources. The only replaced component is the HTTPS connection object.
 */
public final class TransportTest {
    private static final String BASE="https://example.invalid/v1";
    private static final String ENDPOINT=BASE+"/chat/completions";
    private static final String GOAL="点击 Mark，输入 你好";
    private static final String TAP="{\"type\":\"tap_element\",\"elementId\":\"e1\"}";
    private static final String ACTIONS="{\"actions\":["+TAP+"]}";
    private static String cached;
    private static volatile Exchange pending;
    private static final StringBuilder report=new StringBuilder();
    private static String phase;
    private static int groups;

    private enum Fault { NONE, CONNECT_TIMEOUT, READ_TIMEOUT, CANCEL_READ, EXPIRE_BEFORE_WRITE }

    private static final class Exchange {
        final int code;
        final byte[] response;
        final Fault fault;
        final CountDownLatch reading=new CountDownLatch(1);
        final CountDownLatch closed=new CountDownLatch(1);
        final ByteArrayOutputStream sent=new ByteArrayOutputStream();
        int attempts, responseReads, declaredLength=-1;
        long deadline;
        Exchange(int code,String data,Fault fault) {
            this.code=code;
            this.fault=fault;
            response=data.getBytes(StandardCharsets.UTF_8);
        }
    }

    private static final class MemoryConnection extends HttpsURLConnection {
        private final Exchange x;
        MemoryConnection(URL url, Exchange x) { super(url); this.x=x; }
        @Override public void setFixedLengthStreamingMode(int size) {
            super.setFixedLengthStreamingMode(size);
            x.declaredLength=size;
        }
        @Override public void connect() { throw new AssertionError("network forbidden"); }
        @Override public void disconnect() { x.closed.countDown(); }
        @Override public boolean usingProxy() { return false; }
        @Override public String getCipherSuite() { throw new AssertionError("TLS not simulated"); }
        @Override public Certificate[] getLocalCertificates() { return null; }
        @Override public Certificate[] getServerCertificates() { return null; }
        @Override public OutputStream getOutputStream() throws IOException {
            verify("POST".equals(getRequestMethod()) && getDoOutput() && !getUseCaches());
            verify(!getInstanceFollowRedirects());
            verify(getConnectTimeout()==12000 && getReadTimeout()==18000);
            verify("application/json; charset=utf-8".equals(getRequestProperty("Content-Type")));
            verify("application/json".equals(getRequestProperty("Accept")));
            verify(("Bearer "+token()).equals(getRequestProperty("Authorization")));
            if (x.fault==Fault.CONNECT_TIMEOUT) throw new SocketTimeoutException();
            if (x.fault==Fault.EXPIRE_BEFORE_WRITE) {
                SystemClock.sleep(Math.max(0,x.deadline-SystemClock.elapsedRealtime()+5));
            }
            return x.sent;
        }
        @Override public int getResponseCode() { return x.code; }
        @Override public String getHeaderField(String name) {
            return "Location".equalsIgnoreCase(name)?"https://example.invalid/never-follow":null;
        }
        @Override public InputStream getInputStream() throws IOException {
            x.responseReads++;
            if (x.fault==Fault.READ_TIMEOUT) throw new SocketTimeoutException();
            if (x.fault!=Fault.CANCEL_READ) return new ByteArrayInputStream(x.response);
            return new InputStream() {
                @Override public int read() { throw new AssertionError("expected buffered read"); }
                @Override public int read(byte[] data,int off,int len) throws IOException {
                    x.reading.countDown();
                    try {
                        verify(x.closed.await(3,TimeUnit.SECONDS));
                    } catch (InterruptedException interrupted) { throw new AssertionError(interrupted); }
                    // Even a successful read after disconnect must be discarded by the client.
                    verify(len>=x.response.length);
                    System.arraycopy(x.response,0,data,off,x.response.length);
                    return x.response.length;
                }
            };
        }
    }

    private static void install() {
        URL.setURLStreamHandlerFactory(protocol -> {
            if (!"https".equals(protocol)) return null;
            return new URLStreamHandler() {
                @Override protected URLConnection openConnection(URL url) {
                    Exchange x=pending;
                    verify(x!=null && ENDPOINT.equals(url.toExternalForm()));
                    verify(++x.attempts==1);
                    return new MemoryConnection(url,x);
                }
            };
        });
    }

    private static void verify(boolean ok) { if (!ok) throw new AssertionError(); }
    private static void begin(String name) { phase=name; }
    private static void pass() { report.append("PASS  ").append(phase).append('\n'); groups++; }
    private static String token() { return "synthetic-"+"transport-only"; }

    private static ModelClient client() {
        Screen screen=new Screen(10);
        screen.items.add(new Screen.Item("e1","Mark","","private-id",false,false,true,false));
        screen.items.add(new Screen.Item("e2","","Sample","",true,true,false,false));
        screen.items.add(new Screen.Item("e3","hidden editor text","other","",true,false,false,false));
        screen.items.add(new Screen.Item("e4","password","","",false,false,true,false));
        screen.items.add(new Screen.Item("e5","","","",false,false,false,true));
        ModelConfig config=new ModelConfig(BASE,"fixture-model",token(),GOAL);
        return new ModelClient(config,screen,Collections.singletonList("CHECK"));
    }

    private static String reply(String json) throws JSONException {
        JSONObject message=new JSONObject().put("role","assistant").put("content",json);
        JSONObject item=new JSONObject().put("message",message).put("finish_reason","stop");
        return new JSONObject().put("choices",new JSONArray().put(item)).toString();
    }
    private static String action(String type,String field,String value) throws JSONException {
        JSONObject item=new JSONObject().put("type",type).put(field,value);
        return reply(new JSONObject().put("actions",new JSONArray().put(item)).toString());
    }
    private static String padded(String message,int bytes) {
        return message+" ".repeat(bytes-message.getBytes(StandardCharsets.UTF_8).length);
    }
    private static Suggestion request(ModelClient client,Exchange x,long duration) throws Exception {
        x.deadline=SystemClock.elapsedRealtime()+duration;
        pending=x;
        try {
            return client.request(x.deadline);
        } finally {
            pending=null;
            if (x.attempts>0) verify(x.attempts==1 && x.closed.getCount()==0);
        }
    }
    private static Suggestion success(String reply) throws Exception {
        Exchange x=new Exchange(200,reply,Fault.NONE);
        Suggestion suggestion=request(client(),x,6000);
        verify(x.attempts==1 && x.responseReads==1 && x.declaredLength==x.sent.size());
        return suggestion;
    }
    private static void refuses(String reply) throws Exception {
        Exchange x=new Exchange(200,reply,Fault.NONE);
        try {
            request(client(),x,6000);
            throw new AssertionError();
        } catch (IOException | JSONException | IllegalStateException | IllegalArgumentException expected) {
            verify(x.attempts==1 && x.responseReads==1 && x.sent.size()>0);
        }
    }
    private static void ioFailure(ModelClient c,Exchange x,long duration) throws Exception {
        try {
            request(c,x,duration);
            throw new AssertionError();
        } catch (IOException expected) {
            boolean timeout=x.fault==Fault.CONNECT_TIMEOUT || x.fault==Fault.READ_TIMEOUT;
            verify((expected instanceof SocketTimeoutException)==timeout);
        }
    }
    private static void execute() throws Exception {
        begin("HTTPS factory / no socket");
        install();
        String valid=reply(ACTIONS);
        ModelClient client=client();
        Exchange post=new Exchange(200,valid,Fault.NONE);
        Suggestion tap=request(client,post,6000);
        verify(post.attempts==1 && post.responseReads==1 && "Mark".equals(tap.step.value));
        pass();

        begin("POST / auth / UTF-8 / redaction");
        String sent=post.sent.toString("UTF-8");
        verify(post.declaredLength==post.sent.size() && post.sent.size()>sent.length());
        verify(!sent.contains(token()) && !sent.contains("hidden editor text")
                && !sent.contains("private-id") && !sent.contains("password"));
        JSONObject body=new JSONObject(sent);
        verify("fixture-model".equals(body.getString("model")) && !body.getBoolean("stream"));
        JSONArray messages=body.getJSONArray("messages");
        verify(messages.length()==2 && "system".equals(messages.getJSONObject(0).getString("role")));
        JSONObject user=messages.getJSONObject(1);
        verify("user".equals(user.getString("role")) && client.payload.equals(user.getString("content")));
        JSONObject payload=new JSONObject(client.payload);
        verify(GOAL.equals(payload.getString("goal")) && payload.getJSONArray("visible").length()==3);
        verify("CHECK".equals(payload.getJSONArray("previousActions").getString(0)));
        pass();

        begin("Tap / type / scroll / finish");
        verify(tap.step.kind==Commands.Kind.TAP && "e1".equals(tap.item.id));
        Suggestion type=success(action("type","text","你好"));
        verify("你好".equals(type.step.value) && "e2".equals(type.item.id));
        verify(success(action("swipe","direction","up")).step.kind==Commands.Kind.SCROLL_DOWN);
        verify("完成".equals(success(action("finish","summary","完成")).answer));
        pass();

        begin("3xx, 401, 429, 500: no follow/retry");
        for (int code:new int[]{301,302,303,307,308,401,429,500}) {
            Exchange x=new Exchange(code,valid,Fault.NONE);
            ioFailure(client(),x,6000);
            verify(x.attempts==1 && x.responseReads==0 && x.sent.size()>0);
        }
        pass();

        begin("Connect / read timeout");
        for (Fault fault:new Fault[]{Fault.CONNECT_TIMEOUT,Fault.READ_TIMEOUT}) {
            Exchange x=new Exchange(200,valid,fault);
            ioFailure(client(),x,6000);
            verify(x.attempts==1 && (x.sent.size()==0)==(fault==Fault.CONNECT_TIMEOUT));
        }
        pass();

        begin("Expired deadline / pre-write cutoff");
        Exchange expired=new Exchange(200,valid,Fault.NONE);
        ioFailure(client(),expired,0);
        verify(expired.attempts==0);
        Exchange slow=new Exchange(200,valid,Fault.EXPIRE_BEFORE_WRITE);
        ioFailure(client(),slow,250);
        verify(slow.attempts==1 && slow.sent.size()==0 && slow.responseReads==0);
        pass();

        begin("Cancel before open / during read");
        ModelClient early=client();
        early.cancel();
        Exchange skipped=new Exchange(200,valid,Fault.NONE);
        ioFailure(early,skipped,6000);
        verify(skipped.attempts==0);
        Exchange blocked=new Exchange(200,valid,Fault.CANCEL_READ);
        ModelClient inflight=client();
        CountDownLatch cancelled=new CountDownLatch(1);
        Thread stop=new Thread(() -> {
            try {
                if (blocked.reading.await(3,TimeUnit.SECONDS)) {
                    inflight.cancel();
                    cancelled.countDown();
                }
            } catch (InterruptedException ignored) { Thread.currentThread().interrupt(); }
        },"Lab-cancel");
        stop.start();
        ioFailure(inflight,blocked,6000);
        stop.join(3500);
        verify(cancelled.getCount()==0 && blocked.attempts==1 && blocked.responseReads==1 && !stop.isAlive());
        pass();

        begin("65,536 bytes OK / 65,537 rejected");
        String utf8=action("finish","summary","完成");
        verify("完成".equals(success(padded(utf8,65536)).answer));
        refuses(padded(utf8,65537));
        pass();

        begin("1,024 chars OK / 1,025 rejected");
        verify(success(reply(padded(ACTIONS,1024))).step.kind==Commands.Kind.TAP);
        refuses(reply(padded(ACTIONS,1025)));
        pass();

        begin("Malformed, tool call, extra actions");
        refuses("{");
        refuses(valid.replace("\"stop\"","\"length\""));
        JSONObject tool=new JSONObject(valid);
        tool.getJSONArray("choices").getJSONObject(0).getJSONObject("message")
                .put("tool_calls",new JSONArray());
        refuses(tool.toString());
        refuses(reply("{\"actions\":["+TAP+","+TAP+"]}"));
        refuses(reply(ACTIONS+"{}"));
        refuses(action("type","text","not the goal"));
        refuses(action("tap_element","elementId","e9"));
        refuses(action("other","text","no"));
        pass();
    }

    public static synchronized String run() {
        if (cached==null) {
            try {
                execute();
                cached=report+"\n"+groups+" / 10 groups passed";
            } catch (Exception | AssertionError failed) {
                cached=report+"\nFAIL  "+phase+" ("+failed.getClass().getSimpleName()+")";
            } catch (Error unavailable) {
                // The platform throws Error if another factory owns this process. Never fall back to networking.
                if (!"HTTPS factory / no socket".equals(phase)) throw unavailable;
                cached="FAIL  HTTPS factory unavailable";
            }
        }
        return cached;
    }
}
