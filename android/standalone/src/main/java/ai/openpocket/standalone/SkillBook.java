package ai.openpocket.standalone;

import java.util.Collection;
import java.util.Locale;
import java.util.regex.Pattern;

/** A mobile skill is inert, reviewable text. No embedded target, key, or approval. */
final class SkillBook {
    static final String SCHEMA = "openpocket.mobile/v1";
    static final int LIMIT = 30;
    private static final Pattern INVISIBLE = Pattern.compile(
            "[\\p{Cc}\\p{Cf}\\p{Cs}\\p{Zl}\\p{Zp}]");
    final String name;
    final String instruction;

    SkillBook(String name, String instruction) {
        this.name = value(name, 40);
        this.instruction = value(instruction, 240);
    }

    private static String value(String raw, int max) {
        String s = raw == null ? "" : raw.trim();
        if (s.isEmpty() || s.length() > max || INVISIBLE.matcher(s).find()) {
            throw new IllegalArgumentException("请输入 1–40 字的名称和 1–240 字的单行指令，不能包含隐藏字符。");
        }
        return s;
    }

    void validateNew(Collection<String> names) {
        if (names.size() >= LIMIT) throw new IllegalArgumentException("已保存 30 个技能，请先移除不需要的。");
        for (String existing : names) {
            if (existing.toLowerCase(Locale.ROOT).equals(name.toLowerCase(Locale.ROOT))) {
                throw new IllegalArgumentException("同名技能已存在，请换一个名称。");
            }
        }
    }
}
