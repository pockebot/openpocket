package ai.openpocket.standalone;

import android.util.JsonReader;
import android.util.JsonToken;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.StringReader;

/** Reject duplicate keys and malformed, deeply nested, or trailing JSON. */
final class ChatAuthJson {
    static JSONObject parse(String input) throws Exception {
        try (JsonReader in = new JsonReader(new StringReader(input))) {
            in.setLenient(false);
            Object value = read(in, 0);
            ChatAuth.check(value instanceof JSONObject && in.peek() == JsonToken.END_DOCUMENT);
            return (JSONObject) value;
        }
    }

    private static Object read(JsonReader in, int depth) throws Exception {
        ChatAuth.check(depth < 24);
        switch (in.peek()) {
            case BEGIN_OBJECT:
                JSONObject object = new JSONObject();
                in.beginObject();
                while (in.hasNext()) {
                    String name = in.nextName();
                    ChatAuth.check(!object.has(name));
                    object.put(name, read(in, depth + 1));
                }
                in.endObject();
                return object;
            case BEGIN_ARRAY:
                JSONArray array = new JSONArray();
                in.beginArray();
                while (in.hasNext()) array.put(read(in, depth + 1));
                in.endArray();
                return array;
            case STRING: return in.nextString();
            case BOOLEAN: return in.nextBoolean();
            case NUMBER:
                String number = in.nextString();
                try { return Long.parseLong(number); }
                catch (NumberFormatException fraction) { return Double.parseDouble(number); }
            case NULL: in.nextNull(); return JSONObject.NULL;
            default: throw new IllegalArgumentException();
        }
    }
}
