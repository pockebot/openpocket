package ai.openpocket.standalone;

import static ai.openpocket.standalone.Ui.*;

import android.accessibilityservice.AccessibilityService;
import android.app.KeyguardManager;
import android.content.Intent;
import android.graphics.PixelFormat;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityWindowInfo;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.util.ArrayList;
import java.util.List;

/**
 * Main-looper-only session. Idle service events never request a window or a node.
 * A proposal is bound to a target, window and exact observation. No coordinate fallback.
 */
public final class TaskService extends AccessibilityService {
    private static TaskService connected;
    private static String lastStatus = "";
    private final Handler main = new Handler(Looper.getMainLooper());
    private Session session;
    private LinearLayout panel;
    private Button accept, stop, next;
    private TextView description;
    private ScrollView details;
    private WindowManager.LayoutParams position;

    static TaskService current() { return connected; }
    static String lastStatus() { return lastStatus; }

    enum Source {
        LOCAL("本机规则"), CHATGPT("ChatGPT 套餐"), API("兼容 API");
        final String label;
        Source(String label) { this.label=label; }
    }

    static final class Session {
        final Commands.Plan plan;
        final ModelConfig model;
        final List<String> executed=new ArrayList<>();
        final String target;
        final String label;
        final long started;
        long lastInput;
        ApprovalGate review;
        long deadline() { return ApprovalGate.deadline(started,lastInput); }
        int index;
        boolean entered;
        Screen proposal;
        Screen.Item proposedItem;
        int proposedWindow;
        ModelClient pending;
        Commands.Step step;
        final GoalPlan automatic;
        final Source source;
        private int verified;
        int initialWindow=-1;
        Session(Commands.Plan plan,ModelConfig model,String target,String label,
                GoalPlan automatic,Source source,long started) {
            if ((automatic==null)!=(source==null)) throw new IllegalArgumentException("任务来源无效。");
            this.plan=plan;
            this.model=model;
            this.target=target;
            this.label=label;
            this.automatic=automatic;
            this.source=source;
            this.started=started;
            this.lastInput=started;
        }

        // A successful dispatch is not evidence of its effect. A second read
        // before the next action must still match, but never counts twice.
        boolean verifyReadback(Screen screen) {
            if (automatic==null || (index!=verified && index!=verified+1)
                    || !AutoCheck.verifyPrefix(screen,automatic,index)) return false;
            verified=index;
            return true;
        }

        String status(String reason) {
            String summary=reason+"  ·  已执行 "+index+" 步";
            if (source==null) return summary;
            return summary+"  ·  已验证 "+verified+" 步  ·  来源："+source.label;
        }
    }

    @Override protected void onServiceConnected() {
        super.onServiceConnected();
        connected=this;
    }
    @Override public void onInterrupt() { cancel("无障碍服务已中断"); }
    @Override public boolean onUnbind(Intent intent) {
        cancel("服务已关闭");
        if (connected==this) connected=null;
        return super.onUnbind(intent);
    }
    @Override public void onDestroy() {
        cancel("服务已关闭");
        if (connected==this) connected=null;
        super.onDestroy();
    }
    @Override public void onAccessibilityEvent(AccessibilityEvent event) {
        Session s=session;
        if (s==null || !s.entered || event.getEventType()!=AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return;
        if (event.getPackageName()!=null && !s.target.contentEquals(event.getPackageName())
                && !getPackageName().contentEquals(event.getPackageName())) {
            end("离开目标应用，已停止");
        }
    }

    void startAuto(GoalPlan goal,String pkg,String label,Source source) {
        if (goal==null || (goal.math ? !"com.google.android.calculator".equals(pkg)
                : !pkg.equals(getPackageName()+".lab") || !pkg.equals(goal.plan.open)
                || getPackageManager().checkSignatures(getPackageName(),pkg)
                    !=android.content.pm.PackageManager.SIGNATURE_MATCH)) {
            throw new IllegalArgumentException("自动模式仅支持 Google 计算器和同签名 Pocket Lab。");
        }
        start(goal.plan,null,pkg,label,goal,source);
    }

    void start(Commands.Plan plan, ModelConfig model, String pkg, String name) {
        start(plan,model,pkg,name,null,null);
    }

    private void start(Commands.Plan plan,ModelConfig model,String pkg,String name,
                       GoalPlan automatic,Source source) {
        if (connected!=this || session!=null) throw new IllegalArgumentException("服务不可用或已有任务。");
        if (Safety.blockedPackage(pkg) || getPackageName().equals(pkg) || Safety.sensitive(name)
                || (plan!=null && plan.isMath() && !Safety.calculator(pkg))
                || (model==null)==(plan==null) || (plan!=null && plan.steps.isEmpty())) {
            throw new IllegalArgumentException("不支持该目标或任务。");
        }
        main.removeCallbacksAndMessages(null);
        hide();
        session=new Session(plan,model,pkg,name,automatic,source,SystemClock.elapsedRealtime());
        try {
            showPanel();
            if (automatic!=null) {
                accept.setVisibility(View.GONE);
                next.setVisibility(View.GONE);
            }
            update("等待 " + name + " 进入前台…");
            main.postDelayed(this::enter,450);
            main.postDelayed(this::watch,1000);
        } catch (RuntimeException e) {
            cancel("无法显示审批栏");
            throw new IllegalArgumentException("无法显示审批栏，未启动任务。");
        }
    }

    private boolean unlocked() {
        return getSystemService(PowerManager.class).isInteractive()
                && !getSystemService(KeyguardManager.class).isKeyguardLocked();
    }

    private void watch() {
        Session s=session;
        if (s==null) return;
        long now=SystemClock.elapsedRealtime();
        if (ApprovalGate.expired(s.deadline(),now) || !unlocked()
                || panel==null || !panel.isShown()) {
            end("超时、锁屏或审批栏不可见");
            return;
        }
        if (s.entered && targetRoot(s)==null) {
            end("目标不在前台，已停止");
            return;
        }
        main.postDelayed(this::watch,1000);
    }

    private AccessibilityNodeInfo targetRoot(Session s) {
        if (!unlocked()) return null;
        try {
            List<AccessibilityWindowInfo> windows=getWindows();
            for (AccessibilityWindowInfo window:windows) {
                if (!window.isFocused()) continue;
                if (window.getType()!=AccessibilityWindowInfo.TYPE_APPLICATION || !window.isActive()
                        || window.isInPictureInPictureMode()) return null;
                AccessibilityNodeInfo root=window.getRoot();
                if (root==null || root.getPackageName()==null || !s.target.contentEquals(root.getPackageName())) return null;
                return root;
            }
        } catch (RuntimeException unreadable) {
            return null;
        }
        return null;
    }

    private void enter() {
        Session s=session;
        if (s==null) return;
        if (targetRoot(s)==null) {
            if (SystemClock.elapsedRealtime()-s.started>20000) end("未进入指定应用，已停止");
            else main.postDelayed(this::enter,450);
            return;
        }
        s.entered=true;
        main.postDelayed(this::propose,500);
    }

    private Frame observe(Session s) {
        AccessibilityNodeInfo root=targetRoot(s);
        if (root==null) throw new IllegalArgumentException("目标不在前台，已停止。");
        return new Frame(s.target,root,s.plan!=null && s.plan.isMath());
    }

    private void propose() {
        Session s=session;
        if (s==null) return;
        try {
            Screen screen=observe(s).screen;
            if (s.automatic!=null) {
                if (s.initialWindow<0) s.initialWindow=screen.windowId;
                if (!sameAutoContext(s,screen)) { end("应用或读数已变化，自动任务已停止"); return; }
                if (s.index==s.plan.steps.size()) {
                    end("自动执行完成 · 结果已核对："+s.automatic.result);
                    return;
                }
            }
            if (s.model!=null) {
                if (s.index>=ModelConfig.MAX_TURNS) {
                    end("达到模型步骤上限，请手动检查");
                    return;
                }
                s.pending=new ModelClient(s.model,screen,s.executed);
                s.proposal=screen;
                description.setText("发送以下内容给 " + s.model.endpoint.getHost() + "？\n"
                        + "请滚动核对，含敏感内容请停止。\n" + s.pending.payload);
                arm(s,screen,"发送");
                return;
            }
            if (s.index==s.plan.steps.size()) {
                if (s.plan.isMath()) {
                    if (!screen.hasResult(s.plan.result)) end("未在结果栏核对到预期数值，请手动检查");
                    else end("结果已核对：" + s.plan.result);
                } else end("步骤已执行，请核对实际效果");
                return;
            }
            if (s.plan.isMath() && s.index==0 && !screen.cleanCalculator()) {
                throw new IllegalArgumentException("请先手动清空当前算式，保留历史记录，再重试。");
            }
            Commands.Step step=s.plan.steps.get(s.index);
            Screen.Item item=screen.resolve(step,s.plan.isMath());
            offer(s,screen,step,item);
        } catch (IllegalArgumentException unsafe) {
            // An arbitrary framework exception can include observed text.
            end(s.automatic==null?unsafe.getMessage():"当前画面或控件不符合任务要求，自动任务已停止");
        }
        catch (RuntimeException changed) { end("无法确认当前页面，已停止"); }
    }

    private boolean sameAutoContext(Session s,Screen screen) {
        if (s.initialWindow!=screen.windowId || !active(s)) return false;
        if (s.index>0) return s.verifyReadback(screen);
        if (s.automatic.math) {
            if (!screen.cleanCalculator()) return false;
            for (Screen.Item item:screen.items)
                if (item.identity.startsWith(s.target+":id/formula:") && item.text.isEmpty()) return true;
            return false;
        }
        return screen.items.stream().anyMatch(i -> !i.clickable && !i.editable && i.text.equals("Ready"));
    }

    private void askModel(Session s) {
        ModelClient turn=s.pending;
        long confirmed=SystemClock.elapsedRealtime();
        if (ApprovalGate.expired(s.deadline(),confirmed)) { end("审批已过期"); return; }
        update("正在向 " + s.model.endpoint.getHost()+" 请求下一步…");
        s.lastInput=confirmed;
        long deadline=s.deadline();
        new Thread(() -> {
            try {
                Suggestion reply=turn.request(deadline);
                main.post(() -> {
                    if (session!=s || s.pending!=turn) return;
                    s.pending=null;
                    try {
                        if (!s.proposal.sameFrame(observe(s).screen)) {
                            end("等待模型时界面已改变，停止执行");
                            return;
                        }
                        if (reply.answer!=null) {
                            end("模型已结束，请手动核对");
                            description.setText("模型回复（未核实）：" + reply.answer);
                            return;
                        }
                        offer(s,s.proposal,reply.step,reply.item);
                    } catch (RuntimeException changed) { end("无法在当前界面安全执行建议"); }
                });
            } catch (Exception invalid) {
                main.post(() -> {
                    if (session==s && s.pending==turn) end("模型连接失败或建议无效，未重试");
                });
            }
        },"OpenPocket-model").start();
    }

    private void offer(Session s, Screen screen, Commands.Step step, Screen.Item item) {
        String details=step.title();
        if (step.kind==Commands.Kind.TYPE) {
            if (!item.editable || !item.text.isEmpty() || (item.description.isEmpty() && !item.focused)) {
                throw new IllegalArgumentException("只填写明确、空白的普通文本框，已有内容不会覆盖。");
            }
            details=details+" → " + (item.description.isEmpty()?"当前焦点输入框":"「"+item.description+"」");
        }
        s.proposal=screen;
        s.proposedItem=item;
        s.proposedWindow=screen.windowId;
        s.step=step;
        int count=s.plan==null?ModelConfig.MAX_TURNS:s.plan.steps.size();
        if (s.automatic!=null) {
            if (!s.automatic.allows(step,s.index)) { end("步骤超出本次任务"); return; }
            update("自动执行 · "+s.label+"  "+(s.index+1)+"/"+count+"\n"+details);
            int cursor=s.index;
            main.postDelayed(() -> performAutomatic(s,cursor),cursor==0?1400:410);
            return;
        }
        description.setText(s.label+"  ·  "+(s.index+1)+"/"+count+"\n"+details);
        arm(s,screen,"批准");
    }

    private void performAutomatic(Session s,int cursor) {
        if (session!=s || s.automatic==null || s.index!=cursor || !active(s)) return;
        try {
            Frame current=observe(s);
            if (!sameAutoContext(s,current.screen) || s.proposal==null || !s.proposal.sameFrame(current.screen)
                    || !s.automatic.allows(s.step,cursor)) {
                end("操作前画面已变化，已停止"); return;
            }
            Screen.Item item=current.screen.resolve(s.step,s.automatic.math);
            if (!item.sameAs(s.proposedItem) || !active(s)) { end("目标控件已变动"); return; }
            if (!current.perform(s.step,item)) { end("目标拒绝本步，不会重试"); return; }
            s.index++;
            s.proposal=null;
            s.lastInput=SystemClock.elapsedRealtime();
            update("自动执行 · 已执行 "+s.index+" 步，正在读取实际结果…");
            main.postDelayed(() -> {
                if (session==s && active(s)) afterAction();
            },s.index==s.plan.steps.size()?1050:670);
        } catch (RuntimeException failure) { end("自动操作被中断，未重试"); }
    }

    private void arm(Session s,Screen screen,String title) {
        s.review=new ApprovalGate();
        accept.setText(title);
        details.scrollTo(0,0);
        // Wait for the new text's first layout before deciding whether any pages are hidden.
        details.post(() -> {
            if (s==session && s.proposal==screen && s.review!=null) refreshReview();
        });
    }

    private void refreshReview() {
        Session s=session;
        if (s==null || s.review==null) return;
        ApprovalGate gate=s.review;
        boolean more=details.canScrollVertically(1);
        gate.pageChanged(more,SystemClock.elapsedRealtime());
        accept.setEnabled(false);
        accept.setAlpha(.5f);
        next.setEnabled(more);
        next.setAlpha(more?1f:.45f);
        if (more) return;
        main.postDelayed(() -> {
            if (s==session && gate==s.review
                    && gate.allows(details.canScrollVertically(1),s.deadline(),SystemClock.elapsedRealtime())) {
                accept.setEnabled(true);
                accept.setAlpha(1f);
            }
        },ApprovalGate.REVIEW_MS);
    }

    private boolean active(Session s) {
        if (s!=session) return false;
        if (ApprovalGate.expired(s.deadline(),SystemClock.elapsedRealtime()) || !unlocked()
                || panel==null || !panel.isShown()) {
            end("超时、锁屏或审批栏不可见");
            return false;
        }
        return true;
    }

    private void approve() {
        Session s=session;
        if (s==null || s.proposal==null || s.review==null || !active(s) || !accept.isEnabled()
                || !s.review.allows(details.canScrollVertically(1),s.deadline(),SystemClock.elapsedRealtime())) return;
        update("正在核对并执行…");
        try {
            Frame frame=observe(s);
            if (!s.proposal.sameFrame(frame.screen)) {
                end("预览后页面有变，未执行该步");
                return;
            }
            // Window collection can block: do not authorize an action using a pre-observation timestamp.
            if (!active(s)) return;
            if (s.pending!=null) {
                askModel(s);
                return;
            }
            Screen.Item item=frame.screen.byId(s.proposedItem.id);
            if (ApprovalGate.expired(s.deadline(),SystemClock.elapsedRealtime())) { end("审批已过期"); return; }
            if (!frame.perform(s.step,item)) {
                end("控件拒绝操作，未重试");
                return;
            }
            s.lastInput=SystemClock.elapsedRealtime();
            s.index++;
            s.executed.add(s.step.kind.name());
            s.proposal=null;
            update("已执行 " + s.index + " 步，正在核对…");
            main.postDelayed(this::afterAction,650);
        } catch (IllegalArgumentException unsafe) { end(unsafe.getMessage()); }
        catch (RuntimeException changed) { end("无法确认执行状态，请手动核对"); }
    }

    private void afterAction() {
        Session s=session;
        if (s==null) return;
        try {
            if (s.step.kind==Commands.Kind.TYPE) {
                Screen latest=observe(s).screen;
                Screen.Item current=latest.byId(s.proposedItem.id);
                if (s.proposedWindow!=latest.windowId || !current.identity.equals(s.proposedItem.identity)
                        || !current.editable || !current.text.equals(s.step.value)) {
                    end("无法确认文字已填写，未重试");
                    return;
                }
            }
            propose();
        } catch (RuntimeException changed) { end("无法核对更新后的界面，已停止"); }
    }

    void cancel(String reason) {
        if (session!=null && session.pending!=null) session.pending.cancel();
        if (session!=null) lastStatus=session.status(reason);
        session=null;
        main.removeCallbacksAndMessages(null);
        hide();
    }

    private void end(String reason) {
        if (session==null) return;
        if (session.pending!=null) session.pending.cancel();
        lastStatus=session.status(reason);
        session=null;
        main.removeCallbacksAndMessages(null);
        update(lastStatus);
        accept.setVisibility(View.GONE);
        stop.setText("关闭");
        main.postDelayed(this::hide,9000);
    }

    private void update(String text) {
        if (session!=null) session.review=null;
        next.setEnabled(false);
        next.setAlpha(.45f);
        details.scrollTo(0,0);
        description.setText(text);
        accept.setText("等待");
        accept.setEnabled(false);
        accept.setAlpha(.5f);
    }

    private void showPanel() {
        Ui ui=new Ui(this);
        panel=ui.stack(false);
        panel.setPadding(ui.dp(14),ui.dp(10),ui.dp(14),ui.dp(10));
        panel.setOnApplyWindowInsetsListener((v,insets) -> {
            android.graphics.Insets space=insets.getInsets(android.view.WindowInsets.Type.systemBars()
                    | android.view.WindowInsets.Type.displayCutout());
            v.setPadding(ui.dp(14)+space.left,ui.dp(10)+space.top,ui.dp(14)+space.right,ui.dp(10)+space.bottom);
            return insets;
        });
        panel.setBackground(ui.shape(INK,18));
        details=ui.add(panel,new ScrollView(this) {
            @Override protected void onMeasure(int width,int height) {
                int limit=getResources().getDisplayMetrics().heightPixels/3;
                super.onMeasure(width,MeasureSpec.makeMeasureSpec(limit,MeasureSpec.AT_MOST));
            }
        },0);
        description=ui.label("",15,WHITE,true);
        details.addView(description);
        details.setScrollbarFadingEnabled(false);
        details.setOnScrollChangeListener((v,x,y,oldX,oldY) -> refreshReview());
        details.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob) -> refreshReview());
        description.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        LinearLayout row=ui.add(panel,ui.stack(true),6);
        stop=ui.button("停止",WHITE,RED,() -> cancel("手动停止"));
        ui.flex(row,stop,1);
        ui.flex(row,ui.button("换边",INK,WHITE,() -> {
            position.gravity=position.gravity==Gravity.BOTTOM?Gravity.TOP:Gravity.BOTTOM;
            try { getSystemService(WindowManager.class).updateViewLayout(panel,position); }
            catch (RuntimeException lost) { cancel("审批栏不可用"); }
        }),1);
        // Fixed, separate hit targets: releasing a page turn can never approve or send.
        next=ui.button("下页",INK,WHITE,() -> details.pageScroll(View.FOCUS_DOWN));
        ui.flex(row,next,1);
        accept=ui.button("批准",PEACH,ORANGE,this::approve);
        ui.flex(row,accept,1);
        position=new WindowManager.LayoutParams(-1,-2,WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                | WindowManager.LayoutParams.FLAG_SECURE,PixelFormat.TRANSLUCENT);
        position.setTitle("OpenPocket");
        position.gravity=Gravity.BOTTOM;
        getSystemService(WindowManager.class).addView(panel,position);
    }

    private void hide() {
        if (panel!=null) {
            try { getSystemService(WindowManager.class).removeViewImmediate(panel); }
            catch (IllegalArgumentException alreadyRemoved) { /* service unbound */ }
            panel=null;
        }
    }
}
