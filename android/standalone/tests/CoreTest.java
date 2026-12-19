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
    public static void main(String[] args) {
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
        System.out.println("OpenPocket standalone: " + tests + " checks passed");
    }
}
