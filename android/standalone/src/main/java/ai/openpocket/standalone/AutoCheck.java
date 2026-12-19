package ai.openpocket.standalone;

import java.util.regex.Pattern;

/** Postconditions for a bounded goal. Caller has already checked the foreground package and window. */
final class AutoCheck {
    private static final String GOOGLE="com.google.android.calculator:id/";
    private static final Pattern FORMULA_TITLE=Pattern.compile(
            "^(?:(?:当前)?(?:公式|算式|表达式)(?:为|是)?|formula) *[:,]? *", Pattern.CASE_INSENSITIVE);
    private static final Pattern RESULT_TITLE=Pattern.compile(
            "^(?:(?:计算)?结果(?:为|是)?|result) *[:,]? *", Pattern.CASE_INSENSITIVE);
    private static final Pattern UNSAFE=Pattern.compile("[\\p{C}\\p{Zl}\\p{Zp}]");
    private static final Pattern DIGIT=Pattern.compile("\\p{N}");

    private AutoCheck() {}

    static boolean verifyPrefix(Screen screen,GoalPlan goal,int executed) {
        if (screen==null || goal==null || executed<1 || executed>goal.plan.steps.size()) return false;
        if (!goal.math) return lab(screen,goal.plan.steps.get(0).value,executed);
        boolean done=executed==goal.plan.steps.size();
        String resource=GOOGLE+(done?"result_final:":"formula:");
        String widget=done?"android.widget.TextView:":"android.widget.EditText:";
        String expected=done?goal.result:goal.plan.expression.substring(0,executed);
        Screen.Item display=null;
        for (Screen.Item item:screen.items) {
            if (!item.identity.startsWith(resource)) continue;
            if (display!=null || item.clickable || item.editable || item.scrollable
                    || !item.identity.startsWith(resource+widget)) return false;
            display=item;
        }
        if (display==null) return false;
        // Never infer any digit from keys or a preview. If both channels report
        // numbers, a stale or conflicting second value must not authorize a tap.
        if (display.text.isEmpty()) return matches(display.description,expected,done);
        return matches(display.text,expected,done)
                && (!DIGIT.matcher(display.description).find() || matches(display.description,expected,done));
    }

    private static boolean matches(String raw,String expected,boolean done) {
        if (raw.isEmpty() || raw.length()>240 || UNSAFE.matcher(raw).find()) return false;
        String s=Arithmetic.narrow(raw).replaceAll("\\p{Zs}+"," ").trim();
        s=(done?RESULT_TITLE:FORMULA_TITLE).matcher(s).replaceFirst("");
        if (done) return s.replaceFirst("^(?:=|等于) *","").equals(expected);

        // Only map complete operator labels; never concatenate separated digit runs.
        s=s.replaceAll("加上|加号|加|(?i:plus|add)","+")
                .replaceAll("减去|减号|减|−|(?i:minus|subtract)","-")
                .replaceAll("乘以|乘号|乘|\\*|(?i:times|multiply|x)","×")
                .replaceAll("除以|除号|除|/|(?i:divide)","÷")
                .replaceAll(" *([-+×÷]) *","$1");
        return s.equals(expected);
    }

    private static boolean lab(Screen screen,String value,int executed) {
        boolean entered=false, marked=false;
        for (Screen.Item item:screen.items) {
            if (item.editable) {
                if (entered || item.clickable || item.scrollable || !item.text.equals(value)
                        || !item.identity.startsWith(":android.widget.EditText:")) return false;
                entered=true;
            } else if (!item.clickable && !item.scrollable && item.identity.startsWith(":android.widget.TextView:")) {
                if ("Ready".equals(item.text) && executed>=2) return false;
                if ("Marked".equals(item.text)) {
                    if (marked || executed==1) return false;
                    marked=true;
                }
            }
        }
        return entered && (executed==1 || marked);
    }
}
