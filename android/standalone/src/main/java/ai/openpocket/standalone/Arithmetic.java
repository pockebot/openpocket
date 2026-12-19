package ai.openpocket.standalone;

import java.math.BigDecimal;
import java.math.MathContext;
import java.text.Normalizer;

/** Calculator input is parsed, never evaluated as JavaScript or forwarded to a shell. */
final class Arithmetic {
    private final String source;
    private int index;
    private Arithmetic(String source) { this.source = source; }

    static String normalize(String text) {
        String input = Normalizer.normalize(text, Normalizer.Form.NFKC);
        if (input.matches("(?s).*[0-9.]\\s+[0-9.].*")) return "";
        return input
                .replaceFirst("(?i)^(计算一下|算一下|算算|计算|算|calculate|compute)", "")
                .replaceAll("[=？?。！!]+$", "").replaceAll("\\s+", "")
                .replace("加上", "+").replace("减去", "-").replace("乘以", "×").replace("除以", "÷")
                .replace('加', '+').replace('减', '-').replace('乘', '×').replace('除', '÷')
                .replace('*', '×').replace('/', '÷').replace('−','-');
    }
    static boolean accepts(String s) { return s.matches("[-+0-9.()×÷]+"); }

    static String evaluate(String source) {
        if (source.length() >= Commands.MAX_STEPS || !accepts(source)) {
            throw new IllegalArgumentException("请使用 15 个字符以内的四则算式。");
        }
        Arithmetic calc = new Arithmetic(source);
        BigDecimal result = calc.expression();
        if (calc.index != source.length()) throw invalid();
        return result.stripTrailingZeros().toPlainString();
    }
    private boolean take(char c) {
        if (index >= source.length() || source.charAt(index) != c) return false;
        index++;
        return true;
    }
    private BigDecimal expression() {
        BigDecimal n = product();
        while (true) {
            if (take('+')) n = n.add(product());
            else if (take('-')) n = n.subtract(product());
            else return n;
        }
    }
    private BigDecimal product() {
        BigDecimal n = factor();
        while (true) {
            if (take('×')) n = n.multiply(factor());
            else if (take('÷')) {
                BigDecimal d = factor();
                if (d.signum() == 0) throw new IllegalArgumentException("除数不能是 0。");
                n = n.divide(d, MathContext.DECIMAL64);
            } else return n;
        }
    }
    private BigDecimal factor() {
        if (take('-')) return factor().negate();
        if (take('(')) {
            BigDecimal n = expression();
            if (!take(')')) throw invalid();
            return n;
        }
        int start = index;
        while (index < source.length() && Character.isDigit(source.charAt(index))) index++;
        if (take('.')) while (index < source.length() && Character.isDigit(source.charAt(index))) index++;
        String digits = source.substring(start, index);
        if (digits.isEmpty() || ".".equals(digits)) throw invalid();
        return new BigDecimal(digits);
    }
    private static IllegalArgumentException invalid() {
        return new IllegalArgumentException("请检查算式、括号和运算符。");
    }
}
