package ai.openpocket.standalone;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** An intentionally small, offline subset of the OpenPocket phone action vocabulary. */
final class Commands {
    static final int MAX_STEPS = 16;
    private static final Pattern TAP = Pattern.compile("(?i)^(?>点击|点按|点|按下|轻点|tap\\s+)(.+)$");
    private static final Pattern TYPE = Pattern.compile("(?i)^(?:输入|填写|type\\s+)(.+)$");
    private static final Pattern EXPECT = Pattern.compile("(?i)^(?:检查|验证|查找|check\\s+)(.+)$");
    private static final Pattern OPEN = Pattern.compile("(?i)^(?:打开|启动|open\\s+)(.+)$");

    enum Kind { TAP, TYPE, SCROLL_DOWN, SCROLL_UP, CHECK }
    static final class Step {
        final Kind kind;
        final String value;
        Step(Kind kind, String value) {
            this.kind = kind;
            this.value = value;
        }
        String title() {
            switch (kind) {
                case TAP: return "点击「" + value + "」";
                case TYPE: return "输入 " + value.length() + " 个字符";
                case SCROLL_DOWN: return "向下浏览";
                case SCROLL_UP: return "向上浏览";
                case CHECK: return "检查「" + value + "」";
                default: throw new AssertionError(kind);
            }
        }
    }
    static final class Plan {
        final String open;
        final List<Step> steps;
        final String expression;
        final String result;
        Plan(String open, List<Step> steps, String expression, String result) {
            this.open = open;
            this.steps = Collections.unmodifiableList(new ArrayList<>(steps));
            this.expression = expression;
            this.result = result;
        }
        boolean isMath() { return !expression.isEmpty(); }
        String preview() {
            if (isMath()) return "依次按下 " + expression + " = ，再核对结果";
            if (steps.isEmpty()) return "仅启动应用，不读取界面";
            List<String> titles = new ArrayList<>();
            for (Step step : steps) titles.add(step.title());
            return String.join("  →  ", titles);
        }
    }

    static Plan parse(String task) {
        String clean = task.trim();
        if (clean.isEmpty() || clean.length() > 240) {
            throw new IllegalArgumentException("请输入 1 至 240 个字符。");
        }
        String[] parts = clean.split("(?:[;；，\\n]|,\\s+|然后|再(?=点击|输入|向|检查)|(?i:\\s+then\\s+))", -1);
        List<Step> steps = new ArrayList<>();
        String open = "";
        for (int i = 0; i < parts.length; i++) {
            String part = parts[i].trim().replaceFirst("^(?:帮我|请帮我|请|再)", "");
            if (part.isEmpty()) continue;
            Matcher m;
            if (i == 0 && (m = OPEN.matcher(part)).matches()) {
                open = argument(m.group(1));
                continue;
            }
            String expression = Arithmetic.normalize(part);
            if (steps.isEmpty() && i == parts.length - 1 && Arithmetic.accepts(expression)) {
                String result = Arithmetic.evaluate(expression);
                for (char ch : (expression + "=").toCharArray()) {
                    steps.add(new Step(Kind.TAP, String.valueOf(ch)));
                }
                return new Plan(open, steps, expression, result);
            }
            if ((m = TAP.matcher(part)).matches()) {
                steps.add(new Step(Kind.TAP, argument(m.group(1))));
            } else if ((m = TYPE.matcher(part)).matches()) {
                steps.add(new Step(Kind.TYPE, argument(m.group(1))));
            } else if ((m = EXPECT.matcher(part)).matches()) {
                steps.add(new Step(Kind.CHECK, argument(m.group(1))));
            } else if (part.matches("(?i)向?下(?:翻|滑动?|浏览)|向上滑动屏幕|scroll down")) {
                steps.add(new Step(Kind.SCROLL_DOWN, ""));
            } else if (part.matches("(?i)向?上(?:翻|滑动?|浏览)|向下滑动屏幕|scroll up")) {
                steps.add(new Step(Kind.SCROLL_UP, ""));
            } else {
                throw new IllegalArgumentException("本地支持：计算 12+30、打开应用、点击名称、输入内容、向下浏览或检查文字。用分号分隔步骤。");
            }
            if (steps.size() > MAX_STEPS) throw new IllegalArgumentException("请将任务拆为 16 步以内。");
        }
        if (open.isEmpty() && steps.isEmpty()) throw new IllegalArgumentException("没有可执行的步骤。");
        return new Plan(open, steps, "", "");
    }

    private static String argument(String text) {
        String result = text.trim().replaceFirst("^[：:]\\s*", "")
                .replaceFirst("^[「“\"]", "").replaceFirst("[」”\"]$", "").trim();
        Safety.requireSafeCommand(result);
        return result;
    }

}
