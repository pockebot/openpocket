package ai.openpocket.standalone;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Explicit, user-reviewed one-shot handoffs; these never run inside the observation loop. */
final class Handoff {
    private static final Pattern MAP = Pattern.compile("(?i)^(?:在?地图搜(?:索)?|地图查找|map\\s+)(.*)$");
    private static final Pattern CALENDAR = Pattern.compile("(?i)^(?:日历草稿|新建日程|calendar\\s+)(.+)$");
    final boolean map;
    final String value;
    private Handoff(boolean map,String value) {
        Safety.requireSafeCommand(value);
        this.map = map;
        this.value = value;
    }
    static Handoff parse(String task) {
        Matcher map = MAP.matcher(task);
        Matcher calendar = CALENDAR.matcher(task);
        if (map.matches()) return new Handoff(true,argument(map));
        if (calendar.matches()) return new Handoff(false,argument(calendar));
        return null;
    }
    String preview() {
        return (map ? "地图搜索" : "日历草稿标题") + "：「" + value + "」\n\n"
                + (map ? "搜索词会交给你选择的地图应用，它可能使用联网搜索。"
                       : "请在你选择的日历中设置日期和时间，检查后自行保存。")
                + "这里只发起交接，不读取对方屏幕或确认结果。";
    }
    private static String argument(Matcher matcher) {
        String value=matcher.group(1).trim().replaceFirst("^[：:]\\s*","");
        if (value.matches(".*[；;，].*|.*然后.*")) throw new IllegalArgumentException("交接指令不支持组合步骤。");
        return value;
    }
}
