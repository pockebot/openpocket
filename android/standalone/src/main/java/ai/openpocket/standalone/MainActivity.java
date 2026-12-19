package ai.openpocket.standalone;

import static ai.openpocket.standalone.Ui.*;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.net.Uri;
import android.provider.CalendarContract;
import android.graphics.Insets;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.speech.RecognizerIntent;
import android.text.InputFilter;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.Locale;

public final class MainActivity extends Activity {
    private static final int SPEECH = 41;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private Ui ui;
    private EditText goal;
    private LinearLayout body;
    private ScrollView scroll;
    private TextView state;
    private TextView activity;
    private boolean demoRunning;
    private AlertDialog demo;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ui = new Ui(this);
        scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        body = ui.stack(false);
        body.setPadding(ui.dp(18),ui.dp(18),ui.dp(18),ui.dp(32));
        body.setFocusableInTouchMode(true);
        scroll.addView(body,new ScrollView.LayoutParams(-1,-2));
        getWindow().setDecorFitsSystemWindows(false);
        scroll.setOnApplyWindowInsetsListener((v,insets) -> {
            Insets safe = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout()
                    | WindowInsets.Type.ime());
            v.setPadding(safe.left,safe.top,safe.right,safe.bottom);
            return insets;
        });
        setContentView(scroll);
        buildHome();
        if (saved != null) goal.setText(saved.getString("goal",""));
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putString("goal",goal.getText().toString());
        super.onSaveInstanceState(out);
    }

    private void buildHome() {
        LinearLayout header = ui.add(body,ui.stack(true),0);
        ImageView icon = new ImageView(this);
        icon.setImageResource(R.drawable.pocket);
        icon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        header.addView(icon, new LinearLayout.LayoutParams(ui.dp(42),ui.dp(42)));
        ui.flex(header,ui.label("OpenPocket",24,INK,true),1);
        header.addView(ui.button("手记",WHITE,INK,this::notes));

        ui.line(body,"今天想做什么？",27,INK,true,24);
        ui.line(body,"在本机启动任务，随时可以停止。",14,GRAY,false,4);
        LinearLayout card = ui.card(body,WHITE);
        LinearLayout mode = ui.add(card,ui.stack(true),0);
        ui.flex(mode,ui.label("本地指令",15,TEAL,true),1);
        mode.addView(ui.label("无需账号",13,GRAY,false));
        goal = ui.add(card,ui.field("例如：计算 (12+3)*4"),12);
        goal.setMinLines(2);
        goal.setMaxLines(4);
        goal.setFilters(new InputFilter[]{new InputFilter.LengthFilter(240)});
        goal.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE |
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        LinearLayout controls = ui.add(card,ui.stack(true),12);
        ui.flex(controls,ui.button("语音",PEACH,ORANGE,this::speech),1);
        ui.flex(controls,ui.button("预览任务",INK,WHITE,this::preview),2);
        ui.add(card,ui.button("试一试：计算 (12+3) × 4",PAPER,INK,() -> {
            goal.setText("计算 (12+3)*4");
            preview();
        }),10);
        LinearLayout examples = ui.add(card,ui.stack(true),8);
        ui.flex(examples,ui.button("地图搜索",PAPER,INK,() -> useSample("地图搜索 人民广场")),1);
        ui.flex(examples,ui.button("日历草稿",PAPER,INK,() -> useSample("日历草稿 项目复盘")),1);
        state = ui.line(body,"准备就绪",15,TEAL,true,20);
        state.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        activity = ui.line(body,"计算器演练会在本机逐键执行，并核对最终结果。",14,GRAY,false,6);
        activity.setTextIsSelectable(true);
        ui.line(body,"任务内容不会保存到日志。语音输入由系统识别服务处理。",12,GRAY,false,22);
    }

    private void useSample(String text) {
        goal.setText(text);
        goal.setSelection(goal.length());
    }

    private void handoff(Handoff request) {
        Intent intent;
        if (request.map) {
            intent = new Intent(Intent.ACTION_VIEW,Uri.parse("geo:0,0?q=" + Uri.encode(request.value)));
        } else {
            intent = new Intent(Intent.ACTION_INSERT,CalendarContract.Events.CONTENT_URI)
                    .putExtra(CalendarContract.Events.TITLE,request.value);
        }
        if (intent.resolveActivity(getPackageManager()) == null) {
            show("没有找到支持此操作的应用。");
            return;
        }
        new AlertDialog.Builder(this)
                .setTitle(request.map?"交给地图搜索？":"创建日历草稿？")
                .setMessage(request.preview()).setNegativeButton("取消",null)
                .setPositiveButton("选择应用",(d,w) -> {
                    try {
                        startActivity(Intent.createChooser(intent,"选择应用"));
                        state.setText("已请求系统交接");
                        activity.setText("实际执行、取消或保存状态请在目标应用中核对。");
                    } catch (ActivityNotFoundException | SecurityException unavailable) {
                        show("无法交接，请检查目标应用是否可用。");
                    }
                }).show();
    }

    private void speech() {
        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE,Locale.getDefault().toLanguageTag())
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true)
                .putExtra(RecognizerIntent.EXTRA_PROMPT,"说出任务，识别后仍需你确认");
        try {
            startActivityForResult(intent,SPEECH);
        } catch (ActivityNotFoundException | SecurityException unavailable) {
            show("未找到可用的系统语音识别服务，请用文字输入。");
        }
    }

    @Override protected void onActivityResult(int code,int result,Intent data) {
        super.onActivityResult(code,result,data);
        if (code != SPEECH || result != RESULT_OK || data == null) return;
        ArrayList<String> choices = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
        if (choices != null && !choices.isEmpty()) goal.setText(choices.get(0));
    }

    private void preview() {
        getSystemService(InputMethodManager.class).hideSoftInputFromWindow(goal.getWindowToken(),0);
        String task = goal.getText().toString().trim();
        try {
            Handoff nativeAction = Handoff.parse(task);
            if (nativeAction != null) {
                handoff(nativeAction);
                return;
            }
            Commands.Plan plan = Commands.parse(task);
            if (!plan.isMath() || !plan.open.isEmpty()) {
                show("内置计算器演练仅支持四则运算。");
                return;
            }
            new AlertDialog.Builder(this)
                    .setTitle("在内置计算器执行？")
                    .setMessage(plan.preview())
                    .setNegativeButton("取消",null)
                    .setPositiveButton("开始演练",(d,w) -> runDemo(plan))
                    .show();
        } catch (IllegalArgumentException error) { show(error.getMessage()); }
    }

    private void runDemo(Commands.Plan plan) {
        if (demoRunning) return;
        LinearLayout content = ui.stack(false);
        content.setPadding(ui.dp(22),ui.dp(12),ui.dp(22),ui.dp(6));
        TextView display = ui.line(content,"0",30,INK,true,4);
        display.setGravity(Gravity.END);
        display.setTextIsSelectable(true);
        TextView step = ui.line(content,"正在准备",15,GRAY,false,8);
        step.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout[] rows = new LinearLayout[5];
        StringBuilder expression = new StringBuilder();
        java.util.Map<String,Button> buttons = new java.util.HashMap<>();
        String[] keys = {"()", "789÷", "456×", "123-", "0.=+"};
        for (int i=0; i<keys.length; i++) {
            rows[i] = ui.add(content,ui.stack(true),6);
            for (char ch : keys[i].toCharArray()) {
                String key = String.valueOf(ch);
                Button b = ui.button(key,Character.isDigit(ch)?PAPER:PEACH,INK,() -> {
                    if (ch == '=') {
                        display.setText(Arithmetic.evaluate(expression.toString()));
                    } else {
                        expression.append(ch);
                        display.setText(expression);
                    }
                });
                b.setEnabled(false);
                buttons.put(key,b);
                ui.flex(rows[i],b,1);
            }
        }
        ScrollView holder = new ScrollView(this);
        holder.addView(content);
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("内置计算器")
                .setView(holder).setNegativeButton("停止",null).create();
        Runnable player = new Runnable() {
            int at;
            Button previous;
            @Override public void run() {
                if (!demoRunning || !dialog.isShowing()) return;
                if (previous != null) previous.setAlpha(1f);
                if (at == plan.steps.size()) {
                    demoRunning = false;
                    boolean ok = plan.result.contentEquals(display.getText());
                    state.setText(ok?"已完成  ·  结果已核对":"结果不一致");
                    activity.setText(plan.expression + " = " + display.getText());
                    step.setText(ok?"结果已核对":"未通过核对");
                    step.setTextColor(ok?TEAL:RED);
                    dialog.getButton(AlertDialog.BUTTON_NEGATIVE).setText("完成");
                    return;
                }
                Commands.Step current = plan.steps.get(at++);
                previous = buttons.get(current.value);
                previous.setAlpha(.46f);
                previous.performClick();
                step.setText(at + " / " + plan.steps.size() + "    " + current.title());
                handler.postDelayed(this,320);
            }
        };
        dialog.setOnDismissListener(d -> {
            handler.removeCallbacks(player);
            demo = null;
            if (demoRunning) {
                state.setText("已停止");
                activity.setText("未继续执行剩余步骤。");
            }
            demoRunning = false;
        });
        dialog.show();
        demo = dialog;
        demoRunning = true;
        state.setText("正在演练");
        handler.postDelayed(player,320);
    }

    private void notes() {
        EditText edit = ui.field("只保存在这部手机上的个人手记");
        edit.setText(getPreferences(MODE_PRIVATE).getString("note",""));
        edit.setMinLines(5);
        edit.setMaxLines(10);
        edit.setFilters(new InputFilter[]{new InputFilter.LengthFilter(4000)});
        edit.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        new AlertDialog.Builder(this)
                .setTitle("本地手记")
                .setView(edit)
                .setNegativeButton("取消",null)
                .setPositiveButton("保存",(d,w) -> {
                    getPreferences(MODE_PRIVATE).edit().putString("note",edit.getText().toString()).apply();
                    show("手记已保存在本机");
                }).show();
    }

    private void show(String message) { Toast.makeText(this,message,Toast.LENGTH_LONG).show(); }

    @Override protected void onStop() {
        super.onStop();
        if (demoRunning) {
            demoRunning = false;
            state.setText("切换应用，演练已停止");
            activity.setText("未继续执行剩余步骤。");
        }
        if (demo != null) demo.dismiss();
    }
}
