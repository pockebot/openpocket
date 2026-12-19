package ai.openpocket.standalone;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Offline workspace actions are parsed as a complete plan before any storage mutation. */
final class WorkspacePlan {
    static final String EXAMPLE="记笔记 周五开会；添加待办 准备演示；计算 (12+3)*4；搜索 开会";
    static final int MAX_STEPS=8;
    static final int CAPACITY=100;
    private static final Pattern NOTE=Pattern.compile("(?i)^(记个笔记|添加笔记|新建笔记|记笔记|笔记|记下|note\\b)(.*)$");
    private static final Pattern TODO=Pattern.compile("(?i)^(新建待办|添加待办|新增待办|待办|todo\\b|task\\b)(.*)$");
    private static final Pattern SEARCH=Pattern.compile("(?i)^(搜索笔记|查找笔记|搜索|查找|search\\b)(.*)$");
    private static final Pattern UNSAFE=Pattern.compile("[\\p{Cc}\\p{Cf}\\p{Cs}\\p{Zl}\\p{Zp}]");

    enum Kind { NOTE, TODO, SEARCH, CALCULATE }
    static final class Step {
        final Kind kind;
        final String value;
        Step(Kind kind,String value) {
            if (value.isEmpty() || value.length()>200 || UNSAFE.matcher(value).find()) {
                throw new IllegalArgumentException("每步请使用 1–200 字可见文本。");
            }
            this.kind=kind;
            this.value=value;
        }
        String title() {
            switch (kind) {
                case NOTE: return "记笔记";
                case TODO: return "添加待办";
                case SEARCH: return "搜索本地笔记和待办";
                case CALCULATE: return "计算";
                default: throw new AssertionError(kind);
            }
        }
        boolean stores() { return kind==Kind.NOTE || kind==Kind.TODO; }
    }

    final List<Step> steps;
    private WorkspacePlan(List<Step> steps) { this.steps=Collections.unmodifiableList(steps); }

    static WorkspacePlan parse(String task) {
        List<String> parts=new ArrayList<>();
        boolean local=false;
        for (String item:task.split("[;；\\n]")) {
            String text=item.trim();
            if (text.isEmpty()) continue;
            parts.add(text);
            if (NOTE.matcher(text).matches() || TODO.matcher(text).matches() || SEARCH.matcher(text).matches()) local=true;
        }
        if (!local) {
            if (parts.size()<2) return null; // one calculation uses the visual calculator
            for (String text:parts) if (!Arithmetic.accepts(expression(text))) return null;
        }
        if (parts.size()>MAX_STEPS || task.length()>240) {
            throw new IllegalArgumentException("本地计划最多 8 步、共 240 字。");
        }
        List<Step> steps=new ArrayList<>();
        for (String text:parts) {
            Matcher m;
            if ((m=NOTE.matcher(text)).matches()) steps.add(new Step(Kind.NOTE,argument(m)));
            else if ((m=TODO.matcher(text)).matches()) steps.add(new Step(Kind.TODO,argument(m)));
            else if ((m=SEARCH.matcher(text)).matches()) steps.add(new Step(Kind.SEARCH,argument(m)));
            else {
                String arithmetic=expression(text);
                if (!Arithmetic.accepts(arithmetic)) {
                    throw new IllegalArgumentException("请将本地笔记、待办、计算、搜索和跨应用任务分开执行。");
                }
                Arithmetic.evaluate(arithmetic);
                steps.add(new Step(Kind.CALCULATE,arithmetic));
            }
        }
        return new WorkspacePlan(steps);
    }

    private static String argument(Matcher m) {
        return m.group(2).trim().replaceFirst("^[：:，,]\\s*","").trim();
    }
    private static String expression(String text) {
        return Arithmetic.normalize(text.replaceFirst("^(请)?帮我","").replaceFirst("(?i)^calc\\s+",""));
    }
    String preview() {
        List<String> lines=new ArrayList<>();
        for (Step step:steps) lines.add((lines.size()+1) + "   " + step.title() + "  ·  " + step.value);
        return String.join("\n",lines);
    }
    int writes() {
        int count=0;
        for (Step step:steps) if (step.stores()) count++;
        return count;
    }
}
