package ai.openpocket.standalone;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * A one-goal cloud request, not a precomputed sequence of buttons. The phone
 * validates quantities, units and the result independently of the model's
 * proposed expression. Only a single ordered product with an adjustment
 * can reach Google Calculator; other apps and arbitrary text are excluded.
 */
final class QuantityGoal {
    private static final String NUM="([1-9][0-9]?|[一二三四五六七八九十两]{1,3})";
    private static final String START="^(?:请)?(?:帮我)?(?:(?:用|在)(?:系统|手机)?计算器(?:里|中)?)?(?:算一下|算算|计算一下|计算)?[:,]?";
    private static final String ITEM="(支笔|本书|个苹果|个球|块糖|瓶水|张卡片|个零件|支铅笔)";
    private static final String ADJUST="(另外还有|另外有|另有|又有|再加上|再加|加上|再减去|减去|拿走了|拿走|用掉了|用掉)";
    private static final String UNIT="(支笔|本书|个苹果|个球|块糖|瓶水|张卡片|个零件|支铅笔|支|本|个|块|瓶|张)";
    private static final String SUFFIX=ADJUST+NUM+UNIT+",?(?:一共|总共|合计|最后)?(?:还剩下|剩下|还剩|剩|还有|有|是)?(?:多少|几)"
            +UNIT+"?[?.,]?(?:并(?:核对|验证)结果)?[。?!]?$";
    private static final Pattern EACH=Pattern.compile(START+"每(盒|箱|包|袋)(?:装有|装|有)?"+NUM+ITEM
            +",?(?:一共|总共)?(?:有|共)?"+NUM+"\\1,?"+SUFFIX);
    private static final Pattern COUNT=Pattern.compile(START+"(?:一共|总共)?(?:有)?"+NUM+"(盒|箱|包|袋),?每\\2(?:装有|装|有)?"+NUM
            +ITEM+",?"+SUFFIX);
    private static final Pattern PLAN=Pattern.compile(
            "\\{\"app\":\"calculator\",\"expression\":\"([1-9][0-9]?)\\*([1-9][0-9]?)([+-])([1-9][0-9]?)\"\\}");
    private final int count, each, adjustment, total;
    private final String instruction;
    private final boolean subtract;

    private QuantityGoal(String text, int count, int each, String adjustmentWord, int amount) {
        this.instruction=text;
        this.count=count;
        this.each=each;
        this.adjustment=amount;
        this.subtract=adjustmentWord.contains("减") || adjustmentWord.contains("拿走") || adjustmentWord.contains("用掉");
        total=count*each+(subtract?-adjustment:adjustment);
        if (count*each>999 || total<0 || total>999) throw invalid();
    }

    static QuantityGoal parse(String text) {
        if (text==null || text.length()>120 || text.matches("(?s).*[\\p{C}\\p{Zl}\\p{Zp}].*")) throw invalid();
        Safety.requireSafeCommand(text);
        String clean=Arithmetic.narrow(text).trim();
        if (clean.matches(".*[0-9一二三四五六七八九十两] +[0-9一二三四五六七八九十两].*")) throw invalid();
        clean=clean.replace(" ","");
        Matcher m=EACH.matcher(clean);
        boolean eachFirst=m.matches();
        if (!eachFirst) {
            m=COUNT.matcher(clean);
            if (!m.matches()) throw invalid();
        }
        String item=m.group(eachFirst?3:4);
        for (int i=7;i<=8;i++) {
            String unit=m.group(i);
            if (unit!=null && !unit.equals(item) && !unit.equals(item.substring(0,1))) throw invalid();
        }
        return new QuantityGoal(text,number(m.group(eachFirst?4:1)),number(m.group(eachFirst?2:3)),m.group(5),number(m.group(6)));
    }

    private static int number(String text) {
        int n=GoalPlan.number(text);
        if (n<1 || n>99) throw invalid();
        return n;
    }

    GoalPlan accept(String response) {
        Matcher plan=PLAN.matcher(response==null?"":response);
        if (!plan.matches()) throw invalid();
        int first=Integer.parseInt(plan.group(1)), second=Integer.parseInt(plan.group(2));
        if (!((first==count && second==each) || (first==each && second==count))
                || subtract!=plan.group(3).equals("-") || Integer.parseInt(plan.group(4))!=adjustment) throw invalid();
        String expression=plan.group(1)+"×"+plan.group(2)+plan.group(3)+plan.group(4);
        Commands.Plan actions=Commands.parse(expression);
        if (!actions.result.equals(Integer.toString(total))) throw invalid();
        return GoalPlan.fromQuantity(instruction,actions);
    }

    private static IllegalArgumentException invalid() {
        return new IllegalArgumentException("请明确每份数量、份数和同一物品的增减量；不支持其他操作。");
    }
}
