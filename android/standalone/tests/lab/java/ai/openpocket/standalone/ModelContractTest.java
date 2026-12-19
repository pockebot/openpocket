package ai.openpocket.standalone;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Collections;

/** Runs in the permissionless fixture, using platform JSON implementations and no network. */
public final class ModelContractTest {
    private static String reply(String content,String reason) throws Exception {
        JSONObject message=new JSONObject().put("role","assistant").put("content",content);
        JSONObject item=new JSONObject().put("message",message).put("finish_reason",reason);
        return new JSONObject().put("choices",new JSONArray().put(item)).toString();
    }
    private static void reject(ModelClient client,String reply) {
        try { client.decode(reply); throw new AssertionError("unsafe model response accepted"); }
        catch (Exception malformed) { /* expected */ }
    }
    private static void check(boolean ok) {
        if (!ok) throw new AssertionError("model contract failed");
    }
    public static void run() throws Exception {
        Screen screen=new Screen(2);
        screen.items.add(new Screen.Item("e1","Mark","","",false,false,true,false));
        screen.items.add(new Screen.Item("e2","private-editor-text","","",true,false,false,false));
        screen.items.add(new Screen.Item("e3","password","","",false,false,false,false));
        ModelConfig config=new ModelConfig("https://example.invalid/v1","example","fixture-key","tap Mark");
        ModelClient client=new ModelClient(config,screen,Collections.emptyList());
        String body=client.body();
        check(body.contains("Mark") && !body.contains("private-editor-text")
                && !body.contains("password") && !body.contains(config.key));
        check(new JSONObject(body).getJSONArray("messages").length()==2);
        String tap="{\"type\":\"tap_element\",\"elementId\":\"e1\"}";
        String valid="{\"actions\":["+tap+"]}";
        check(client.decode(reply(valid,"stop")).step.value.equals("Mark"));
        check(client.decode(reply("{\"actions\":[{\"type\":\"finish\",\"summary\":\"done\"}]}","stop"))
                .answer.equals("done"));
        reject(client,reply(valid,"length"));
        reject(client,reply(valid+"{}","stop"));
        reject(client,reply("{\"actions\":["+tap+","+tap+"]}","stop"));
        reject(client,reply("{\"actions\":[{\"type\":\"shell\",\"text\":\"ls\"}]}","stop"));
        reject(client,reply("{\"actions\":[{\"type\":\"type\",\"text\":\"not-in-task\"}]}","stop"));
        reject(client,reply("{\"actions\":[{\"type\":\"type\",\"type\":\"type\",\"text\":\"Mark\"}]}","stop"));
        reject(client,reply("{\"actions\":[{\"type\":\"tap_element\",\"elementId\":1}]}","stop"));
        reject(client,reply("{\"actions\":[{\"type\":\"tap_element\",\"elementId\":\"e9\"}]}","stop"));
        reject(client,reply("{\"actions\":[]}", "stop"));
        reject(client,reply("{}","stop"));
    }
}
