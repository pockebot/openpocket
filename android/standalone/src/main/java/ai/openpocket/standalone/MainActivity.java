package ai.openpocket.standalone;

import static ai.openpocket.standalone.Ui.*;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.provider.CalendarContract;
import android.provider.Settings;
import android.graphics.Insets;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.speech.RecognizerIntent;
import android.text.InputFilter;
import android.text.InputType;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

public final class MainActivity extends Activity {
    private final VoiceRequest voice = new VoiceRequest();
    private boolean resumed;
    private long plannerVersion;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private Ui ui;
    private EditText goal;
    private LinearLayout body;
    private ScrollView scroll;
    private TextView state;
    private TextView activity;
    private boolean demoRunning;
    private AlertDialog demo;
    private Targets.Target target;
    private Button targetButton;
    private Button previewButton;
    private Button labExample;
    private Button access;
    private String seenStatus="";
    private Workspace workspace;
    private AlertDialog recovery;
    private Button planner,autoRun,speakRun;
    private TextView modeHint;
    private boolean signingIn, subscription;
    private String selectedModel="",gateway="",gatewayKey="";
    private CloudPlanner pendingPlan;
    private long requestId;

    private void choosePlanner() {
        voice.cancel();
        if (signingIn) { ChatLogin.cancel(); return; }
        if (pendingPlan!=null) return;
        String[] options={"本机规则 · 不联网","使用 ChatGPT 登录","选择 ChatGPT 套餐模型","配置兼容 API","管理 ChatGPT 用量","退出 ChatGPT"};
        new AlertDialog.Builder(this).setTitle("自动任务的规划方式")
                .setItems(options,(d,n) -> {
                    switch (n) {
                        case 0: selectPlanner("",false,"",""); break;
                        case 1: login(); break;
                        case 2: chooseModels(); break;
                        case 3: apiDialog(); break;
                        case 4:
                            try { startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse("https://chatgpt.com/settings/usage"))); }
                            catch (RuntimeException e) { show("请在 ChatGPT 设置查看用量。"); }
                            break;
                        case 5:
                            selectPlanner("",false,"","");
                            planner.setEnabled(false);
                            new Thread(() -> {
                                boolean ok=false;
                                try { ok=ChatSession.signOut(this); } catch (Exception ignored) {}
                                final boolean revoked=ok;
                                runOnUiThread(() -> {
                                    planner.setEnabled(true);
                                    report("退出 ChatGPT",revoked?"会话已退出。":"未确认完整撤销，请在 ChatGPT 设置中断开授权。");
                                });
                            },"OpenPocket-signout").start();
                            break;
                    }
                }).setNegativeButton("取消",null).show();
    }

    private void report(String heading,String message) {
        state.setText(heading);
        activity.setText(message);
        scroll.post(() -> scroll.scrollTo(0,0));
    }

    private void selectPlanner(String model,boolean plan,String endpoint,String apiKey) {
        ++plannerVersion;
        voice.cancel();
        gatewayKey=apiKey; gateway=endpoint; subscription=plan; selectedModel=model;
        planner.setText(model.isEmpty()?"本机规则  ·  选择模型或登录":(plan?"ChatGPT 套餐 · ":"API · ")+model);
        modeHint.setText(model.isEmpty()?"本机执行 · 仅 Google 计算器和 Pocket Lab，可随时停止。"
            :"执行会发送本次任务文字给 "+(plan?"OpenAI，使用 ChatGPT 套餐。":"指定 API，可能收费。")
            +"不发送屏幕或历史。可在规划方式中管理用量。");
        report("已选择规划方式",model.isEmpty()?"不调用模型。":"每次启动只请求一次计划，手机本地执行并核验。");
    }

    private void login() {
        signingIn=true;
        planner.setText("取消 ChatGPT 登录");
        report("等待浏览器授权","请本人完成登录并允许使用套餐，再回到 OpenPocket。");
        ChatLogin.signIn(this,status -> {
            signingIn=false;
            planner.setText("本机规则  ·  选择模型或登录");
            selectPlanner("",false,"","");
            report("ChatGPT",status);
            if (!"已连接 ChatGPT。".equals(status)) return;
            if (!getPreferences(MODE_PRIVATE).getBoolean("planWelcome",false)) {
                new AlertDialog.Builder(this).setTitle("正在使用 ChatGPT 套餐")
                    .setMessage("选择套餐模型后，符合条件的请求将使用你的套餐额度或可用积分。可在 ChatGPT 设置中管理用量。")
                    .setPositiveButton("知道了",(d,w) -> {
                        getPreferences(MODE_PRIVATE).edit().putBoolean("planWelcome",true).apply();
                        chooseModels();
                    }).show();
            } else chooseModels();
        });
    }

    private void chooseModels() {
        planner.setEnabled(false);
        report("正在读取套餐模型","只显示此账户返回的可选模型。");
        new Thread(() -> {
            try {
                java.util.LinkedHashMap<String,String> models=ChatSession.models(this);
                runOnUiThread(() -> {
                    if (isDestroyed() || isFinishing()) return;
                    planner.setEnabled(true);
                    String[] slugs=models.keySet().toArray(new String[0]);
                    new AlertDialog.Builder(this).setTitle("使用 ChatGPT 套餐")
                        .setItems(models.values().toArray(new String[0]),(d,i) -> selectPlanner(slugs[i],true,"",""))
                        .setNegativeButton("取消",null).show();
                });
            } catch (Exception failed) {
                runOnUiThread(() -> {
                    planner.setEnabled(true);
                    report("没有可用模型","请检查网络、授权与套餐资格，或重新使用 ChatGPT 登录。");
                });
            }
        },"OpenPocket-catalog").start();
    }

    private void apiDialog() {
        LinearLayout form=ui.stack(false);
        form.setPadding(ui.dp(18),ui.dp(10),ui.dp(18),ui.dp(10));
        ui.line(form,"兼容 Chat Completions。每次自动任务只提交目标文字。建议使用短期网关令牌，不保存密钥。",14,GRAY,false,0);
        EditText url=ui.add(form,ui.field("https://服务地址/v1"),10);
        EditText model=ui.add(form,ui.field("模型标识"),6);
        EditText key=ui.add(form,ui.field("临时令牌"),6);
        key.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_VARIATION_PASSWORD);
        key.setSaveEnabled(false);
        for (EditText item:new EditText[]{url,model,key}) item.setSingleLine();
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle("配置自动规划")
                .setView(form).setNegativeButton("取消",null).setPositiveButton("使用 API",null).create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(d -> key.setText(""));
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            try {
                ModelConfig checked=new ModelConfig(url.getText().toString().trim(),model.getText().toString().trim(),
                        key.getText().toString().trim(),"test");
                selectPlanner(checked.model,false,checked.endpoint.toString(),checked.key);
                dialog.dismiss();
            } catch (IllegalArgumentException e) { key.setError(e.getMessage()); }
        });
    }

    private void cancelPlan() {
        if (pendingPlan==null) return;
        ++requestId;
        pendingPlan.cancel();
        busy(null);
        report("规划已停止","不会执行迟到的建议。");
    }

    private void busy(CloudPlanner inFlight) {
        pendingPlan=inFlight;
        autoRun.setText(inFlight==null?"自动执行":"停止规划");
        planner.setEnabled(inFlight==null);
        speakRun.setEnabled(inFlight==null);
        goal.setEnabled(inFlight==null);
    }

    private void autoRun() {
        voice.cancel();
        if (pendingPlan!=null) { cancelPlan(); return; }
        if (signingIn || !planner.isEnabled()) { show("请先完成账户操作"); return; }
        if (TaskService.current()==null) { explainAccess(); return; }
        getSystemService(InputMethodManager.class).hideSoftInputFromWindow(goal.getWindowToken(),0);
        body.requestFocus();
        String text=goal.getText().toString().trim();
        final GoalPlan constraint;
        try {
            constraint=GoalPlan.parse(text);
            resolveGoal(constraint);
        } catch (IllegalArgumentException e) { report("未执行",e.getMessage()); return; }
        if (selectedModel.isEmpty()) { executeGoal(constraint,"本机规则"); return; }
        String model=selectedModel, endpoint=gateway, key=gatewayKey;
        boolean plan=subscription;
        CloudPlanner client=new CloudPlanner();
        final long id=++requestId;
        busy(client);
        report("正在规划 · "+model,"只发送本次指令，计划通过核验后自动执行。");
        handler.postDelayed(() -> { if (requestId==id && pendingPlan==client) cancelPlan(); },45000);
        new Thread(() -> {
            try {
                ModelConfig cfg=new ModelConfig(plan?"https://api.openai.com/v1":endpoint,model,
                        plan?ChatSession.access(this):key,text);
                String response=client.request(cfg,plan);
                GoalPlan generated=validatedPlan(constraint,response);
                runOnUiThread(() -> {
                    if (requestId!=id || pendingPlan!=client) return;
                    busy(null);
                    if (!hasWindowFocus() || !goal.getText().toString().trim().equals(text)) {
                        report("已停止","任务或窗口发生变化。"); return;
                    }
                    executeGoal(generated,model);
                });
            } catch (Exception e) {
                runOnUiThread(() -> {
                    if (requestId!=id || pendingPlan!=client) return;
                    busy(null);
                    report("模型规划未通过","检查网络、用量和授权；若模型返回的目标或算式与指令不符，也会拒绝。未降级执行。");
                });
            }
        },"OpenPocket-plan").start();
    }

    private GoalPlan validatedPlan(GoalPlan expected,String raw) throws Exception {
        org.json.JSONObject json=new org.json.JSONObject(raw);
        String app=json.getString("app");
        GoalPlan result;
        if (expected.math && "calculator".equals(app)) result=GoalPlan.parse(json.getString("expression"));
        else if (!expected.math && "lab".equals(app)) result=GoalPlan.parse("输入「"+json.getString("text")+"」；点击 Mark；检查 Marked");
        else throw new IllegalArgumentException();
        if (result.math!=expected.math || result.plan.steps.size()!=expected.plan.steps.size()) throw new IllegalArgumentException();
        for (int i=0;i<result.plan.steps.size();i++)
            if (!expected.allows(result.plan.steps.get(i),i)) throw new IllegalArgumentException();
        return result;
    }

    private Targets.Target resolveGoal(GoalPlan task) {
        Targets.Target app;
        if (task.math) {
            app=uniqueSystemCalculator();
            if (!app.pkg.equals("com.google.android.calculator")) throw new IllegalArgumentException("自动模式需要 Google 计算器。");
        } else {
            if (!labInstalled()) throw new IllegalArgumentException("未安装已验证签名的 Pocket Lab。");
            app=new Targets.Target("Pocket Lab",getPackageName()+".lab");
        }
        if (target!=null && !app.pkg.equals(target.pkg)) throw new IllegalArgumentException("目标和所选应用不符，请先清除目标。");
        return app;
    }

    private void executeGoal(GoalPlan task,String source) {
        TaskService service=TaskService.current();
        if (service==null || isFinishing() || isDestroyed()) { report("任务未启动","连接已断开。"); return; }
        boolean armed=false;
        try {
            Targets.Target app=resolveGoal(task);
            Intent launch=getPackageManager().getLaunchIntentForPackage(app.pkg);
            if (launch==null || launch.getComponent()==null || !app.pkg.equals(launch.getComponent().getPackageName()))
                throw new IllegalArgumentException("应用不可用");
            service.startAuto(task,app.pkg,app.name);
            armed=true;
            seenStatus="";
            report("自动执行 · "+source,app.name+" · "+task.plan.steps.size()+" 步");
            startActivity(launch);
        } catch (RuntimeException rejected) {
            if (armed) service.cancel("未能启动目标");
            report("未执行","请确认目标、无障碍服务和当前任务状态。");
        }
    }

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ui = new Ui(this);
        workspace = new Workspace(this);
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
        if (saved!=null) {
            goal.setText(saved.getString("goal",""));
            if (saved.getBoolean("workspaceInterrupted")) {
                recovery=new AlertDialog.Builder(this).setTitle("本机计划已中断")
                        .setMessage("页面已重新创建，未自动继续。已批准的笔记或待办可能已经保存，重新执行前请先检查手记，避免重复写入。")
                        .setNegativeButton("知道了",null)
                        .setPositiveButton("查看手记",(d,w) -> workspace.show(this::notes)).show();
            }
        }
    }

    @Override protected void onResume() {
        super.onResume();
        resumed=true;
        TaskService service=TaskService.current();
        if (service!=null) service.cancel("已返回 OpenPocket，任务已停止");
        refreshConnection.run();
        labExample.setVisibility(labInstalled()?View.VISIBLE:View.GONE);
        String status=TaskService.lastStatus();
        if (!status.isEmpty() && !seenStatus.equals(status)) {
            seenStatus=status;
            state.setText("最近的应用任务");
            activity.setText(status);
            scroll.post(() -> scroll.scrollTo(0,0));
        }
        dispatchVoice();
    }

    // The service can bind after Settings returns. Only observe our in-process connection.
    private final Runnable refreshConnection=new Runnable() {
        @Override public void run() {
            boolean active=TaskService.current()!=null;
            String label=active?"无障碍已连接  ·  管理权限":"无障碍未连接  ·  查看开启步骤";
            if (!label.contentEquals(access.getText())) {
                access.setText(label);
                access.setTextColor(active?TEAL:ORANGE);
                access.setBackgroundTintList(android.content.res.ColorStateList.valueOf(active?PALE:PEACH));
            }
            handler.postDelayed(this,1000);
        }
    };

    @Override protected void onPause() {
        resumed=false;
        if (voice.awaitingFocus()) voice.cancel();
        cancelPlan();
        handler.removeCallbacks(refreshConnection);
        super.onPause();
    }

    @Override protected void onSaveInstanceState(Bundle out) {
        out.putString("goal",goal.getText().toString());
        out.putBoolean("workspaceInterrupted",workspace.reviewing() || (recovery!=null && recovery.isShowing()));
        super.onSaveInstanceState(out);
    }

    @Override protected void onDestroy() {
        voice.cancel();
        if (signingIn) ChatLogin.cancel();
        workspace.dismissReview();
        if (recovery!=null) recovery.dismiss();
        super.onDestroy();
    }

    private void buildHome() {
        LinearLayout header = ui.add(body,ui.stack(true),0);
        ImageView icon = new ImageView(this);
        icon.setImageResource(R.drawable.pocket);
        icon.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        header.addView(icon, new LinearLayout.LayoutParams(ui.dp(42),ui.dp(42)));
        ui.flex(header,ui.label("OpenPocket",21,INK,true),1);
        Button skills=ui.button("技能",PALE,TEAL,
                () -> SkillDialog.show(this,goal.getText().toString(),this::useSample));
        header.addView(skills,new LinearLayout.LayoutParams(ui.dp(54),-2));
        Button notes=ui.button("手记",WHITE,INK,() -> workspace.show(this::notes));
        LinearLayout.LayoutParams buttonParams=new LinearLayout.LayoutParams(ui.dp(54),-2);
        buttonParams.leftMargin=ui.dp(6);
        header.addView(notes,buttonParams);

        ui.line(body,"说一句，交给手机",25,INK,true,14);
        access=ui.add(body,ui.button("无障碍服务",PEACH,ORANGE,this::explainAccess),8);
        access.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout taskCard=ui.card(body,WHITE);
        planner=ui.add(taskCard,ui.button("本机规则  ·  选择模型或登录",PALE,TEAL,this::choosePlanner),0);
        goal=ui.add(taskCard,ui.field("输入任务，或用语音说出目标"),10);
        goal.setMinLines(2);
        goal.setMaxLines(4);
        goal.setFilters(new InputFilter[]{new InputFilter.LengthFilter(240)});
        goal.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE |
                InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        LinearLayout run=ui.add(taskCard,ui.stack(true),8);
        speakRun=ui.button("说话执行",PALE,TEAL,() -> speech(true));
        autoRun=ui.button("自动执行",TEAL,WHITE,this::autoRun);
        ui.flex(run,speakRun,1);
        ui.flex(run,autoRun,1);
        modeHint=ui.line(taskCard,"本机执行 · 只操作 Google 计算器或 Pocket Lab。无需逐步批准，随时可停。",13,GRAY,false,8);
        state=ui.line(body,"等待任务",15,TEAL,true,12);
        state.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        activity=ui.line(body,"可说「用计算器算一下」加上你的算式。请先保证算式为空。",14,GRAY,false,4);
        activity.setTextIsSelectable(true);
        ui.line(body,"逐步审批模式",19,INK,true,20);
        LinearLayout card=ui.card(body,WHITE);
        targetButton=ui.add(card,ui.button("1   选择要操作的应用",PALE,TEAL,this::pickTarget),0);
        labExample=ui.add(card,ui.button("跨应用测试  ·  Pocket Lab",PALE,TEAL,this::labTask),6);
        labExample.setVisibility(View.GONE);
        LinearLayout quick=ui.add(card,ui.stack(true),8);
        ui.flex(quick,ui.button("点击控件",PAPER,INK,() -> shortcut("点击")),1);
        ui.flex(quick,ui.button("输入文字",PAPER,INK,() -> shortcut("输入")),1);
        ui.flex(quick,ui.button("向下浏览",PAPER,INK,() -> shortcut("向下浏览")),1);
        LinearLayout controls = ui.add(card,ui.stack(true),12);
        ui.flex(controls,ui.button("语音",PEACH,ORANGE,this::speech),1);
        previewButton=ui.button("预览跨应用任务",INK,WHITE,this::preview);
        ui.flex(controls,previewButton,2);
        goal.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s,int start,int count,int after) {}
            @Override public void onTextChanged(CharSequence s,int start,int before,int count) {}
            @Override public void afterTextChanged(Editable s) {
                if (!settingTranscript && voice.awaitingFocus()) voice.cancel();
                updatePreviewTitle();
            }
        });
        LinearLayout provider=ui.card(body,WHITE);
        ui.line(provider,"模型规划  ·  可选",17,INK,true,0);
        ui.line(provider,"先选择目标、在上方输入任务。使用你自己的兼容接口，每轮发送前可检查内容，模型建议也需单独批准。",14,GRAY,false,8);
        ui.add(provider,ui.button("使用模型预览此任务",PEACH,ORANGE,this::model),12);
        LinearLayout local=ui.card(body,WHITE);
        ui.line(local,"仅在 OpenPocket 内运行",17,INK,true,0);
        ui.line(local,"无需无障碍权限。笔记、待办和内置计算器不操作其他应用。",14,GRAY,false,5);
        ui.add(local,ui.button("仅本机演练  ·  (12+3) × 4",PAPER,INK,() -> {
            useSample("计算 (12+3)*4");
            preview();
        }),10);
        ui.add(local,ui.button("多步示例  ·  笔记、待办和搜索",PAPER,INK,() -> {
            useSample(WorkspacePlan.EXAMPLE);
            preview();
        }),8);
        LinearLayout handoffs=ui.card(body,WHITE);
        ui.line(handoffs,"交给系统打开",17,INK,true,0);
        ui.line(handoffs,"仅交接内容，请在目标应用自行完成。",14,GRAY,false,5);
        LinearLayout intents = ui.add(handoffs,ui.stack(true),8);
        ui.flex(intents,ui.button("地图搜索",PAPER,INK,() -> useSample("地图搜索 人民广场")),1);
        ui.flex(intents,ui.button("日历草稿",PAPER,INK,() -> useSample("日历草稿 项目复盘")),1);
        ui.line(body,"任务内容不会保存到日志。语音输入由系统识别服务处理。",12,GRAY,false,22);
    }

    private void useSample(String text) {
        selectTarget(null);
        goal.setText(text);
        goal.setSelection(goal.length());
        scroll.post(() -> scroll.scrollTo(0,0));
    }

    private void updatePreviewTitle() {
        String title="预览跨应用任务";
        String task=goal.getText().toString().trim();
        if (target==null && !task.isEmpty()) {
            try {
                if (WorkspacePlan.parse(task)!=null) title="预览本机计划";
                else if (Handoff.parse(task)!=null) title="预览系统交接";
                else if (Arithmetic.accepts(Arithmetic.normalize(task))) title="预览内置计算";
            } catch (IllegalArgumentException invalid) { title="检查指令"; }
        }
        if (!title.contentEquals(previewButton.getText())) previewButton.setText(title);
    }

    private void shortcut(String kind) {
        if (target==null) {
            pickTarget(() -> shortcut(kind));
            return;
        }
        if ("向下浏览".equals(kind)) {
            goal.setText(kind);
            return;
        }
        boolean tap="点击".equals(kind);
        EditText value=ui.field(tap?"填写唯一可见的名称，例如：计时器":"只填入空白普通文本框");
        value.setSingleLine();
        value.setFilters(new InputFilter[]{new InputFilter.LengthFilter(120)});
        AlertDialog entry=new AlertDialog.Builder(this).setTitle(tap?"要点击哪个控件？":"要输入什么文字？")
                .setMessage(target.title()+"\n只会填入指令，预览后仍需你确认。")
                .setView(value).setNegativeButton("取消",null).setPositiveButton("填入指令",null).create();
        entry.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        entry.show();
        entry.getButton(AlertDialog.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
        entry.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            String raw=value.getText().toString().trim();
            try {
                Safety.requireSafeCommand(raw);
                String instruction=kind+" "+raw;
                Commands.Plan parsed=Commands.parse(instruction);
                if (parsed.steps.size()!=1 || !parsed.steps.get(0).value.equals(raw)) {
                    throw new IllegalArgumentException("快捷项只支持一个动作，请直接在首页输入组合步骤。");
                }
                goal.setText(instruction);
                entry.dismiss();
            } catch (IllegalArgumentException error) { value.setError(error.getMessage()); }
        });
    }

    private Targets.Target uniqueSystemCalculator() {
        PackageManager pm=getPackageManager();
        Targets.Target found=null;
        try {
            for (Targets.Target app:Targets.list(pm,getPackageName())) {
                if (!Safety.calculator(app.pkg)) continue;
                ApplicationInfo info=pm.getApplicationInfo(app.pkg,0);
                if (!info.enabled || (info.flags & (ApplicationInfo.FLAG_SYSTEM
                        | ApplicationInfo.FLAG_UPDATED_SYSTEM_APP))==0) continue;
                Intent intent=pm.getLaunchIntentForPackage(app.pkg);
                if (intent==null || intent.getComponent()==null
                        || !app.pkg.equals(intent.getComponent().getPackageName())) continue;
                if (found!=null) throw new IllegalArgumentException("发现多个受支持的系统计算器，无法唯一确定目标。");
                found=app;
            }
        } catch (PackageManager.NameNotFoundException | SecurityException unavailable) {
            throw new IllegalArgumentException("无法确认系统计算器的身份。");
        }
        if (found==null) throw new IllegalArgumentException("未找到受支持且可启动的系统计算器。");
        return found;
    }


    private boolean labInstalled() {
        String lab=getPackageName()+".lab";
        return getPackageManager().checkSignatures(getPackageName(),lab)==android.content.pm.PackageManager.SIGNATURE_MATCH
                && getPackageManager().getLaunchIntentForPackage(lab)!=null;
    }

    private void labTask() {
        if (!labInstalled()) { labExample.setVisibility(View.GONE); return; }
        try {
            Targets.Target app=Targets.select(Targets.list(getPackageManager(),getPackageName()),getPackageName()+".lab",null);
            selectTarget(app);
            goal.setText("输入 hello；点击 Mark；检查 Marked");
            preview();
        } catch (IllegalArgumentException unavailable) { show(unavailable.getMessage()); }
    }

    private void pickTarget() {
        pickTarget(null);
    }

    private void pickTarget(Runnable next) {
        List<Targets.Target> apps=Targets.list(getPackageManager(),getPackageName());
        String[] entries=new String[apps.size()+1];
        entries[0]="清除目标  ·  可使用本机工具或按名称打开";
        for (int i=0; i<apps.size(); i++) entries[i+1]=apps.get(i).title();
        new AlertDialog.Builder(this).setTitle("选择本次任务的目标")
                .setItems(entries,(d,i) -> {
                    selectTarget(i==0?null:apps.get(i-1));
                    if (target!=null && next!=null) next.run();
                })
                .setNegativeButton("取消",null).show();
    }

    private void selectTarget(Targets.Target app) {
        target=app;
        targetButton.setText(target==null?"1   选择要操作的应用":"1   "+target.name+"  ·  更换应用");
        updatePreviewTitle();
    }

    private void explainAccess() {
        new AlertDialog.Builder(this).setTitle("由你批准每个动作")
                .setMessage("系统无障碍权限允许读取屏幕、操作应用。OpenPocket 只在你主动开始跨应用任务后读取指定前台应用的可见控件，并显示审批栏。\n\n本地模式不上传内容。切换应用、锁屏或超时会停止；你也可以随时点「停止」。请勿用于涉及私密数据或交易的页面。\n\n如同意，请在系统设置中选择 OpenPocket 并手动开启。可随时在同一处关闭。若设备限制此设置，请遵守设备政策，使用无需权限的功能。")
                .setNegativeButton("取消",null)
                .setPositiveButton("前往设置",(d,w) -> {
                    try { startActivity(new Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)); }
                    catch (ActivityNotFoundException | SecurityException unavailable) { show("请手动打开系统无障碍设置。"); }
                }).show();
    }

    private void external(Commands.Plan plan) {
        if (target==null && plan.open.isEmpty()) {
            show("请先选择目标应用。");
            pickTarget();
            return;
        }
        Targets.Target app=Targets.select(Targets.list(getPackageManager(),getPackageName()),plan.open,target);
        if (plan.isMath() && !Safety.calculator(app.pkg)) throw new IllegalArgumentException("仅在已知的计算器中执行算式。");
        boolean read=!plan.steps.isEmpty();
        if (read && TaskService.current()==null) {
            explainAccess();
            return;
        }
        String message=app.title()+"\n\n"+plan.preview();
        if (plan.isMath()) message+="\n请确保计算器中没有上次的算式。";
        if (read) message+="\n\n仅读取此应用的可见控件。每一步均需你批准，不会自动转入其他应用。";
        new AlertDialog.Builder(this).setTitle(read?"开始跨应用任务？":"打开应用？")
                .setMessage(message).setNegativeButton("取消",null)
                .setPositiveButton(read?"打开并预览":"打开",(d,w) -> launch(plan,null,app)).show();
    }

    private void model() {
        String prompt=goal.getText().toString().trim();
        try { Safety.requireSafeCommand(prompt); }
        catch (IllegalArgumentException bad) { show("请先输入不含敏感信息的简短任务，最多 120 字。"); return; }
        if (target==null) { show("请先选择目标。"); pickTarget(); return; }
        if (TaskService.current()==null) { explainAccess(); return; }
        Targets.Target app=target;
        ScrollView holder=new ScrollView(this);
        LinearLayout form=ui.stack(false);
        form.setPadding(ui.dp(18),ui.dp(12),ui.dp(18),ui.dp(12));
        holder.addView(form);
        ui.line(form,app.title()+"\n"+prompt,15,INK,true,0);
        ui.line(form,"输入可信的 Chat Completions 兼容服务。密钥仅用于本次任务，不保存。使用服务可能产生费用。",14,GRAY,false,8);
        EditText url=ui.add(form,ui.field("https://服务商地址/v1"),12);
        url.setSingleLine();
        url.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        EditText name=ui.add(form,ui.field("模型标识"),8);
        name.setSingleLine();
        EditText key=ui.add(form,ui.field("API 密钥（仅本次）"),8);
        key.setSingleLine();
        key.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
        key.setSaveEnabled(false);
        ui.line(form,"每轮预览后才会发送目标、已执行的动作类型和可见短标签（不发截图或输入框内容）。请手动检查并停止含有隐私的任务。最多 12 轮。",14,GRAY,false,10);
        AlertDialog dialog=new AlertDialog.Builder(this).setTitle("配置本次模型任务")
                .setView(holder).setNegativeButton("取消",null).setPositiveButton("打开并预览",null).create();
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.setOnDismissListener(d -> key.setText(""));
        dialog.show();
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
        dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            try {
                ModelConfig config=new ModelConfig(url.getText().toString().trim(),name.getText().toString().trim(),
                        key.getText().toString(),prompt);
                dialog.dismiss();
                launch(null,config,app);
            } catch (IllegalArgumentException invalid) { show(invalid.getMessage()); }
        });
    }

    private void launch(Commands.Plan plan, ModelConfig config, Targets.Target app) {
        TaskService service=TaskService.current();
        Intent launch=getPackageManager().getLaunchIntentForPackage(app.pkg);
        if (launch==null || launch.getComponent()==null || !app.pkg.equals(launch.getComponent().getPackageName())) {
            show("目标已不可用。");
            return;
        }
        try {
            boolean read=config!=null || !plan.steps.isEmpty();
            if (read) {
                if (service==null) { show("服务未连接。"); return; }
                service.start(plan,config,app.pkg,app.name);
            }
            startActivity(launch);
            state.setText("已请求打开 "+app.name);
            activity.setText(read?"切换应用会停止任务。":"未读取该应用内容。");
            seenStatus="";
        } catch (IllegalArgumentException | ActivityNotFoundException | SecurityException failed) {
            if (service!=null) service.cancel("未能打开目标应用");
            show("请检查应用及服务是否可用。");
        }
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

    private void speech() { speech(false); }

    private void speech(boolean automatic) {
        if (pendingPlan!=null || signingIn || !planner.isEnabled() || !resumed || !hasWindowFocus()) {
            show("请先完成当前操作。"); return;
        }
        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE,Locale.getDefault().toLanguageTag())
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true)
                .putExtra(RecognizerIntent.EXTRA_PROMPT,automatic?"说出计算或 Pocket Lab 任务，识别后自动执行":"说出任务，识别后仍需你确认");
        try {
            startActivityForResult(intent,voice.begin(automatic,plannerVersion,android.os.SystemClock.elapsedRealtime()));
        } catch (ActivityNotFoundException | SecurityException | IllegalStateException unavailable) {
            voice.cancel();
            show("未找到可用的系统语音识别服务，请用文字输入。");
        }
    }

    @Override protected void onActivityResult(int code,int result,Intent data) {
        super.onActivityResult(code,result,data);
        if (!voice.waitingFor(code)) return;
        if (result!=RESULT_OK || data==null) { voice.cancel(); return; }
        String transcript=null;
        try {
            ArrayList<String> choices=data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
            if (choices!=null && !choices.isEmpty()) transcript=choices.get(0);
        } catch (RuntimeException invalid) {
            voice.cancel(); report("未执行","语音结果格式无效。"); return;
        }
        if (!voice.receive(code,transcript,android.os.SystemClock.elapsedRealtime())) {
            report("未执行","语音为空、过长或已过期。请重新说出目标。"); return;
        }
        settingTranscript=true;
        try { goal.setText(transcript); }
        finally { settingTranscript=false; }
        if (voice.awaitingFocus()) handler.post(this::dispatchVoice);
        else if (transcript.length()>120) report("仅填入文字","自动任务最多 120 字。");
    }

    private boolean settingTranscript;

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) dispatchVoice();
        else if (voice.awaitingFocus() && resumed) voice.cancel();
    }

    private void dispatchVoice() {
        if (!voice.awaitingFocus() || isDestroyed() || isFinishing()) return;
        if (voice.consume(resumed,hasWindowFocus(),goal.getText().toString(),plannerVersion,
                android.os.SystemClock.elapsedRealtime())) autoRun();
    }

    private void preview() {
        getSystemService(InputMethodManager.class).hideSoftInputFromWindow(goal.getWindowToken(),0);
        body.requestFocus();
        String task = goal.getText().toString().trim();
        try {
            WorkspacePlan local=WorkspacePlan.parse(task);
            if (local!=null) {
                if (target!=null) throw new IllegalArgumentException("本机计划需先点「更换应用」并清除目标。");
                workspace.preview(local,status -> {
                    state.setText(status);
                    activity.setText("本机笔记和待办可在「手记」查看。");
                });
                return;
            }
            Handoff nativeAction = Handoff.parse(task);
            if (nativeAction != null) {
                if (target!=null) throw new IllegalArgumentException("系统交接需先点「更换应用」并清除目标。");
                handoff(nativeAction);
                return;
            }
            Commands.Plan plan = Commands.parse(task);
            if (!plan.isMath() || !plan.open.isEmpty() || target!=null) {
                external(plan);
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
        AlertDialog notes=new AlertDialog.Builder(this)
                .setTitle("本地手记")
                .setView(edit)
                .setNegativeButton("取消",null)
                .setPositiveButton("保存",(d,w) -> {
                    getPreferences(MODE_PRIVATE).edit().putString("note",edit.getText().toString()).apply();
                    show("手记已保存在本机");
                }).create();
        notes.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        notes.show();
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
