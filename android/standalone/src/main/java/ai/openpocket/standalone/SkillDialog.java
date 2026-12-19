package ai.openpocket.standalone;

import static ai.openpocket.standalone.Ui.*;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.WindowManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Toast;

import org.json.JSONException;
import org.json.JSONObject;

import java.util.Map;
import java.util.TreeMap;
import java.util.function.Consumer;

/** Explicitly copy a template into the editor. Never start a plan from this dialog. */
final class SkillDialog {
    static void show(Activity context, String instruction, Consumer<String> onSelect) {
        Ui ui = new Ui(context);
        SharedPreferences prefs = context.getSharedPreferences("mobile-skills-v1", Activity.MODE_PRIVATE);
        ScrollView scroll = new ScrollView(context);
        LinearLayout root = ui.stack(false);
        root.setPadding(ui.dp(20), ui.dp(14), ui.dp(20), ui.dp(18));
        root.setBackgroundColor(PAPER);
        scroll.addView(root);
        ui.line(root,"技能只保存在本机。使用时仅填入指令，不会自动执行。请勿存放密码或个人敏感信息。",14,GRAY,false,0);
        AlertDialog dialog = new AlertDialog.Builder(context).setTitle("我的技能")
                .setView(scroll).setNegativeButton("关闭",null).create();
        Runnable refresh = () -> {
            dialog.dismiss();
            show(context, instruction, onSelect);
        };
        if (!instruction.trim().isEmpty()) {
            LinearLayout card = ui.card(root, WHITE);
            ui.line(card, instruction, 15, INK, false, 0);
            EditText name = ui.add(card, ui.field("给当前任务取名"), 10);
            name.setSingleLine();
            name.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
            ui.add(card, ui.button("保存当前指令", TEAL, WHITE, () -> {
                try {
                    SkillBook entry = new SkillBook(name.getText().toString(), instruction);
                    store(prefs,entry);
                    refresh.run();
                } catch (Exception e) { message(context,e); }
            }), 8);
        }
        ui.add(root,ui.button("从 JSON 导入草稿", PALE, TEAL, () -> {
            EditText raw = ui.field("粘贴单个 OpenPocket 技能 JSON");
            raw.setMaxLines(8);
            AlertDialog importer = new AlertDialog.Builder(context).setTitle("导入前请核对来源")
                    .setView(raw).setPositiveButton("预览",null).setNegativeButton("取消",null).create();
            protect(importer);
            importer.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
                try {
                    String input = raw.getText().toString();
                    if (input.length() > 4096) throw new JSONException("oversize");
                    JSONObject data = new JSONObject(input);
                    if (data.length() != 3 || !SkillBook.SCHEMA.equals(data.get("schema"))
                            || !(data.get("name") instanceof String) || !(data.get("instruction") instanceof String)) {
                        throw new JSONException("unexpected fields");
                    }
                    SkillBook item = new SkillBook(data.getString("name"), data.getString("instruction"));
                    AlertDialog preview = new AlertDialog.Builder(context).setTitle(item.name)
                            .setMessage(item.instruction + "\n\n仅保存文字，请确认完整内容可信。")
                            .setPositiveButton("保存", (d,which) -> {
                                try {
                                    store(prefs,item);
                                    importer.dismiss();
                                    refresh.run();
                                } catch (Exception e) { message(context,e); }
                            }).setNegativeButton("取消",null).create();
                    protect(preview);
                } catch (Exception e) { message(context,e); }
            });
        }), 14);
        Map<String,?> entries = new TreeMap<>(prefs.getAll());
        ui.line(root, "已保存 · " + entries.size() + " / " + SkillBook.LIMIT, 14, GRAY, true, 16);
        if (entries.isEmpty()) ui.line(root, "先在首页填写指令，再来这里保存。", 14, GRAY, false, 8);
        for (Map.Entry<String,?> entry : entries.entrySet()) {
            String name = entry.getKey();
            String task = String.valueOf(entry.getValue());
            LinearLayout card = ui.card(root,WHITE);
            ui.line(card, name, 16, INK, true, 0);
            ui.line(card, task, 14, GRAY, false, 6);
            LinearLayout row = ui.add(card, ui.stack(true), 10);
            ui.flex(row,ui.button("填入",TEAL,WHITE,() -> {
                dialog.dismiss();
                onSelect.accept(task);
            }),1);
            ui.flex(row,ui.button("导出",PALE,TEAL,() -> {
                try {
                    String text = new JSONObject().put("schema", SkillBook.SCHEMA)
                            .put("name",name).put("instruction",task).toString();
                    android.widget.TextView selectable = ui.label(text,14,INK,false);
                    selectable.setBackgroundColor(PAPER);
                    selectable.setPadding(ui.dp(20),ui.dp(12),ui.dp(20),ui.dp(12));
                    selectable.setTextIsSelectable(true);
                    protect(new AlertDialog.Builder(context).setTitle("长按选择并复制 · 包含任务原文")
                            .setView(selectable).setPositiveButton("完成",null).create());
                } catch (JSONException e) { message(context,e); }
            }),1);
            ui.flex(row,ui.button("删除",WHITE,RED,() ->
                protect(new AlertDialog.Builder(context).setTitle("删除技能？").setMessage(name)
                        .setNegativeButton("取消",null).setPositiveButton("删除",(d,w) -> {
                            prefs.edit().remove(name).apply();
                            refresh.run();
                        }).create())),1);
        }
        protect(dialog);
    }

    private static void store(SharedPreferences prefs, SkillBook item) {
        item.validateNew(prefs.getAll().keySet());
        prefs.edit().putString(item.name,item.instruction).apply();
    }

    private static void protect(AlertDialog dialog) {
        dialog.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        dialog.show();
    }

    private static void message(Activity context, Exception error) {
        Toast.makeText(context,error instanceof IllegalArgumentException ? error.getMessage()
                : "无法读取技能，请检查 JSON 格式和版本。",Toast.LENGTH_LONG).show();
    }
}
