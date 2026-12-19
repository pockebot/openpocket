package ai.openpocket.standalone;

import java.util.regex.Pattern;

/** Bind CloudPlanner's canonical output to an immutable, locally parsed user goal. */
final class GoalModelBinding {
    private static final Pattern EXPRESSION=Pattern.compile("[1-9][0-9]{0,2}[-+*/][1-9][0-9]{0,2}");
    private static final Pattern WORD=Pattern.compile("[A-Za-z0-9\\u4e00-\\u9fff]{1,24}");

    private GoalModelBinding() {}

    /** Run before requesting a model. Local-only phrases are not an invitation to send or fall back. */
    static void requireSupported(GoalPlan expected) {
        canonical(expected);
    }

    /** Only accepts output already normalized by CloudPlanner.request, never raw assistant text.
     * Exact identity prevents a different expression with the same answer, a changed word, or
     * a different target from replacing what the person requested. Authority stays local. */
    static GoalPlan bind(GoalPlan expected,String canonicalResponse) {
        if (!canonical(expected).equals(canonicalResponse)) {
            throw new IllegalArgumentException("模型计划与本次目标不一致，未执行。");
        }
        return expected;
    }

    private static String canonical(GoalPlan expected) {
        if (expected==null) throw new IllegalArgumentException("缺少本次目标。");
        Safety.requireSafeCommand(expected.goal);
        // The two restricted alphabets below contain no JSON escapes.
        if (expected.math) {
            String expr=expected.plan.expression.replace('×','*').replace('÷','/');
            if (!EXPRESSION.matcher(expr).matches()) {
                throw new IllegalArgumentException("模型规划只支持两个正整数的单次计算。");
            }
            // Preserve the same private-data check as parsing a model's ASCII expression.
            Safety.requireSafeCommand(expr);
            return "{\"app\":\"calculator\",\"expression\":\""+expr+"\"}";
        }
        String value=expected.plan.steps.get(0).value;
        if (!WORD.matcher(value).matches()) {
            throw new IllegalArgumentException("模型规划只支持 1–24 个连续汉字、英文字母或数字，未执行。");
        }
        Safety.requireSafeCommand(value);
        return "{\"app\":\"lab\",\"text\":\""+value+"\"}";
    }
}
