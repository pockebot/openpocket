package ai.openpocket.standalone;

import ai.openpocket.standalone.TaskService.Session;
import ai.openpocket.standalone.TaskService.Source;

/** Synthetic post-action reads only. No target app or Android framework calls. */
public final class AutoReceiptTest {
    private static final String CALC="com.google.android.calculator";
    private static final String EDIT=":android.widget.EditText:[1,2][3,4]";
    private static final String LABEL=":android.widget.TextView:[2,3][4,5]";
    private static int checks;

    private static void check(boolean ok) {
        if (!ok) throw new AssertionError("receipt case "+(checks+1));
        checks++;
    }

    private static Session start(GoalPlan task,Source source) {
        return new Session(task.plan,null,task.math?CALC:task.plan.open,"Synthetic target",task,source,500);
    }

    private static Screen calculator(String id,String text) {
        Screen screen=new Screen(5);
        String identity=CALC+":id/"+id+(id.equals("formula")?EDIT:LABEL);
        screen.items.add(new Screen.Item("e1",text,"",identity,false,false,false,false));
        return screen;
    }

    private static void calculator(Source source,String label) {
        GoalPlan task=GoalPlan.parse("请计算 36+28");
        Session s=start(task,source);
        String tail="  ·  来源："+label;
        check(!s.verifyReadback(calculator("formula","")));
        check(s.status("手动停止").equals("手动停止  ·  已执行 0 步  ·  已验证 0 步"+tail));
        for (int i=1;i<=5;i++) {
            s.index=i;
            String prefix="手动停止  ·  已执行 "+i+" 步  ·  已验证 ";
            check(s.status("手动停止").equals(prefix+(i-1)+" 步"+tail));
            check(!s.verifyReadback(calculator("formula","9")));
            check(s.status("手动停止").equals(prefix+(i-1)+" 步"+tail));
            Screen observed=calculator("formula",task.plan.expression.substring(0,i));
            check(s.verifyReadback(observed));
            check(s.verifyReadback(observed));
            check(s.status("手动停止").equals(prefix+i+" 步"+tail));
        }
        s.index=6;
        check(!s.verifyReadback(calculator("result_preview","64")));
        check(!s.verifyReadback(calculator("result_final","65")));
        check(s.status("已停止").equals("已停止  ·  已执行 6 步  ·  已验证 5 步"+tail));
        check(s.verifyReadback(calculator("result_final","64")));
        check(s.status("自动执行完成 · 结果已核对："+task.result)
                .equals("自动执行完成 · 结果已核对：64  ·  已执行 6 步  ·  已验证 6 步"+tail));

        Session skipped=start(task,source);
        skipped.index=6;
        check(!skipped.verifyReadback(calculator("result_final","64")));
        check(skipped.status("已停止").equals("已停止  ·  已执行 6 步  ·  已验证 0 步"+tail));
    }

    public static void main(String[] args) {
        calculator(Source.LOCAL,"本机规则");
        calculator(Source.CHATGPT,"ChatGPT 套餐");
        calculator(Source.API,"兼容 API");

        GoalPlan grouped=QuantityGoal.parse("每盒 12 支笔，有 3 盒，另外还有 4 支，一共有多少支？")
                .accept("{\"app\":\"calculator\",\"expression\":\"3*12+4\"}");
        Session model=start(grouped,Source.CHATGPT);
        for (String read:new String[]{"3","3×","3×1","3×12","3×12+","3×12+4"}) {
            model.index++;
            check(model.verifyReadback(calculator("formula",read)));
        }
        model.index++;
        check(model.verifyReadback(calculator("result_final","40")));
        check(model.status("自动执行完成 · 结果已核对："+grouped.result)
                .equals("自动执行完成 · 结果已核对：40  ·  已执行 7 步  ·  已验证 7 步  ·  来源：ChatGPT 套餐"));

        GoalPlan lab=GoalPlan.parse("输入 DemoText；点击 Mark；检查 Marked");
        Session s=start(lab,Source.LOCAL);
        Screen screen=new Screen(7);
        screen.items.add(new Screen.Item("e1","DemoText","",EDIT,true,false,false,false));
        s.index=1;
        check(s.verifyReadback(screen));
        s.index=2;
        check(!s.verifyReadback(screen));
        check(s.status("手动停止").equals("手动停止  ·  已执行 2 步  ·  已验证 1 步  ·  来源：本机规则"));
        screen.items.add(new Screen.Item("e2","Marked","",LABEL,false,false,false,false));
        check(s.verifyReadback(screen));
        s.index=3;
        check(s.verifyReadback(screen));
        check(s.status("自动执行完成 · 结果已核对："+lab.result)
                .equals("自动执行完成 · 结果已核对：Marked  ·  已执行 3 步  ·  已验证 3 步  ·  来源：本机规则"));

        Session manual=new Session(lab.plan,null,lab.plan.open,"Synthetic target",null,null,500);
        manual.index=3;
        check(!manual.verifyReadback(screen));
        check(manual.status("步骤已执行，请核对实际效果").equals("步骤已执行，请核对实际效果  ·  已执行 3 步"));
        try {
            start(lab,null);
            throw new AssertionError("automatic task without source");
        } catch (IllegalArgumentException expected) { checks++; }
        System.out.println("AutoReceipt: "+checks+" checks passed");
    }
}
