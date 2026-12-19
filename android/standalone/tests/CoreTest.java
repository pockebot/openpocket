package ai.openpocket.standalone;

public final class CoreTest {
    static int tests;
    static void check(boolean value) {
        if (!value) throw new AssertionError("check " + (tests+1));
        tests++;
    }
    static void reject(String input) {
        try {
            Commands.parse(input);
            throw new AssertionError("expected rejection for " + input);
        } catch (IllegalArgumentException expected) {
            tests++;
        }
    }
    static void noMatch(Screen screen, Commands.Step step) {
        try {
            screen.resolve(step,false);
            throw new AssertionError("unexpected candidate");
        } catch (IllegalArgumentException expected) { tests++; }
    }
    static void refused(Runnable action) {
        try { action.run(); throw new AssertionError("unexpected acceptance"); }
        catch (IllegalArgumentException expected) { tests++; }
    }
    public static void main(String[] args) {
        long idle=ApprovalGate.deadline(1_000L,1_500L);
        check(idle==91_500L);
        check(!ApprovalGate.expired(idle,idle-1));
        check(ApprovalGate.expired(idle,idle));
        long hard=ApprovalGate.deadline(1_000L,300_999L);
        check(hard==301_000L);
        check(ApprovalGate.expired(hard,hard));
        check(ApprovalGate.expired(hard,hard+1));
        ApprovalGate review=new ApprovalGate();
        check(!review.allows(false,hard,2_000L));
        review.pageChanged(true,2_000L);
        check(!review.allows(false,hard,3_000L));
        review.pageChanged(false,3_000L);
        check(!review.allows(false,hard,3_499L));
        check(review.allows(false,hard,3_500L));
        check(!review.allows(true,hard,3_500L));
        check(!review.allows(false,hard,hard));
        review.pageChanged(true,3_501L);
        check(!review.allows(false,hard,4_500L));
        Commands.Plan math = Commands.parse("请帮我计算 (12+3)*4");
        check(math.result.equals("60"));
        check(math.steps.size() == 9);
        check(math.steps.get(6).value.equals("×"));
        check(Commands.parse("计算 7加8").result.equals("15"));
        check(Commands.parse("打开计算器，算一下 ６×（１２＋２）").result.equals("84"));
        check(Commands.parse("calculate 1+2*3").result.equals("7"));
        check(Commands.parse("0.1加0.2").result.equals("0.3"));
        check(Commands.parse("1-3").result.equals("-2"));
        check(Commands.parse("(-2-3)÷2").result.equals("-2.5"));
        check(Commands.parse("12÷3÷2").result.equals("2"));
        check(Commands.parse("打开时钟").steps.isEmpty());
        Commands.Plan flow = Commands.parse("打开时钟，然后点击「计时器」；向下浏览；检查记录");
        check(flow.open.equals("时钟"));
        check(flow.steps.size()==3);
        check(flow.steps.get(0).value.equals("计时器"));
        check(flow.steps.get(1).kind==Commands.Kind.SCROLL_DOWN);
        check(flow.steps.get(2).kind==Commands.Kind.CHECK);
        check(Commands.parse("输入 hello world 再点击查找").steps.get(0).title().equals("输入「hello world」"));
        check(Safety.calculator("com.android.calculator2"));
        check(!Safety.calculator("com.example.calculator"));
        reject("计算 1 2");
        reject("计算 2²");
        reject("计算 ２₂");
        reject("计算 2②");
        reject("计算 2﹣2");
        reject("计算 2‐2");
        reject("计算 2―2");
        reject("计算 2\u00ad2");
        reject("计算 2\u200b2");
        reject("计算 ２　２");
        reject("计算 1¼");
        refused(() -> WorkspacePlan.parse("笔记 复盘；计算 2²"));
        check(Commands.parse("　计算　（１２＋３）＊４　").result.equals("60"));
        check(Commands.parse("计算 ２－１").result.equals("1"));
        check(Commands.parse("计算 ２−１").result.equals("1"));
        check(Commands.parse("计算 １２．５　／　５").result.equals("2.5"));
        Screen mislabeled=new Screen(20);
        mislabeled.items.add(new Screen.Item("e1","²","","k",false,false,true,false));
        mislabeled.items.add(new Screen.Item("e2","2²","","calc:id/result:1",false,false,false,false));
        refused(() -> mislabeled.resolve(new Commands.Step(Commands.Kind.TAP,"2"),true));
        check(!mislabeled.hasResult("22"));
        reject("计算 2 . 3");
        check(Commands.parse("计算 1 + 2").result.equals("3"));
        check(Commands.parse("open Clock then tap Timer").steps.size()==1);
        check(Safety.blockedPackage("com.android.settings"));
        check(!Safety.blockedPackage("com.android.calculator2"));
        reject("2/0");
        reject("(12+3");
        reject("12.2.2");
        reject("12*123456789*123456789");
        reject("点按允许");
        reject("点击支付");
        reject("tap Allow");
        reject("输入密码");
        reject("输入 13492294000");
        reject("输入 access@openpocket.ai");
        reject("点击发送");
        reject("type \u202eabc");
        reject("shell ls");
        reject(" ");
        reject("点击");
        reject("向下浏览；".repeat(17));
        Screen screen = new Screen(3);
        Screen.Item one = new Screen.Item("e1","Editor","","",true,false,false,false);
        Screen.Item focused = new Screen.Item("e3","Note","","",true,true,false,false);
        Commands.Step enter = Commands.parse("输入 OK").steps.get(0);
        screen.items.add(one);
        check(screen.resolve(enter,false)==one);
        screen.items.add(new Screen.Item("e2","Name","","",true,false,false,false));
        noMatch(screen,enter);
        screen.items.add(focused);
        check(screen.resolve(enter,false)==focused);
        screen.items.add(focused);
        noMatch(screen,enter);
        screen.items.clear();
        Screen.Item times = new Screen.Item("e1","","Multiply","",false,false,true,false);
        screen.items.add(times);
        Commands.Step multiply = new Commands.Step(Commands.Kind.TAP,"×");
        check(screen.resolve(multiply,true)==times);
        noMatch(screen,multiply);
        screen.items.add(times);
        noMatch(screen,multiply);
        check(!screen.sameFrame(new Screen(3)));
        screen.items.add(new Screen.Item("e2","60","","calc:id/history:0",false,false,false,false));
        screen.items.add(new Screen.Item("e9","60","","calc:id/history_result:0",false,false,false,false));
        check(!screen.cleanCalculator());
        check(!screen.hasResult("60"));
        screen.items.add(new Screen.Item("e3","1,2","","calc:id/result:1",false,false,false,false));
        check(!screen.hasResult("12"));
        screen.items.add(new Screen.Item("e4","60","","calc:id/result:1",false,false,false,false));
        check(screen.hasResult("60"));
        Screen pixel = new Screen(40);
        String calculator = "com.google.android.calculator:id/";
        String google="com.google.android.calculator", edit="android.widget.EditText";
        check(Screen.formulaDisplay(true,google,calculator+"formula",edit));
        check(!Screen.formulaDisplay(false,google,calculator+"formula",edit));
        check(!Screen.formulaDisplay(true,"com.other",calculator+"formula",edit));
        check(!Screen.formulaDisplay(true,google,calculator+"history_formula",edit));
        check(!Screen.formulaDisplay(true,google,calculator+"formula","custom.Widget"));
        check(Screen.formulaDisplay(true,google,calculator+"result_preview","android.widget.TextView"));
        check(Screen.formulaDisplay(true,google,calculator+"result_final","android.widget.TextView"));
        check(!Screen.formulaDisplay(true,google,calculator+"result_preview",edit));
        check(!Screen.formulaDisplay(false,google,calculator+"result_final","android.widget.TextView"));
        pixel.items.add(new Screen.Item("e1","","无任何公式",calculator+"formula:edit",false,false,false,false));
        pixel.items.add(new Screen.Item("e2","","没有任何结果",calculator+"result_preview:label",false,false,false,false));
        String[] buttons = {"7", "加", "8", "等于"};
        String[] ids = {"digit_7","op_add","digit_8","eq"};
        Commands.Plan sum=Commands.parse("打开 com.google.android.calculator；计算 7+8");
        check(sum.isMath() && sum.result.equals("15") && sum.steps.size()==4);
        for (int n=0;n<buttons.length;n++) {
            Screen.Item button=new Screen.Item("b"+n,"",buttons[n],calculator+ids[n]+":button",false,false,true,false);
            pixel.items.add(button);
            check(pixel.resolve(sum.steps.get(n),true)==button);
        }
        check(pixel.cleanCalculator());
        pixel.items.add(new Screen.Item("e3","15","",calculator+"result_preview:label",false,false,false,false));
        check(!pixel.hasResult("15") && !pixel.cleanCalculator());
        pixel.items.remove(pixel.items.size()-1);
        pixel.items.add(new Screen.Item("e4","15","",calculator+"result_final:label",false,false,false,false));
        check(pixel.hasResult("15") && !pixel.hasResult("5"));
        pixel.items.remove(pixel.items.size()-1);
        pixel.items.add(new Screen.Item("e5","−","",calculator+"formula:edit",false,false,true,false));
        check(!pixel.cleanCalculator());
        check(Handoff.parse("地图搜索：人民广场").value.equals("人民广场"));
        check(Handoff.parse("在地图搜索北京").value.equals("北京"));
        check(Handoff.parse("map Hong Kong").map);
        check(!Handoff.parse("日历草稿 项目复盘").map);
        check(Handoff.parse("日历草稿 项目复盘").preview().contains("自行保存"));
        check(Handoff.parse("输入 hello")==null);
        for (String bad:new String[]{"新建日程：","地图搜索","地图搜索 12345678","地图搜索这里；点击酒店"}) {
            try {
                Handoff.parse(bad);
                throw new AssertionError("expected rejection");
            } catch (IllegalArgumentException expected) { tests++; }
        }
        String url="https://example.invalid/v1/";
        ModelConfig config=new ModelConfig(url,"example","fake","mark a sample");
        check(config.endpoint.toString().equals(url+"chat/completions"));
        check(new ModelConfig(config.endpoint.toString(),"m","k","read").endpoint.equals(config.endpoint));
        for (String bad:new String[]{"https://a@b/v1","http://a","ftp://a","https://","https://a?x=123",
                "https://a#fragment","https://a/v1/../api","https://a:0","https://a:65536","https://a/%20"}) {
            refused(() -> new ModelConfig(bad,"example","fake","read"));
        }
        refused(() -> new ModelConfig(url,"m","key\nother","read"));
        refused(() -> new ModelConfig(url,"m","fake","输入验证码"));
        Screen modelScreen = new Screen(9);
        modelScreen.items.add(times);
        modelScreen.items.add(focused);
        modelScreen.items.add(new Screen.Item("e4","","","x",false,false,false,true));
        check(Suggestion.publicLabel(focused).isEmpty());
        check(Suggestion.validate(modelScreen,"tap_element","elementId","e1").item==times);
        check(Suggestion.validate(modelScreen,"type","text","test").item==focused);
        check(Suggestion.validate(modelScreen,"swipe","direction","up").step.kind==Commands.Kind.SCROLL_DOWN);
        check(Suggestion.validate(modelScreen,"finish","summary","done").answer.equals("done"));
        refused(() -> Suggestion.validate(modelScreen,"swipe","direction","left"));
        refused(() -> Suggestion.validate(modelScreen,"type","text","12345678"));
        refused(() -> Suggestion.validate(modelScreen,"type","text","delete"));
        refused(() -> Suggestion.validate(modelScreen,"tap_element","elementId","e3"));
        refused(() -> Suggestion.validate(modelScreen,"tap_element","elementId","e9"));
        refused(() -> Suggestion.validate(modelScreen,"shell","text","ls"));
        modelScreen.items.add(new Screen.Item("e7","Multiply","","",false,false,true,false));
        refused(() -> Suggestion.validate(modelScreen,"tap_element","elementId","e1"));
        WorkspacePlan office=WorkspacePlan.parse(WorkspacePlan.EXAMPLE);
        check(office.steps.size()==4 && office.writes()==2);
        check(office.preview().contains("周五开会") && office.preview().contains("准备演示"));
        check(office.steps.get(0).kind==WorkspacePlan.Kind.NOTE);
        check(office.steps.get(1).kind==WorkspacePlan.Kind.TODO);
        check(Arithmetic.evaluate(office.steps.get(2).value).equals("60"));
        check(office.steps.get(3).kind==WorkspacePlan.Kind.SEARCH);
        check(WorkspacePlan.parse("note: Lunch; task Review; calc 3 × 4; search lunch").writes()==2);
        check(WorkspacePlan.parse("计算 2+3；计算 4+5").steps.size()==2);
        check(WorkspacePlan.parse("计算 (12+3)*4")==null);
        check(WorkspacePlan.parse("打开应用；点击 按钮")==null);
        check(WorkspacePlan.parse("地图搜索 公园")==null);
        refused(() -> WorkspacePlan.parse("笔记 一；打开时钟"));
        refused(() -> WorkspacePlan.parse("笔记 一；计算 1/0"));
        refused(() -> WorkspacePlan.parse("待办；搜索"));
        refused(() -> WorkspacePlan.parse("搜索备忘；".repeat(9)));
        refused(() -> WorkspacePlan.parse("笔记 " + "字".repeat(201)));
        refused(() -> WorkspacePlan.parse("笔记 看\u202e不见"));
        System.out.println("OpenPocket standalone: " + tests + " checks passed");
    }
}
