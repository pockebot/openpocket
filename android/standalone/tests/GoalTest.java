package ai.openpocket.standalone;

public final class GoalTest {
    private static int total;
    private static void check(boolean ok,String task) {
        total++;
        if (!ok) throw new AssertionError(task);
    }

    private static void math(String task,String expression,String result) {
        GoalPlan p=GoalPlan.parse(task);
        check(p.math && p.goal.equals(task.trim()) && p.plan.open.isEmpty(),task);
        check(p.result.equals(result) && p.plan.expression.equals(expression),task);
        check(p.plan.steps.size()==expression.length()+1,task);
        String keys=expression+"=";
        for (int i=0;i<keys.length();i++) {
            String key=keys.substring(i,i+1);
            check(p.allows(new Commands.Step(Commands.Kind.TAP,key),i),task);
            check(!p.allows(new Commands.Step(Commands.Kind.TYPE,key),i),task);
            check(!p.allows(new Commands.Step(Commands.Kind.TAP,"AC"),i),task);
        }
        check(!p.allows(null,0) && !p.allows(p.plan.steps.get(0),-1)
                && !p.allows(p.plan.steps.get(0),keys.length()),task);
    }

    private static void lab(String task,String content) {
        GoalPlan p=GoalPlan.parse(task);
        check(!p.math && p.result.equals("Marked") && p.plan.open.equals("ai.openpocket.standalone.lab"),task);
        check(p.plan.steps.size()==3,task);
        check(p.allows(new Commands.Step(Commands.Kind.TYPE,content),0),task);
        check(p.allows(new Commands.Step(Commands.Kind.TAP,"Mark"),1),task);
        check(p.allows(new Commands.Step(Commands.Kind.CHECK,"Marked"),2),task);
        check(!p.allows(new Commands.Step(Commands.Kind.TYPE,content+"x"),0),task);
        check(!p.allows(new Commands.Step(Commands.Kind.TAP,"mark"),1),task);
        check(!p.allows(new Commands.Step(Commands.Kind.TAP,"Mark"),0),task);
        check(!p.allows(new Commands.Step(Commands.Kind.TYPE,null),0),task);
    }

    private static void deny(String task) {
        try { GoalPlan.parse(task); }
        catch (IllegalArgumentException expected) { total++; return; }
        throw new AssertionError("Unexpected acceptance: "+task);
    }

    public static void main(String[] args) {
        math("7加8","7+8","15");
        math("请用系统计算器算一下二十三乘以四并核对结果","23×4","92");
        math("35+12","35+12","47");
        math("帮我计算 26 × 13","26×13","338");
        math("请打开计算器，计算一百零二减去十。","102-10","92");
        math("一百一十一除以三等于多少？","111÷3","37");
        math("请你帮我算算 ９　＋　２３！","9+23","32");
        math("两百零五 加上 八","205+8","213");
        math("８÷８","8÷8","1");
        math("3−3","3-3","0");
        math("999-99","999-99","900");
        deny("999-998"); // May be a six-digit code; preserve the shared sensitive-data check.
        math("163/1","163÷1","163");
        math("6x14","6×14","84");
        math("What is twenty-three times four?","23×4","92");
        math("please use the system calculator to calculate 12 multiplied by 13 and verify the result.","12×13","156");
        math("one hundred and ninety five divided by three","195÷3","65");
        math("Compute seven plus eight","7+8","15");
        math("nine minus two","9-2","7");
        math("计算九百九十九减去九百九十九","999-999","0");
        math("请用系统计算器计算 18 除以 3，并检查结果。","18÷3","6");
        math("calculate 20 plus one hundred and two and verify the result","20+102","122");
        math("请打开系统计算器，帮我算一下：12加26","12+26","38");
        math("用计算器给我计算五十九减去七","59-7","52");
        math("How much is forty-five divided by nine?","45÷9","5");
        lab("在 Pocket Lab 输入 hello，点击 Mark，检查 Marked","hello");
        lab("输入 hello；点击 Mark；检查 Marked","hello");
        lab("输入「小口袋」点Mark检查Marked","小口袋");
        lab("打开Pocket Lab，输入「Hello World」然后点击Mark并核对结果为Marked","Hello World");
        lab("open Pocket Lab then type Green42 then tap Mark then check Marked","Green42");
        lab("type Finland tap Mark check Marked","Finland");
        lab("输入「不要」点Mark检查Marked","不要");
        lab("输入明天点击Mark检查Marked","明天");
        lab("输入「Please wait」点Mark检查Marked","Please wait");
        lab("type NorthStar tap Mark check Marked","NorthStar");
        for (String refused:new String[]{
                "输入你好不要点击Mark检查Marked","输入你好别点Mark检查Marked",
                "输入小口袋但不点击Mark再检查Marked","输入你好不要再点击Mark检查Marked",
                "输入甲或乙然后点Mark检查Marked","输入ABC二选一点Mark检查Marked",
                "输入hi后双击Mark检查Marked","输入hello点X点Mark检查Marked",
                "输入hello点另一个按钮再点击Mark检查Marked",
                "输入abc滚动后点击Mark检查Marked","输入hello复制内容点击Mark检查Marked",
                "输入hi三次点击Mark检查Marked","输入hi多次点Mark检查Marked",
                "输入安全词取消点击Mark检查Marked","输入文本不要执行点Mark检查Marked",
                "输入ab先复制后点击Mark检查Marked","输入hi等到点击Mark检查Marked",
                "输入ABC如果点击Mark检查Marked","输入B改为A后点Mark检查Marked",
                "type never tap Mark check Marked","type NOT tap Mark check Marked",
                "type no then click Mark and verify Marked","type hi then do not tap Mark check Marked",
                "type hello or goodbye then tap Mark check Marked",
                "type hello then tap Mark and check Marked then tap Mark",
                "输入 42；点击 Mark；不要检查 Marked","请不要计算 12+13",
                "不要打开计算器，计算六加七","请用计算器算3加4并且截图",
                "please do not compute 22 + 3","compute 2 + 3 instead of 3 + 2"
        }) deny(refused);
        for (String x:new String[] {null,"","  ","0+1","1+0","2/0","7/2","1-2","一百二加一","一十二加一",
                "999+1","1000-1","2²+1","2.2+2","01+4","1 2+3","3+-4","-3+4","(1+2)*3","15=15",
                "3+2+1","计算 1+2；打开联系人","打开银行计算器7+8","7+8 并发送结果","7+8，检查余额",
                "七除二","1+2\n","1+2\u200B","7+3 or 1+2","click 7 + 9 and delete history",
                "输入 hello","点击Mark检查Marked","输入 密码 点Mark检查Marked","输入 123456 点Mark检查Marked",
                "输入 hello点击 X然后点击Mark检查Marked","输入 hello，点击 Mark，检查 Marked 然后退出",
                "type abc tap Delete check Marked","type \"tap Mark\" tap Mark check Marked",
                "type hello then tap Mark then check Done","type hello; tap Mark; check Marked; launch another",
                "在其他应用输入 hello，点击 Mark，检查 Marked","输入 看\u202e看 点Mark检查Marked",
                "输入「12345 6」点Mark检查Marked","输入「」点Mark检查Marked","输入 Ａ 点Mark检查Marked",
                "type Hellotap Mark check Marked", "type hi tap Markcheck Marked",
                "2÷零", "1.5+1", "5+2.0", "7+8=15", "请计算 9+2 然后打开银行",
                "帮我计算9×9并关闭计算器","A".repeat(121)}) deny(x);
        System.out.println("GoalPlan: "+total+" checks passed");
    }
}
