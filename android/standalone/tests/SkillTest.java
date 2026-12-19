package ai.openpocket.standalone;

import java.util.Collections;
import java.util.List;

public final class SkillTest {
    private static void rejected(Runnable f) {
        try { f.run(); throw new AssertionError("Accepted invalid input"); }
        catch (IllegalArgumentException expected) { /* rejected */ }
    }

    public static void main(String[] args) {
        SkillBook item = new SkillBook(" Weekend ", " 计算 (12+3)*4 ");
        assert "Weekend".equals(item.name) && "计算 (12+3)*4".equals(item.instruction);
        item.validateNew(List.of("another"));
        new SkillBook("🧭".repeat(20), "x".repeat(240));
        rejected(() -> item.validateNew(List.of("weekend")));
        rejected(() -> item.validateNew(Collections.nCopies(30,"x")));
        for (String invalid : List.of("", " ", "x\ny", "x\u202ey", "a\u0000b", "a\u200bb", "a\u2028b", "🧭".repeat(121))) {
            rejected(() -> new SkillBook("name", invalid));
            rejected(() -> new SkillBook(invalid, "test"));
        }
        System.out.println("PASS: mobile skill validation, limits, duplicate names and invisible controls");
    }
}
