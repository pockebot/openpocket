package ai.openpocket.standalone;

import java.util.Arrays;

public final class AutoCheckTest {
    private static final String GOOGLE="com.google.android.calculator:id/";
    private static final String EDIT=":android.widget.EditText:[1,2][3,4]";
    private static final String LABEL=":android.widget.TextView:[2,3][4,5]";
    private static final String BUTTON=":android.widget.Button:[3,4][5,6]";
    private static final String FORMULA=GOOGLE+"formula"+EDIT;
    private static final String RESULT=GOOGLE+"result_final"+LABEL;
    private static final String PREVIEW=GOOGLE+"result_preview"+LABEL;
    private static int count;

    private static Screen.Item item(String identity,String text,String desc,boolean edit,boolean click) {
        return new Screen.Item("e1",text,desc,identity,edit,false,click,false);
    }
    private static Screen.Item display(String identity,String text,String desc) {
        return item(identity,text,desc,false,false);
    }
    private static void verify(boolean ok,GoalPlan plan,int executed,Screen.Item... items) {
        Screen screen=new Screen(21);
        screen.items.addAll(Arrays.asList(items));
        count++;
        if (AutoCheck.verifyPrefix(screen,plan,executed)!=ok) {
            throw new AssertionError("case "+count+" at step "+executed+" expected "+ok);
        }
    }

    public static void main(String[] args) {
        for (String task:new String[]{"35+12","302-87","23×16","120÷12","1-1","八加九"}) {
            GoalPlan plan=GoalPlan.parse(task);
            String expr=plan.plan.expression;
            for (int at=1;at<=expr.length();at++) {
                String expected=expr.substring(0,at);
                verify(true,plan,at,display(FORMULA,expected,""));
                verify(true,plan,at,display(FORMULA,"","公式："+expected));
                verify(false,plan,at,display(FORMULA,expected+"0",""));
                verify(false,plan,at,display(FORMULA,"","无任何公式"),display(PREVIEW,expected,""));
                verify(false,plan,at,display(FORMULA,expected,""),display(FORMULA,expected,""));
            }
            int done=expr.length()+1;
            verify(true,plan,done,display(RESULT,plan.result,""));
            verify(true,plan,done,display(RESULT,"","结果为 "+plan.result));
            verify(false,plan,done,display(PREVIEW,plan.result,""));
            verify(false,plan,done,display(FORMULA,plan.result,""));
            verify(false,plan,done,display(RESULT,plan.result,""),display(RESULT,plan.result,""));
        }
        GoalPlan add=GoalPlan.parse("23+14");
        verify(false,null,1);
        verify(false,add,-1);
        verify(false,add,0);
        verify(false,add,7);
        verify(false,add,1);
        verify(true,add,3,display(FORMULA,"","当前算式：２３ 加号"));
        verify(true,add,5,display(FORMULA,"23　+ 14","公式，23 加 14"));
        verify(true,add,4,display(FORMULA,"","23 plus 1"));
        verify(true,add,5,display(FORMULA,"23 + 14","公式"));
        verify(true,add,6,display(RESULT,"= 37","结果：37"));
        verify(true,add,6,display(RESULT,"","等于 ３７"),display(PREVIEW,"1",""));
        verify(true,GoalPlan.parse("23-14"),3,display(FORMULA,"23 −",""));
        verify(true,GoalPlan.parse("23×14"),5,display(FORMULA,"","表达式为 23 乘以 14"));
        verify(true,GoalPlan.parse("24÷12"),5,display(FORMULA,"","24 除以 12"));
        verify(false,add,5,display(FORMULA,"23+14","公式：23+15"));
        verify(false,add,5,display(FORMULA,"3+14","23+14"));
        for (String raw:new String[]{"23+","23+13","23+140","2 3 + 14","23+1 4","²3+14","23+14=",
                "23+14\n","23+\u200b14","23+14。","23+14 等于 37","二十三加十四","23+14+0"}) {
            verify(false,add,5,display(FORMULA,raw,""));
        }
        for (String id:new String[]{"other:id/formula"+EDIT,GOOGLE+"history_formula"+EDIT,
                GOOGLE+"formula_old"+EDIT,GOOGLE+"formula"+LABEL,GOOGLE+"formula"+BUTTON}) {
            verify(false,add,5,display(id,"23+14",""));
        }
        verify(false,add,5,item(FORMULA,"23+14","",true,false));
        verify(false,add,5,item(FORMULA,"23+14","",false,true));
        for (String raw:new String[]{"3 7","3,7","37.0","037","37+0","37=","37\n","= =37"}) {
            verify(false,add,6,display(RESULT,raw,""));
        }
        for (String id:new String[]{GOOGLE+"result"+LABEL,GOOGLE+"history_result_final"+LABEL,
                GOOGLE+"result_final"+BUTTON,"other:id/result_final"+LABEL}) {
            verify(false,add,6,display(id,"37",""));
        }
        verify(false,add,6,item(RESULT,"37","",false,true));
        verify(false,add,6,display(RESULT,"37","38"));
        verify(false,add,6,display(PREVIEW,"37",""),display(RESULT,"38",""));

        GoalPlan lab=GoalPlan.parse("输入 Hello；点击 Mark；检查 Marked");
        Screen.Item editor=item(EDIT,"Hello","Sample",true,false);
        Screen.Item marked=display(LABEL,"Marked","");
        Screen.Item ready=display(LABEL,"Ready","");
        Screen.Item button=item(BUTTON,"Marked","",false,true);
        verify(true,lab,1,editor,ready);
        verify(false,lab,1,editor,marked);
        verify(false,lab,1,item(EDIT,"","Hello",true,false));
        verify(false,lab,1,display(EDIT,"Hello",""));
        verify(false,lab,1,display(LABEL,"Hello",""));
        verify(false,lab,1,item(BUTTON,"Hello","",true,false));
        verify(false,lab,1,item(EDIT,"hello","Sample",true,false));
        for (int i=2;i<=3;i++) {
            verify(true,lab,i,editor,marked);
            verify(false,lab,i,editor,button);
            verify(false,lab,i,editor,display(BUTTON,"Marked",""));
            verify(false,lab,i,editor,display(LABEL,"","Marked"));
            verify(false,lab,i,editor,marked,marked);
            verify(false,lab,i,editor,ready,marked);
            verify(false,lab,i,editor,editor,marked);
            verify(false,lab,i,marked);
            verify(false,lab,i,item(EDIT,"Hello ","",true,false),marked);
        }
        verify(false,lab,4,editor,marked);
        System.out.println("AutoCheck: "+count+" checks passed");
    }
}
