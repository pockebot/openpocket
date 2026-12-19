package ai.openpocket.standalone;

import static ai.openpocket.standalone.Ui.*;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.view.WindowManager;
import android.widget.CheckBox;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Toast;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.function.Consumer;

/** A small, app-private local workspace; it is deliberately not input to the external model. */
final class Workspace {
    private final Activity context;
    private final Ui ui;
    private final SharedPreferences prefs;
    private final List<Entry> entries=new ArrayList<>();
    private boolean valid=true;
    private AlertDialog activeReview;

    boolean reviewing() { return activeReview!=null && activeReview.isShowing(); }
    void dismissReview() {
        if (activeReview!=null) activeReview.dismiss();
        activeReview=null;
    }

    private static final class Entry {
        final String text;
        final boolean todo;
        boolean done;
        Entry(String text,boolean todo,boolean done) { this.text=text;this.todo=todo;this.done=done; }
        String label() { return (todo?(done?"已完成":"待办"):"笔记")+"  ·  "+text; }
    }

    Workspace(Activity context) {
        this.context=context;
        ui=new Ui(context);
        prefs=context.getSharedPreferences("workspace-v1",Activity.MODE_PRIVATE);
        try {
            JSONArray data=new JSONArray(prefs.getString("items","[]"));
            if (data.length()>WorkspacePlan.CAPACITY) throw new JSONException("capacity");
            for (int i=0;i<data.length();i++) {
                JSONObject item=data.getJSONObject(i);
                entries.add(new Entry(item.getString("text"),item.getBoolean("todo"),item.getBoolean("done")));
            }
        } catch (JSONException | ClassCastException unreadable) {
            valid=false;
            entries.clear();
        }
    }

    private void requireValid() {
        if (!valid) throw new IllegalArgumentException("本地工作区读取失败，未更改原始内容。");
    }

    private void save() {
        requireValid();
        JSONArray data=new JSONArray();
        try {
            for (Entry entry:entries) data.put(new JSONObject().put("text",entry.text)
                    .put("todo",entry.todo).put("done",entry.done));
        } catch (JSONException invalid) { throw new IllegalArgumentException("无法保存本地内容。"); }
        prefs.edit().putString("items",data.toString()).apply();
    }

    private String run(WorkspacePlan.Step step) {
        requireValid();
        switch (step.kind) {
            case CALCULATE: return step.value + " = " + Arithmetic.evaluate(step.value);
            case NOTE:
            case TODO:
                if (entries.size()>=WorkspacePlan.CAPACITY) throw new IllegalArgumentException("本地工作区已满。");
                entries.add(0,new Entry(step.value,step.kind==WorkspacePlan.Kind.TODO,false));
                save();
                return step.kind==WorkspacePlan.Kind.TODO?"已添加待办":"已保存笔记";
            case SEARCH:
                String q=Safety.normalized(step.value);
                List<String> matches=new ArrayList<>();
                for (Entry entry:entries) if (Safety.normalized(entry.text).contains(q)) matches.add(entry.label());
                String summary="搜索「"+step.value+"」："+matches.size()+" 条";
                if (matches.size()>5) summary+="（显示前 5 条）";
                for (String match:matches.subList(0,Math.min(matches.size(),5))) summary+="\n    "+match;
                return summary;
            default: throw new IllegalArgumentException("不支持该步骤。");
        }
    }

    void preview(WorkspacePlan plan,Consumer<String> onStatus) {
        requireValid();
        if (plan.writes()+entries.size()>WorkspacePlan.CAPACITY) {
            throw new IllegalArgumentException("空间不足，先在「手记」中整理笔记和待办。");
        }
        protect(new AlertDialog.Builder(context).setTitle("本机计划  ·  "+plan.steps.size()+" 步")
                .setMessage(plan.preview()+"\n\n每步需单独确认。停止后保留已完成的内容，可在「手记」管理。")
                .setNegativeButton("取消",null).setPositiveButton("逐步确认",(d,w) ->
                        review(plan,new ArrayList<>(),onStatus)).create());
    }

    private void review(WorkspacePlan plan,List<String> results,Consumer<String> onStatus) {
        if (context.isFinishing() || context.isDestroyed()) return;
        int at=results.size();
        if (at==plan.steps.size()) {
            activeReview=null;
            onStatus.accept("已完成 "+at+" 步");
            protect(new AlertDialog.Builder(context).setTitle("本机计划已完成")
                    .setMessage(String.join("\n\n",results))
                    .setNegativeButton("查看手记",(d,w) -> show(null))
                    .setPositiveButton("完成",null).create());
            return;
        }
        WorkspacePlan.Step step=plan.steps.get(at);
        String details=step.title()+"\n"+step.value;
        if (at>0) details+="\n\n上一步："+results.get(at-1);
        Runnable stopped=() -> {
            activeReview=null;
            onStatus.accept("已停止，保留已完成的 "+at+" 步");
        };
        AlertDialog review=new AlertDialog.Builder(context)
                .setTitle("本机任务  ·  "+(at+1)+" / "+plan.steps.size())
                .setMessage(details).setOnCancelListener(d -> stopped.run())
                .setNegativeButton("停止",(d,w) -> stopped.run())
                .setPositiveButton("批准本步",(d,w) -> {
                    if (activeReview!=d || context.isFinishing() || context.isDestroyed()) return;
                    try {
                        String result=run(step);
                        results.add((at+1)+"   "+result);
                        review(plan,results,onStatus);
                    } catch (IllegalArgumentException invalid) {
                        stopped.run();
                        Toast.makeText(context,invalid.getMessage(),Toast.LENGTH_LONG).show();
                    }
                }).create();
        activeReview=review;
        protect(review);
        android.widget.Button approve=review.getButton(AlertDialog.BUTTON_POSITIVE);
        approve.setEnabled(false);
        approve.postDelayed(() -> approve.setEnabled(true),500);
    }

    void show(Runnable scratchpad) {
        if (!valid) {
            Toast.makeText(context,"工作区不可读，未更改数据。",Toast.LENGTH_LONG).show();
            return;
        }
        ScrollView holder=new ScrollView(context);
        LinearLayout root=ui.stack(false);
        root.setBackgroundColor(PAPER);
        root.setPadding(ui.dp(15),ui.dp(12),ui.dp(15),ui.dp(18));
        holder.addView(root);
        if (scratchpad!=null) ui.add(root,ui.button("打开随手写",PALE,TEAL,scratchpad),0);
        ui.line(root,"本机共 "+entries.size()+" / "+WorkspacePlan.CAPACITY+" 条",15,INK,true,12);
        ui.line(root,"在首页输入「记笔记 内容」「添加待办 事项」或「搜索 关键词」，可用分号组合。",14,GRAY,false,6);
        AlertDialog dialog=new AlertDialog.Builder(context).setTitle("手记与待办")
                .setView(holder).setNegativeButton("关闭",null).create();
        for (Entry entry:entries) {
            LinearLayout card=ui.card(root,WHITE);
            ui.line(card,entry.text,16,INK,false,0).setTextIsSelectable(true);
            LinearLayout row=ui.add(card,ui.stack(true),8);
            if (entry.todo) {
                CheckBox done=new CheckBox(context);
                done.setText(entry.done?"已完成":"待办");
                done.setChecked(entry.done);
                done.setOnCheckedChangeListener((button,checked) -> {
                    entry.done=checked;
                    save();
                    button.setText(entry.done?"已完成":"待办");
                });
                ui.flex(row,done,1);
            } else ui.flex(row,ui.label("笔记",14,GRAY,false),1);
            row.addView(ui.button("删除",WHITE,RED,() ->
                    protect(new AlertDialog.Builder(context).setTitle("从本机删除？")
                        .setMessage(entry.label()+"\n\n删除后不可恢复。").setNegativeButton("取消",null)
                        .setPositiveButton("删除",(d,w) -> {
                            entries.remove(entry);
                            save();
                            dialog.dismiss();
                            show(scratchpad);
                        }).create())));
        }
        protect(dialog);
    }

    private static void protect(AlertDialog dialog) {
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.show();
        if (dialog.getButton(AlertDialog.BUTTON_POSITIVE)!=null)
            dialog.getButton(AlertDialog.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
    }
}
