package android.util;

import java.io.Closeable;
import java.io.IOException;
import java.io.Reader;

/** Host adapter for the unimplemented SDK stub. Retain Android's JsonToken enum;
 * parse structure, duplicate checking and depth limits stay in production ChatAuthJson. */
public final class JsonReader implements Closeable {
    private final com.google.gson.stream.JsonReader source;

    public JsonReader(Reader input) { source=new com.google.gson.stream.JsonReader(input); }
    public void setLenient(boolean lenient) { source.setLenient(lenient); }
    public JsonToken peek() throws IOException { return JsonToken.valueOf(source.peek().name()); }
    public void beginObject() throws IOException { source.beginObject(); }
    public void endObject() throws IOException { source.endObject(); }
    public void beginArray() throws IOException { source.beginArray(); }
    public void endArray() throws IOException { source.endArray(); }
    public boolean hasNext() throws IOException { return source.hasNext(); }
    public String nextName() throws IOException { return source.nextName(); }
    public String nextString() throws IOException { return source.nextString(); }
    public boolean nextBoolean() throws IOException { return source.nextBoolean(); }
    public void nextNull() throws IOException { source.nextNull(); }
    @Override public void close() throws IOException { source.close(); }
}
