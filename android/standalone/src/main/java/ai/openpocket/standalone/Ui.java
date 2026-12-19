package ai.openpocket.standalone;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

final class Ui {
    static final int INK = 0xff1b2937, GRAY = 0xff586878, PAPER = 0xfffaf8f4, LINE = 0xffe7e5df;
    static final int WHITE = 0xffffffff, PEACH = 0xffffe9cc, ORANGE = 0xffa24600;
    static final int TEAL = 0xff006755, PALE = 0xffe4f6ef, RED = 0xffaa2d26;
    private final Context context;
    Ui(Context context) { this.context = context; }
    int dp(float n) { return Math.round(n * context.getResources().getDisplayMetrics().density); }
    GradientDrawable shape(int color, int round) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setCornerRadius(dp(round));
        drawable.setColor(color);
        return drawable;
    }
    LinearLayout stack(boolean horizontal) {
        LinearLayout layout = new LinearLayout(context);
        layout.setOrientation(horizontal ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        if (horizontal) layout.setGravity(Gravity.CENTER_VERTICAL);
        return layout;
    }
    LinearLayout card(LinearLayout root, int color) {
        LinearLayout card = stack(false);
        card.setPadding(dp(17), dp(16), dp(17), dp(16));
        card.setBackground(shape(color, 22));
        add(root,card,14);
        return card;
    }
    <T extends View> T add(LinearLayout root, T view, int top) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.topMargin = dp(top);
        root.addView(view, lp);
        return view;
    }
    void flex(LinearLayout row, View view, float weight) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, -2, weight);
        if (row.getChildCount()>0) lp.leftMargin = dp(8);
        row.addView(view,lp);
    }
    TextView label(String t,int size,int color,boolean bold) {
        TextView v = new TextView(context);
        v.setText(t);
        v.setTextSize(size);
        v.setTextColor(color);
        v.setLineSpacing(dp(2),1);
        if (bold) v.setTypeface(Typeface.DEFAULT_BOLD);
        return v;
    }
    TextView line(LinearLayout root, String t,int size,int color,boolean bold,int top) {
        return add(root,label(t,size,color,bold),top);
    }
    Button button(String title,int bg,int text, Runnable action) {
        Button b = new Button(context);
        b.setBackground(new RippleDrawable(ColorStateList.valueOf(0x22000000), shape(bg,14), null));
        b.setPadding(dp(8),dp(9),dp(8),dp(9));
        b.setTextSize(15);
        b.setMinHeight(dp(48));
        b.setMinimumHeight(dp(48));
        b.setAllCaps(false);
        b.setText(title);
        b.setTextColor(text);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setOnClickListener(v -> action.run());
        b.setFilterTouchesWhenObscured(true);
        return b;
    }
    EditText field(String hint) {
        EditText field = new EditText(context);
        field.setBackground(shape(PAPER,12));
        field.setHint(hint);
        field.setPadding(dp(13),dp(12),dp(13),dp(12));
        field.setTextColor(INK);
        field.setHintTextColor(GRAY);
        field.setTextSize(16);
        field.setGravity(Gravity.TOP | Gravity.START);
        field.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        return field;
    }
}
