package ai.openpocket.standalone;

import java.util.ArrayList;
import java.util.List;

/** One bounded observation; element identifiers are valid for this exact frame only. */
final class Screen {
    static final int MAX_ITEMS = 64;
    static final class Item {
        final String id, text, description, identity;
        final boolean editable, focused, clickable, scrollable;
        Item(String id, String text, String description, String identity,
             boolean editable, boolean focused, boolean clickable, boolean scrollable) {
            this.id=id;
            this.text=text;
            this.description=description;
            this.identity=identity;
            this.editable=editable;
            this.focused=focused;
            this.clickable=clickable;
            this.scrollable=scrollable;
        }
        String label() { return text.isEmpty() ? description : text; }
        boolean matches(String target, boolean math) {
            return same(text,target,math) || same(description,target,math);
        }
        boolean sameAs(Item that) {
            return id.equals(that.id) && identity.equals(that.identity) && text.equals(that.text)
                    && description.equals(that.description) && editable==that.editable
                    && focused==that.focused && clickable==that.clickable && scrollable==that.scrollable;
        }
    }

    final List<Item> items = new ArrayList<>();
    final int windowId;

    Screen(int id) { windowId=id; }

    // Google Calculator exposes keypad-driven displays as editable even
    // with a non-text input type. Only a local arithmetic plan may
    // observe it; never offer it for ACTION_SET_TEXT, scrolling or tapping.
    static boolean formulaDisplay(boolean math, String pkg, String resource, String widget) {
        if (!math || !"com.google.android.calculator".equals(pkg)) return false;
        if ((pkg+":id/formula").equals(resource)) return "android.widget.EditText".equals(widget);
        return ((pkg+":id/result_preview").equals(resource) || (pkg+":id/result_final").equals(resource))
                && "android.widget.TextView".equals(widget);
    }

    boolean sameFrame(Screen other) {
        if (windowId != other.windowId || items.size()!=other.items.size()) return false;
        for (int i=0; i<items.size(); i++) if (!items.get(i).sameAs(other.items.get(i))) return false;
        return true;
    }

    Item byId(String id) {
        for (Item item:items) if (item.id.equals(id)) return item;
        throw new IllegalArgumentException("步骤指向了未知的控件。");
    }

    Item resolve(Commands.Step step, boolean math) {
        Item found=null;
        if (step.kind==Commands.Kind.TYPE) {
            for (Item item:items) {
                if (!item.editable || !item.focused) continue;
                if (found!=null) throw new IllegalArgumentException("存在多个焦点，请先手动选择输入框。");
                found=item;
            }
            if (found!=null) return found;
        }
        for (Item item:items) {
            switch (step.kind) {
                case TYPE:
                    if (!item.editable) continue;
                    break;
                case TAP:
                    if (!item.clickable || !item.matches(step.value,math)) continue;
                    break;
                case CHECK:
                    if (item.matches(step.value,false)) return item;
                    continue;
                case SCROLL_DOWN:
                case SCROLL_UP:
                    if (!item.scrollable) continue;
                    break;
                default: throw new IllegalArgumentException("不支持该动作。");
            }
            if (found!=null) throw new IllegalArgumentException("存在多个候选控件，请先手动聚焦或缩小范围。");
            found = item;
        }
        if (found==null) throw new IllegalArgumentException("未匹配到可用控件。请检查页面及控件名称。");
        return found;
    }

    boolean cleanCalculator() {
        for (Item item:items) {
            if (item.identity.matches("[^:]+:id/(formula|result|result_final|result_preview|result_view):.*")
                    && !item.text.isEmpty() && !item.text.equals("0")) return false;
            if (!item.clickable && !item.label().isEmpty()
                    && !item.label().equals("0") && item.label().matches(".*[0-9].*")) return false;
        }
        return true;
    }

    boolean hasResult(String result) {
        for (Item item:items) {
            if (item.clickable || item.editable
                    || !item.identity.matches("(?i)[^:]+:id/(result|result_final|result_view):.*")) continue;
            String t=Arithmetic.narrow(item.label()).trim().replace('−','-');
            if (t.equals(result) || t.equals("="+result) || t.equals("= "+result)) return true;
        }
        return false;
    }

    private static boolean same(String raw, String target, boolean math) {
        if (raw.isEmpty()) return false;
        String s = math ? Arithmetic.narrow(raw).trim().toLowerCase(java.util.Locale.ROOT) : Safety.normalized(raw);
        if (s.equals(math?target:Safety.normalized(target))) return true;
        if (math) switch (target) {
            case "×": return s.matches("[*x]|multiply|times|乘|乘以");
            case "÷": return s.matches("/|divide|除|除以");
            case "+": return s.matches("add|plus|加|加号");
            case "-": return s.matches("−|subtract|minus|减|减号");
            case "=": return s.matches("equals?|等于|等号");
            case ".": return s.matches("decimal point|point|小数点");
            case "(": return s.matches("left parenthesis|左括号|\\(\\)");
            case ")": return s.matches("right parenthesis|右括号|\\(\\)");
        }
        return false;
    }
}
