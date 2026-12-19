package ai.openpocket.standalone;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.cert.Certificate;
import javax.net.ssl.HttpsURLConnection;

/** No Android SDK, socket, account or external provider required. The real CloudPlanner
 * reads in-memory Chat Completions / Responses envelopes via its injected transport. */
public final class GoalModelBindingTest {
    private static int checks;
    private static void check(boolean ok,String label) {
        checks++;
        if (!ok) throw new AssertionError(label);
    }

    private static String calc(String expression) {
        // Deliberately reverse the fields: CloudPlanner, not the binder, processes wire JSON.
        return "{ \"expression\" : "+CloudPlanner.quote(expression)+", \"app\": \"calculator\" }";
    }
    private static String lab(String value) {
        return "{\"text\":"+CloudPlanner.quote(value)+",\"app\":\"lab\"}";
    }

    private static byte[] envelope(boolean subscription,String proposal) {
        String escaped=CloudPlanner.quote(proposal);
        String body=subscription
                ? "data: {\"type\":\"response.output_text.delta\",\"delta\":"+escaped+"}\n\n"
                 +"data: {\"type\":\"response.completed\",\"response\":{\"status\":\"completed\","
                 +"\"output\":[{\"type\":\"message\",\"status\":\"completed\",\"role\":\"assistant\","
                 +"\"content\":[{\"type\":\"output_text\",\"text\":"+escaped+"}]}]}}\n\n"
                : "{\"choices\":[{\"finish_reason\":\"stop\",\"message\":{\"role\":\"assistant\","
                 +"\"content\":"+escaped+"}}]}";
        return body.getBytes(StandardCharsets.UTF_8);
    }

    private static final class Memory implements CloudPlanner.Transport {
        final boolean subscription;
        final byte[] reply;
        final ByteArrayOutputStream sent=new ByteArrayOutputStream();
        int opens;
        boolean closed;

        Memory(boolean subscription,String proposal) {
            this.subscription=subscription;
            reply=envelope(subscription,proposal);
        }
        @Override public HttpsURLConnection open(URL url) {
            check(++opens==1,"No retries or alternate service");
            check((subscription?"https://api.openai.com/v1/responses":"https://fixture.invalid/v1/chat/completions")
                    .equals(url.toString()),"Wrong route");
            return new HttpsURLConnection(url) {
                @Override public void connect() { throw new AssertionError("No socket allowed"); }
                @Override public void disconnect() { closed=true; }
                @Override public boolean usingProxy() { return false; }
                @Override public String getCipherSuite() { return "synthetic"; }
                @Override public Certificate[] getLocalCertificates() { return null; }
                @Override public Certificate[] getServerCertificates() { return null; }
                @Override public int getResponseCode() { return 200; }
                @Override public long getContentLengthLong() { return reply.length; }
                @Override public String getContentType() { return subscription?"text/event-stream":"application/json"; }
                @Override public OutputStream getOutputStream() { return sent; }
                @Override public InputStream getInputStream() { return new ByteArrayInputStream(reply); }
            };
        }

        GoalPlan plan(GoalPlan expected) throws Exception {
            GoalModelBinding.requireSupported(expected);
            ModelConfig config=new ModelConfig("https://fixture.invalid/v1","fixture","synthetic",expected.goal);
            String response=new CloudPlanner(this).request(config,subscription);
            String body=sent.toString(StandardCharsets.UTF_8);
            String original="{\"role\":\"user\",\"content\":"+CloudPlanner.quote(expected.goal)+"}";
            check(body.contains(original) && body.indexOf(original)==body.lastIndexOf(original),
                    "Original natural language must be transmitted exactly once");
            check(!body.contains("synthetic") && !body.contains("screenshot"),"Request leaked test metadata");
            return GoalModelBinding.bind(expected,response);
        }
    }

    private static void equivalent(String task,String proposal) throws Exception {
        GoalPlan expected=GoalPlan.parse(task);
        for (boolean subscription:new boolean[]{false,true}) {
            Memory transport=new Memory(subscription,proposal);
            GoalPlan actual=transport.plan(expected);
            check(actual==expected && actual.goal.equals(task.trim()),"Execution must retain the original local intent");
            check(transport.closed && transport.opens==1,"Missing or incomplete transport");
        }
    }

    private static void rejected(String task,String proposal,boolean beforeRequest) throws Exception {
        for (boolean subscription:new boolean[]{false,true}) {
            Memory transport=new Memory(subscription,proposal);
            try {
                transport.plan(GoalPlan.parse(task));
                throw new AssertionError("Executed an unsupported or mismatching proposal");
            } catch (IllegalArgumentException | IOException expected) {
                check(transport.opens==(beforeRequest?0:1),"Wrong refusal stage");
                check(transport.closed!=beforeRequest,"Unexpected connection state");
            }
        }
    }

    private static Screen display(String id,String value) {
        Screen s=new Screen(21);
        String type=id.equals("formula")?"EditText":"TextView";
        s.items.add(new Screen.Item("e1",value,"","com.google.android.calculator:id/"+id
                +":android.widget."+type+":[1,2][3,4]",false,false,false,false));
        return s;
    }

    private static GoalPlan groups(Memory memory,String text) throws Exception {
        AutomaticRequest instruction=AutomaticRequest.parse(text,true);
        check(instruction.calculator(),"Only the system calculator is allowed");
        try { instruction.local(); throw new AssertionError("Local fallback"); }
        catch (IllegalStateException expected) { check(true,"No fallback"); }
        ModelConfig cfg=new ModelConfig("https://fixture.invalid/v1","fixture","synthetic",text);
        return instruction.propose(new CloudPlanner(memory),cfg,memory.subscription);
    }

    private static void quantityCases() throws Exception {
        String task="每盒 12 支笔，有 3 盒，另外还有 4 支，一共有多少支？";
        for (boolean sub:new boolean[]{false,true}) {
            for (String[] sample:new String[][]{
                    {task,"3*12+4","40"},{task,"12*3+4","40"},
                    {"请帮我用系统计算器算一下：有两箱，每箱十二瓶水，用掉了五瓶，还剩多少瓶？","12*2-5","19"},
                    {"每袋有９个苹果，共６袋，拿走了６个苹果，剩下几个苹果？","6*9-6","48"},
                    {"每包三张卡片有两包减去六张还剩多少","2*3-6","0"},
                    {"有十盒，每盒九十九支笔，另有九支，总共有几支笔？","10*99+9","999"}}) {
                Memory memory=new Memory(sub,calc(sample[1]));
                GoalPlan goal=groups(memory,sample[0]);
                check(memory.closed && memory.opens==1,"One complete round trip");
                String body=memory.sent.toString(StandardCharsets.UTF_8);
                check(body.contains(sample[0]) && body.indexOf(sample[0])==body.lastIndexOf(sample[0])
                        && !body.contains("synthetic") && !body.contains("screen") && body.contains("N*M+K"),"Task only");
                String keys=sample[1].replace('*','×');
                check(goal.goal.equals(sample[0]) && goal.result.equals(sample[2]) && goal.plan.expression.equals(keys),
                        "Bind operands and formula to original instruction");
                int steps=keys.length()+1;
                for (int i=1;i<steps;i++) {
                    String prefix=keys.substring(0,i);
                    check(AutoCheck.verifyPrefix(display("formula",prefix),goal,i),"Verify each prefix");
                    check(!AutoCheck.verifyPrefix(display("formula",prefix+"0"),goal,i),"Unexpected key must stop");
                }
                check(AutoCheck.verifyPrefix(display("result_final",goal.result),goal,steps),"Final observed");
                check(!AutoCheck.verifyPrefix(display("result_preview",goal.result),goal,steps),"Preview is not final");
                check(!AutoCheck.verifyPrefix(display("result_final","1"),goal,steps),"Wrong final result");
            }
            for (String rejected:new String[]{"每盒12支笔，有3盒，另外还有4本书，一共有多少支？",
                    task.replace("多少支","多少个"),task.replace("12","1 2"),task+"再点清除",
                    "不要"+task,task.replace("3 盒","3 箱"),task.replace("12","0"),
                    task.replace("4 支","4 支铅笔"),task.replace("另外还有 4","用掉 46"),
                    "每盒99支笔有10盒另外还有10支一共多少支","每袋1个球有三袋又有3个苹果多少个"}) {
                Memory memory=new Memory(sub,calc("12*3+4"));
                try { groups(memory,rejected); throw new AssertionError(rejected); }
                catch (IllegalArgumentException expected) { check(memory.opens==0,"Reject before model"); }
            }
            for (String proposal:new String[]{calc("12*3-4"),calc("9*4+4"),calc("3*13+1"),calc("40"),
                    calc("36+4"),calc("12*3+04"),calc("3*12+5"),calc("12*3+4+1"),lab("40"),
                    "{\"app\":\"unsupported\"}","{\"app\":\"calculator\",\"expression\":\"3*12+4\",\"tap\":1}"}) {
                Memory memory=new Memory(sub,proposal);
                try { groups(memory,task); throw new AssertionError(proposal); }
                catch (IOException | IllegalArgumentException expected) { check(memory.opens==1 && memory.closed,"Stop"); }
            }
            Memory m=new Memory(sub,calc("3*12+4"));
            try {
                AutomaticRequest.parse(task,true).propose(new CloudPlanner(m),
                        new ModelConfig("https://fixture.invalid/v1","fixture","synthetic","另一个任务"),sub);
                throw new AssertionError("Changed goal");
            } catch (IllegalArgumentException expected) { check(m.opens==0,"No request"); }
        }
        try { AutomaticRequest.parse(task,false); throw new AssertionError("Missing model"); }
        catch (IllegalArgumentException expected) { check(expected.getMessage().contains("选择模型"),"Require model"); }
        check(AutomaticRequest.parse("十八乘以九",false).local().result.equals("162"),"Original local route");
    }

    public static void main(String[] args) throws Exception {
        quantityCases();
        equivalent("请用系统计算器计算三十六加二十八并核对结果",calc("36+28"));
        equivalent("计算 ３６＋２８",calc("36+28"));
        equivalent("打开计算器，帮我算一下：一百零七减去六十七",calc("107-67"));
        equivalent("How much is twenty-six times thirteen?",calc("26*13"));
        equivalent("请用计算器算 99 ÷ 3",calc("99/3"));
        equivalent("九减九",calc("9-9"));
        equivalent("在 Pocket Lab 输入 你好，点击 Mark，检查 Marked",lab("你好"));
        equivalent("type \"OpenPocket42\" then tap Mark then check Marked",lab("OpenPocket42"));
        equivalent("输入「不要」点击Mark检查Marked",lab("不要"));
        String limit="Ab".repeat(12);
        equivalent("输入 "+limit+"；点击 Mark；检查 Marked",lab(limit));

        for (String input:new String[]{"计算1+2再打开相机","输入你好不要点击Mark检查Marked",
                "输入你好点Mark检查Marked并发送","计算八除以三","123-111","3+4+5","12345 6",
                "type NEVER tap Mark check Marked","请打开支付应用","what is 9 plus 7 or 8?"}) {
            rejected(input,calc("3+4"),true);
        }
        // Some unambiguous local instructions are intentionally outside the cloud contract.
        for (String input:new String[]{"输入「Hello World」点Mark检查Marked",
                "输入 "+limit+"z；点击 Mark；检查 Marked","计算九百九十九减去一百二十三"}) {
            GoalPlan local=GoalPlan.parse(input);
            check(!local.plan.steps.isEmpty(),"The local plan must remain available");
            rejected(input,calc("1+2"),true);
        }

        String sum="36+28";
        for (String proposal:new String[]{calc("28+36"),calc("32+32"),calc("36-28"),calc("36*28"),
                calc("128/2"),calc("36+29"),calc("999+999"),lab("64"),"{\"app\":\"unsupported\"}"}) {
            rejected(sum,proposal,false);
        }
        for (String proposal:new String[]{lab("hello"),lab("Hello2"),lab("别点"),calc("3+4"),
                "{\"app\":\"lab\",\"text\":\"Hello\",\"then\":\"exit\"}"}) {
            rejected("输入 Hello 点 Mark 检查 Marked",proposal,false);
        }
        for (String raw:new String[]{null,"","{\"app\":\"unsupported\"}",calc(sum),
                "{\"app\":\"calculator\",\"expression\":\"36+28\",\"extra\":true}"}) {
            boolean failed=false;
            try { GoalModelBinding.bind(GoalPlan.parse(sum),raw); }
            catch (IllegalArgumentException expected) { failed=true; }
            check(failed,"Unprocessed text must not authorize execution");
        }
        System.out.println("GoalModelBinding: "+checks+" checks passed (in-memory chat + SSE)");
    }
}
