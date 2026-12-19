package ai.openpocket.standalone;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Pattern;

/** Extra deny checks in addition to the session's explicit package boundary and user confirmation. */
final class Safety {
    private static final Pattern BLOCKED_PACKAGE = Pattern.compile(
        "permissioncontroller|packageinstaller|systemui|bank|wallet|authenticat|password|keychain|"
        + "alipay|paypal|settings|securitycenter|keyguard|com\\.android\\.phone|\\.dialer|\\.launcher"
        + "|com\\.android\\.vending|\\.pay(?:$|\\.)|\\.contacts|\\.messaging|\\.incallui");
    private static final Pattern SENSITIVE = Pattern.compile(
        "密码|口令|验证码|动态码|支付|付款|汇款|转账|授权|允许|许可|登录|登陆|解锁|银行卡|下单|购买|钱包|"
        + "注销|删除|清空数据|卸载|安装|发送|发布|提交|拨打|呼叫|permission|pass(code|word)|"
        + "sign\\s*in|log\\s*in|delete|install|authorize|allow|approve|checkout|purchase|"
        + "\\b(otp|pin|sms|unlock|pay|transfer|send|post|submit|buy|call|erase|reset|cvv|confirm)\\b");
    private static final Pattern PRIVATE = Pattern.compile(
        "(?:[0-9][ -]?){6,}|[\\w.+-]+@[\\w.-]+\\.[a-z]+|(?:sk-|bearer )[a-z0-9_-]{5,}|"
        + "[\\u202a-\\u202e\\u2066-\\u2069\\u200b-\\u200f]");
    static String normalized(String s) {
        return Normalizer.normalize(s, Normalizer.Form.NFKC).trim().toLowerCase(Locale.ROOT);
    }
    static boolean blockedPackage(String pkg) {
        return pkg == null || pkg.isEmpty() || BLOCKED_PACKAGE.matcher(normalized(pkg)).find();
    }
    static boolean calculator(String pkg) {
        return pkg.equals("com.google.android.calculator") || pkg.equals("com.android.calculator2")
                || pkg.equals("com.android.calculator") || pkg.equals("com.sec.android.app.popupcalculator")
                || pkg.equals("com.miui.calculator") || pkg.equals("com.huawei.calculator");
    }
    static boolean sensitive(String s) {
        String clean = normalized(s);
        return SENSITIVE.matcher(clean).find() || PRIVATE.matcher(clean).find();
    }
    static void requireSafeCommand(String text) {
        if (text.isEmpty() || text.length() > 120 || sensitive(text) || text.indexOf('\n') >= 0) {
            throw new IllegalArgumentException("指令为空、过长或可能涉及敏感操作。请改为手动处理。");
        }
    }
}
