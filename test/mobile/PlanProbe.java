package ai.openpocket.standalone;

// Host-only adapter. Android's org.json layer is not part of the host JVM;
// the caller supplies the exact string fields decoded from the CLI output.
public final class PlanProbe {
    public static void main(String[] fields) {
        if (!SkillBook.SCHEMA.equals(fields[0])) throw new AssertionError("Schema changed");
        SkillBook skill = new SkillBook(fields[1], fields[2]);
        System.out.println(SkillBook.SCHEMA);
        System.out.println(skill.name);
        System.out.println(skill.instruction);
        try {
            WorkspacePlan plan = WorkspacePlan.parse(skill.instruction);
            if (plan == null) throw new AssertionError("Expected a workspace plan");
            for (WorkspacePlan.Step step : plan.steps) {
                String value = step.kind == WorkspacePlan.Kind.CALCULATE
                        ? Arithmetic.evaluate(step.value) : step.value;
                System.out.println(step.kind + " " + value);
            }
        } catch (IllegalArgumentException invalid) {
            System.out.println("REJECT");
        }
    }
}
