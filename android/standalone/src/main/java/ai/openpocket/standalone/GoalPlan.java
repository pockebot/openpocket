package ai.openpocket.standalone;

import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** A complete, bounded intent. Never extract a convenient substring from a larger request. */
final class GoalPlan {
    private static final String LAB="ai.openpocket.standalone.lab";
    private static final int LIMIT=999;
    private static final Pattern UNSAFE=Pattern.compile("[\\p{C}\\p{Zl}\\p{Zp}]");
    private static final String POLITE="(?:请(?:你)?|麻烦)? *(?:帮我|给我)? *";
    private static final String MATH_PREFIX="(?:(?:please +)?(?:(?:use|open) +(?:the +)?(?:system +)?calculator(?: +to| +and|[,;:])? +)?"
            +"(?:calculate|compute|what +is|what's|how +much +is|evaluate) +|"+POLITE
            +"(?:(?:请用|使用|用|打开|在)? *(?:系统|手机|自带|谷歌|Google)? *计算器(?:里|中|上)? *[,;:]? *(?:帮我|给我)? *)?"
            +"(?:(?:算一下|算一算|计算一下|计算|算算|算) *:?)? *)";
    private static final String MATH_SUFFIX=" *(?:等于多少|是多少|等于几|是多少呢|的结果|=)?"
            +"(?: *[,;]? *(?:(?:并且|然后|并|再)? *(?:核对|检查|验证)(?:一下)?(?:计算)?结果"
            +"|(?:and +)?(?:check|verify) +(?:the +)?result))? *[。.!?]?";
    private static final String NUMBER="([1-9][0-9]{0,2}|[一二三四五六七八九十百零〇两]{1,6}|[a-z]{3,9}(?: +[a-z]{3,9}){0,4}?)";
    private static final Pattern CALC=Pattern.compile("^"+MATH_PREFIX+NUMBER
            +" *(加上?|减去?|乘以?|除以|[-+*/×÷−]|x"
            +"|\\b(?:plus|minus|times|multiplied +by|divided +by)\\b) *"+NUMBER+MATH_SUFFIX+"$",Pattern.CASE_INSENSITIVE);

    private static final String NEXT=" *(?:[,，;；、] *(?:然后|再|并|then\\b|and\\b)?|然后|再|并|\\bthen\\b|\\band\\b)? *";
    private static final Pattern LAB_TASK=Pattern.compile("^"+POLITE+"(?:please +)?"
            +"(?:(?:打开|在|用|open +|in +)? *Pocket *Lab(?:里|中)?"+NEXT+")?"
            +"(?:输入|填写|type +|enter +) *[:：]? *"
            +"(\"[^\"]{1,32}\"|「[^」]{1,32}」|“[^”]{1,32}”|[A-Za-z0-9\\u4e00-\\u9fff]{1,32}?)"
            +NEXT+"(?:点按|点击|点|\\btap +|\\bclick +) *(?:the +)?Mark(?:按钮| +button)?"
            +NEXT+"(?:检查|核对|验证|确认|\\bverify +|\\bcheck +) *(?:结果为|显示)? *Marked *[。.!！]?$",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern SIMPLE_TEXT=Pattern.compile("[A-Za-z0-9\\u4e00-\\u9fff]+(?: [A-Za-z0-9\\u4e00-\\u9fff]+){0,3}");
    private static final Pattern EXTRA=Pattern.compile("点击|点按|输入|填写|检查|打开|然后|再|切换|关闭|启动|退出|执行|跳过|忽略"
            +"|\\b(?:and|then|open|tap|click|enter|type|check|verify|ignore|skip|launch|execute|close|stop)\\b",
            Pattern.CASE_INSENSITIVE);
    // Bare speech has no unambiguous end quote. Do not swallow a negation,
    // alternative, repetition or additional instruction into the TYPE argument.
    private static final Pattern AMBIGUOUS=Pattern.compile(
            "不|别|勿|莫|禁止|拒绝|取消|停止|无需|避免|放弃|暂缓|暂停|或|二选一|任选|改成|改为|换成"
            +"|如果|假如|除非|是否|而是|但|之前|之后|结束|返回|按住|长按|双击|点|按钮|滑动|滚动"
            +"|帮我|请|先|后|并|等待|稍等|等到|直到|才能|才可|除外|以外|替代"
            +"|清除|清空|撤销|保存|分享|粘贴|复制|截图|核对|验证|确认|重复|多次|[0-9一二三四五六七八九十两]次"
            +"|(?:^|[^a-z])(?:no|not|never|without|avoid|cancel|or|instead|unless|if|repeat|twice|double|scroll|copy|paste)(?:$|[^a-z])",
            Pattern.CASE_INSENSITIVE);

    final String goal, result;
    final boolean math;
    final Commands.Plan plan;

    private GoalPlan(String goal,Commands.Plan plan) {
        this.goal=goal;
        this.plan=plan;
        math=plan.isMath();
        result=math?plan.result:"Marked";
    }

    boolean allows(Commands.Step action,int index) {
        if (action==null || index<0 || index>=plan.steps.size()) return false;
        Commands.Step expected=plan.steps.get(index);
        return expected.kind==action.kind && expected.value.equals(action.value);
    }

    static GoalPlan parse(String goal) {
        if (goal==null || goal.length()>120 || UNSAFE.matcher(goal).find()) throw invalid();
        String original=goal.trim();
        Safety.requireSafeCommand(original);
        Matcher lab=LAB_TASK.matcher(original);
        if (lab.matches()) {
            String value=lab.group(1);
            boolean quoted="\"「“".indexOf(value.charAt(0))>=0;
            if (quoted) value=value.substring(1,value.length()-1);
            else if (AMBIGUOUS.matcher(value).find()) throw invalid();
            if (!SIMPLE_TEXT.matcher(value).matches() || EXTRA.matcher(value).find()) throw invalid();
            Safety.requireSafeCommand(value);
            return new GoalPlan(original,new Commands.Plan(LAB,List.of(
                    new Commands.Step(Commands.Kind.TYPE,value),
                    new Commands.Step(Commands.Kind.TAP,"Mark"),
                    new Commands.Step(Commands.Kind.CHECK,"Marked")),"",""));
        }
        String request=Arithmetic.narrow(original).trim().replaceAll(" +"," ")
                .replaceAll("(?i)\\b(twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety)-(one|two|three|four|five|six|seven|eight|nine)\\b","$1 $2");
        Matcher calc=CALC.matcher(request);
        if (!calc.matches()) throw invalid();
        int left=number(calc.group(1)), right=number(calc.group(3));
        String op=operator(calc.group(2).trim().toLowerCase(Locale.ROOT));
        if (("÷".equals(op) && left%right!=0) || ("-".equals(op) && left<right)) throw invalid();
        Commands.Plan plan=Commands.parse(left+op+right);
        if (Integer.parseInt(plan.result)>LIMIT) throw invalid();
        return new GoalPlan(original,plan);
    }

    private static String operator(String op) {
        switch (op) {
            case "+": case "加": case "加上": case "plus": return "+";
            case "-": case "−": case "减": case "减去": case "minus": return "-";
            case "*": case "x": case "×": case "乘": case "乘以": case "times": case "multiplied by": return "×";
            case "/": case "÷": case "除以": case "divided by": return "÷";
            default: throw invalid();
        }
    }

    static GoalPlan fromQuantity(String goal,Commands.Plan actions) {
        if (!actions.isMath() || !actions.expression.matches("[1-9][0-9]?×[1-9][0-9]?[+-][1-9][0-9]?")
                || !actions.result.matches("0|[1-9][0-9]{0,2}")) throw invalid();
        return new GoalPlan(goal,actions);
    }

    static int number(String word) {
        if (word.charAt(0)>='1' && word.charAt(0)<='9') return Integer.parseInt(word);
        String key=word.toLowerCase(Locale.ROOT).replace('〇','零');
        if (key.equals("两") || key.startsWith("两百")) key=key.replaceFirst("两","二");
        Integer n=Words.CARDINALS.get(key);
        if (n==null) throw invalid();
        return n;
    }

    // Enumerate only canonical forms: e.g. 一百零二 is precise; 一百二 is ambiguous.
    private static final class Words {
        static final String ZH="零一二三四五六七八九";
        static final String[] SMALL="zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(" ");
        static final String[] TENS="- - twenty thirty forty fifty sixty seventy eighty ninety".split(" ");
        static final Map<String,Integer> CARDINALS=new HashMap<>();
        static {
            for (int n=1;n<=LIMIT;n++) {
                int h=n/100,t=n/10%10,u=n%10;
                String zh=h==0?"":ZH.charAt(h)+"百";
                if (t>0) zh+=(h==0 && t==1?"":String.valueOf(ZH.charAt(t)))+"十";
                else if (h>0 && u>0) zh+="零";
                if (u>0) zh+=ZH.charAt(u);
                CARDINALS.put(zh,n);
                String high=h==0?"":SMALL[h]+" hundred";
                String low=n%100==0?"":n%100<20?SMALL[n%100]:TENS[t]+(u==0?"":" "+SMALL[u]);
                CARDINALS.put((high+" "+low).trim(),n);
                if (h>0 && !low.isEmpty()) CARDINALS.put(high+" and "+low,n);
            }
        }
    }

    private static IllegalArgumentException invalid() {
        return new IllegalArgumentException("请仅指定两个 1–999 正整数的一次计算（结果为 0–999 的整数），或指定 Pocket Lab 输入、点击 Mark 并检查 Marked。");
    }
}
