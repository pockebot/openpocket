package org.json;

import java.util.ArrayList;
import java.util.List;

/** Minimal array container for the host only. */
public final class JSONArray {
    private final List<Object> values=new ArrayList<>();

    public int length() { return values.size(); }
    public Object get(int index) { return values.get(index); }
    public JSONArray put(Object value) { values.add(value); return this; }
    public JSONObject getJSONObject(int index) { return (JSONObject)get(index); }
}
