package org.json;

import java.util.HashMap;
import java.util.Map;

/** Minimal value container, not a JSON parser. Host tests only. */
public final class JSONObject {
    public static final Object NULL=new Object();
    private final Map<String,Object> values=new HashMap<>();

    public boolean has(String name) { return values.containsKey(name); }
    public Object get(String name) {
        if (!has(name)) throw new IllegalArgumentException("Missing field");
        return values.get(name);
    }
    public Object opt(String name) { return values.get(name); }
    public JSONObject put(String name,Object value) { values.put(name,value); return this; }
    public JSONArray getJSONArray(String name) { return (JSONArray)get(name); }
}
