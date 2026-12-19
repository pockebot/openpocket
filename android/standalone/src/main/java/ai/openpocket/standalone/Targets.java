package ai.openpocket.standalone;

import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.TreeMap;

/** Only launchable applications; a requested label must resolve to exactly one package. */
final class Targets {
    static final class Target {
        final String name;
        final String pkg;
        Target(String name,String pkg) { this.name=name; this.pkg=pkg; }
        String title() { return name + "\n" + pkg; }
        boolean matches(String value) {
            String query=Safety.normalized(value);
            return Safety.normalized(name).equals(query) || pkg.equals(query);
        }
    }
    static List<Target> list(PackageManager pm,String own) {
        Intent query=new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER);
        TreeMap<String,Target> targets=new TreeMap<>();
        for (ResolveInfo info:pm.queryIntentActivities(query,0)) {
            String pkg=info.activityInfo.packageName;
            if (!info.activityInfo.exported || own.equals(pkg) || Safety.blockedPackage(pkg)) continue;
            String label=info.loadLabel(pm).toString().trim();
            if (label.isEmpty() || label.length()>44 || label.contains("\n") || Safety.sensitive(label)) continue;
            targets.put(pkg,new Target(label,pkg));
        }
        List<Target> entries=new ArrayList<>(targets.values());
        entries.sort(Comparator.comparing(t -> t.name));
        return entries;
    }

    static Target select(List<Target> apps,String requested,Target selected) {
        Target match=null;
        for (Target app:apps) {
            if (selected!=null && !selected.pkg.equals(app.pkg)) continue;
            if (!requested.isEmpty() && !app.matches(requested)) continue;
            if (match!=null) throw new IllegalArgumentException("应用名不唯一，请指定目标。");
            match=app;
        }
        if (match==null) throw new IllegalArgumentException("未匹配应用、存在安全限制，或与所选目标不符。");
        return match;
    }
}
