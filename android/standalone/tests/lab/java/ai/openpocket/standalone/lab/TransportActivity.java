package ai.openpocket.standalone.lab;

import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.os.Bundle;
import android.widget.ScrollView;
import android.widget.TextView;

import ai.openpocket.standalone.TransportTest;

/** Fixed, offline diagnostic. Ignores Intent data and never runs in the installed OpenPocket app. */
public final class TransportActivity extends Activity {
    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        ScrollView scroll=new ScrollView(this);
        scroll.setBackgroundColor(Color.rgb(250,248,244));
        TextView text=new TextView(this);
        text.setTextColor(Color.rgb(27,41,55));
        text.setTextSize(16);
        text.setLineSpacing(8f,1.05f);
        int unit=Math.round(16*getResources().getDisplayMetrics().density);
        text.setPadding(unit,unit*4,unit,unit*3);
        text.setText("OpenPocket • Offline transport\nRunning…");
        scroll.addView(text);
        setContentView(scroll);
        if (checkSelfPermission("android.permission.INTERNET")!=PackageManager.PERMISSION_DENIED) {
            text.setText("FAIL: expected a permissionless test process");
            return;
        }
        new Thread(() -> {
            String report=TransportTest.run();
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                text.setText("OpenPocket • Offline transport\nModelClient.request() / Android "
                        + android.os.Build.VERSION.RELEASE + "\nINTERNET: denied · In-memory fixture\n\n" + report);
            });
        },"Lab-transport").start();
    }
}
