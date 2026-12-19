package ai.openpocket.standalone;

import android.graphics.Rect;
import android.os.Bundle;
import android.text.InputType;
import android.view.accessibility.AccessibilityNodeInfo;

import java.util.ArrayList;
import java.util.List;

/** Ephemeral bindings to the current target window. Never store these across a user decision. */
final class Frame {
    final Screen screen;
    private final String target;
    private final boolean calculator;
    private final List<AccessibilityNodeInfo> bindings = new ArrayList<>();
    private int visited;

    Frame(String target, AccessibilityNodeInfo root, boolean math) {
        this.target = target;
        calculator = math && Safety.calculator(target);
        screen = new Screen(root.getWindowId());
        collect(root,0);
        if (screen.items.isEmpty()) throw new IllegalArgumentException("未发现可读取的可见控件。");
    }

    private static String value(CharSequence text) { return text==null?"":text.toString().trim(); }

    private void collect(AccessibilityNodeInfo n,int depth) {
        if (++visited>180 || depth>22 || n.getChildCount()>90) {
            throw new IllegalArgumentException("页面过于复杂，已停止。");
        }
        if (!target.contentEquals(value(n.getPackageName())) || n.getWindowId()!=screen.windowId) {
            throw new IllegalArgumentException("组件超出目标应用范围。");
        }
        // Pixel's default keypad contains a history subtree even when the user
        // has not opened history. Prune it before reading labels or children.
        String resource = value(n.getViewIdResourceName());
        if (Safety.calculator(target) && resource.startsWith(target+":id/history")) return;
        if (n.isVisibleToUser()) {
            int type = n.getInputType();
            int cls = type & InputType.TYPE_MASK_CLASS;
            int variation = type & InputType.TYPE_MASK_VARIATION;
            if (n.isPassword() || (cls==InputType.TYPE_CLASS_TEXT
                    && (variation==InputType.TYPE_TEXT_VARIATION_PASSWORD
                    || variation==InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
                    || variation==InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD))
                    || (cls==InputType.TYPE_CLASS_NUMBER && variation==InputType.TYPE_NUMBER_VARIATION_PASSWORD)
                    || (android.os.Build.VERSION.SDK_INT>=34 && n.isAccessibilityDataSensitive())) {
                throw new IllegalArgumentException("页面含有受保护的控件，已停止。");
            }
            boolean display=Screen.formulaDisplay(calculator,target,resource,value(n.getClassName()));
            String text = n.isEditable() && n.getText()!=null ? n.getText().toString() : value(n.getText());
            String desc = value(n.getContentDescription());
            String hint = value(n.getHintText());
            if (calculator && !n.isEditable() && n.isClickable() && n.getChildCount()==0
                    && value(n.getViewIdResourceName()).equals(target+":id/del")
                    && text.isEmpty() && hint.isEmpty() && desc.matches("(?i)delete|删除")) return;
            if (text.length()>240 || desc.length()>240 || hint.length()>240
                    || Safety.sensitive(text) || Safety.sensitive(desc) || Safety.sensitive(hint)) {
                throw new IllegalArgumentException("界面可能包含私密信息或高风险操作，已停止。");
            }
            if (n.isEditable() && n.isShowingHintText()) text="";
            if (desc.isEmpty() && n.isEditable()) desc=hint;
            boolean editable = !display && n.isEnabled() && n.isEditable() && cls==InputType.TYPE_CLASS_TEXT
                    && (variation==InputType.TYPE_TEXT_VARIATION_NORMAL
                        || variation==InputType.TYPE_TEXT_VARIATION_SHORT_MESSAGE
                        || variation==InputType.TYPE_TEXT_VARIATION_LONG_MESSAGE);
            boolean click = !display && n.isClickable() && n.isEnabled() && !n.isEditable();
            boolean scroll = !display && n.isScrollable() && n.isEnabled();
            // Never include disabled or unsupported input values in the model's label set.
            if (n.isEditable() && !editable && !display) throw new IllegalArgumentException("不支持此输入框类型，已停止。");
            if (!text.isEmpty() || !desc.isEmpty() || editable || scroll) {
                if (screen.items.size()>=Screen.MAX_ITEMS) throw new IllegalArgumentException("页面控件过多，已停止。");
                Rect rect = new Rect();
                n.getBoundsInScreen(rect);
                String identity = value(n.getViewIdResourceName()) + ":" + n.getClassName() + ":" + rect.toShortString();
                String id = "e" + (bindings.size()+1);
                screen.items.add(new Screen.Item(id,text,desc,identity,editable,n.isFocused(),click,scroll));
                bindings.add(n);
            }
        }
        for (int i=0; i<n.getChildCount(); i++) {
            AccessibilityNodeInfo child = n.getChild(i);
            if (child==null) throw new IllegalArgumentException("读取界面时发生变化，请重试。");
            collect(child,depth+1);
        }
    }

    boolean perform(Commands.Step step, Screen.Item item) {
        AccessibilityNodeInfo n=bindings.get(screen.items.indexOf(item));
        if (!n.isVisibleToUser() || n.isPassword() || !target.contentEquals(value(n.getPackageName()))) return false;
        switch (step.kind) {
            case TAP:
                return item.clickable && n.performAction(AccessibilityNodeInfo.ACTION_CLICK);
            case TYPE:
                if (!item.editable || !item.text.isEmpty()) return false;
                Bundle extras = new Bundle();
                extras.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,step.value);
                return n.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT,extras);
            case SCROLL_DOWN:
                return item.scrollable && n.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);
            case SCROLL_UP:
                return item.scrollable && n.performAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD);
            case CHECK: return true;
            default: return false;
        }
    }
}
