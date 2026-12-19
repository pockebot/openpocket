package ai.openpocket.standalone.lab;

import android.app.Activity;
import android.os.Bundle;
import android.text.InputType;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import ai.openpocket.standalone.ModelContractTest;

/** Emulator-only foreground target. No permissions, IPC hooks, persistent state or network. */
public final class LabActivity extends Activity {
    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ScrollView scroll = new ScrollView(this);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        int unit = Math.round(getResources().getDisplayMetrics().density * 16);
        column.setPadding(unit,unit*3,unit,unit*4);
        scroll.addView(column);
        TextView title = new TextView(this);
        title.setText("Pocket Lab  ·  独立测试应用");
        title.setTextSize(23);
        title.setTextColor(0xff006657);
        column.addView(title);
        TextView identity = new TextView(this);
        identity.setText(getPackageName());
        identity.setTextSize(14);
        column.addView(identity);
        TextView protocol=new TextView(this);
        try {
            ModelContractTest.run();
            protocol.setText("Protocol PASS");
        } catch (Exception | AssertionError invalid) {
            protocol.setText("Protocol FAIL");
        }
        column.addView(protocol);
        EditText field = new EditText(this);
        field.setHint("Sample");
        field.setInputType(InputType.TYPE_CLASS_TEXT);
        column.addView(field);
        TextView result = new TextView(this);
        result.setText("Ready");
        result.setTextSize(22);
        result.setTextColor(0xff904600);
        column.addView(result);
        Button mark = new Button(this);
        mark.setAllCaps(false);
        mark.setText("Mark");
        mark.setOnClickListener(v -> {
            result.setText("Marked");
            result.setTextColor(0xff006657);
        });
        column.addView(mark);
        Button sensitive = new Button(this);
        sensitive.setAllCaps(false);
        sensitive.setText("Private field");
        sensitive.setOnClickListener(v -> {
            field.setText("");
            field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
            result.setText("Private");
        });
        column.addView(sensitive);
        Button longDescription=new Button(this);
        longDescription.setAllCaps(false);
        longDescription.setText("Long field");
        longDescription.setOnClickListener(v -> {
            field.setContentDescription("Detailed information for this empty sample field. ".repeat(4));
            result.setText("Long preview");
        });
        column.addView(longDescription);
        for (int i = 1; i <= 40; i++) {
            TextView row = new TextView(this);
            row.setText("Row " + i);
            row.setTextSize(18);
            row.setPadding(0,unit,0,unit);
            column.addView(row);
        }
        setContentView(scroll);
    }
}
