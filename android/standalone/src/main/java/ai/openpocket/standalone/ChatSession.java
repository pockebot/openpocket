package ai.openpocket.standalone;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.*;
import java.net.URL;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.*;
import javax.crypto.*;
import javax.crypto.spec.GCMParameterSpec;
import javax.net.ssl.HttpsURLConnection;

/** One selected ChatGPT registration. No export, cloud backup or log of credentials. */
final class ChatSession {
    private static final String KEY="OpenPocket.ChatGPT.v1";
    private static final String TOKEN="https://auth.openai.com/api/accounts/oauth/token";
    private static final String REVOKE="https://auth.openai.com/api/accounts/oauth/revoke";
    private static final String MODELS="https://api.openai.com/v1/models";
    private static SharedPreferences prefs(Context c) { return c.getSharedPreferences("subscription",Context.MODE_PRIVATE); }

    static synchronized String hostId(Context c) throws Exception {
        String host=prefs(c).getString("host","");
        if (host.isEmpty()) {
            host="urn:uuid:"+UUID.randomUUID();
            if (!prefs(c).edit().putString("host",host).commit()) throw new IOException();
        }
        return host;
    }
    private static SecretKey key(boolean create) throws Exception {
        KeyStore store=KeyStore.getInstance("AndroidKeyStore");
        store.load(null);
        if (store.containsAlias(KEY)) return (SecretKey)store.getKey(KEY,null);
        if (!create) throw new IOException();
        KeyGenerator gen=KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore");
        gen.init(new KeyGenParameterSpec.Builder(KEY,KeyProperties.PURPOSE_ENCRYPT|KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build());
        return gen.generateKey();
    }
    private static JSONObject read(Context c) throws Exception {
        String saved=prefs(c).getString("account","");
        if (saved.isEmpty()) return new JSONObject();
        String[] parts=saved.split(":",-1);
        if (parts.length!=2) throw new IOException();
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE,key(false),new GCMParameterSpec(128,Base64.decode(parts[0],Base64.NO_WRAP)));
        return new JSONObject(new String(cipher.doFinal(Base64.decode(parts[1],Base64.NO_WRAP)),StandardCharsets.UTF_8));
    }
    private static void write(Context c,JSONObject account) throws Exception {
        Cipher cipher=Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE,key(true));
        byte[] data=cipher.doFinal(account.toString().getBytes(StandardCharsets.UTF_8));
        String value=Base64.encodeToString(cipher.getIV(),Base64.NO_WRAP)+":"+Base64.encodeToString(data,Base64.NO_WRAP);
        if (!prefs(c).edit().putString("account",value).commit()) throw new IOException();
    }
    static synchronized String clientId(Context c) throws Exception { return read(c).optString("client"); }
    static synchronized String subject(Context c) throws Exception { return read(c).optString("sub"); }
    static synchronized String idToken(Context c) throws Exception { return read(c).optString("id_token"); }
    static synchronized boolean active(Context c) throws Exception { return read(c).has("access_token"); }

    static synchronized void save(Context c,String client,String subject,JSONObject tokens) throws Exception {
        JSONObject account=read(c);
        if (client.isEmpty() || subject.isEmpty() || client.equals("dynamic_agent_client")
                || (account.has("client") && (!client.equals(account.getString("client"))
                || !subject.equals(account.getString("sub"))))) throw new IOException();
        account.put("client",client).put("sub",subject).put("id_token",tokens.getString("id_token"));
        update(c,account,tokens,false);
    }
    private static void update(Context c,JSONObject account,JSONObject tokens,boolean refresh) throws Exception {
        String scope=tokens.optString("scope",refresh?account.optString("scope"):"");
        List<String> granted=Arrays.asList(scope.split(" +"));
        if (!granted.contains("chatgpt.tokens.use.direct") || !granted.contains("resource.invoke")
                || !"bearer".equalsIgnoreCase(tokens.optString("token_type","Bearer"))) throw new IOException();
        String access=tokens.getString("access_token");
        String renewal=tokens.optString("refresh_token",refresh?account.optString("refresh_token"):"");
        int ttl=tokens.getInt("expires_in");
        if (access.isEmpty() || renewal.isEmpty() || ttl<=0) throw new IOException();
        write(c,account.put("scope",scope).put("access_token",access).put("refresh_token",renewal)
                .put("expires",System.currentTimeMillis()+1000L*ttl));
    }

    private static String enc(String s) throws Exception { return URLEncoder.encode(s,"UTF-8"); }
    private static JSONObject exchange(String url,String bearer,String form) throws Exception {
        HttpsURLConnection h=(HttpsURLConnection)new URL(url).openConnection();
        try {
            h.setInstanceFollowRedirects(false);
            h.setConnectTimeout(10000); h.setReadTimeout(12000);
            h.setUseCaches(false);
            if (bearer!=null) h.setRequestProperty("Authorization","Bearer "+bearer);
            if (form!=null) {
                byte[] bytes=form.getBytes(StandardCharsets.UTF_8);
                h.setRequestMethod("POST"); h.setDoOutput(true); h.setFixedLengthStreamingMode(bytes.length);
                h.setRequestProperty("Content-Type","application/x-www-form-urlencoded");
                try (OutputStream out=h.getOutputStream()) { out.write(bytes); }
            }
            if (h.getResponseCode()!=200) throw new IOException();
            if (url.equals(REVOKE)) return new JSONObject();
            try (InputStream in=h.getInputStream(); ByteArrayOutputStream result=new ByteArrayOutputStream()) {
                byte[] buf=new byte[4096];
                int n;
                while ((n=in.read(buf))!=-1) {
                    if (result.size()+n>1048576) throw new IOException();
                    result.write(buf,0,n);
                }
                return new JSONObject(result.toString("UTF-8"));
            }
        } finally { h.disconnect(); }
    }
    static synchronized String access(Context c) throws Exception {
        JSONObject a=read(c);
        if (a.getLong("expires")<System.currentTimeMillis()+90000) {
            JSONObject response=exchange(TOKEN,null,"grant_type=refresh_token&client_id="+enc(a.getString("client"))
                    +"&refresh_token="+enc(a.getString("refresh_token"))+"&resource="+enc("https://api.openai.com/v1"));
            update(c,a,response,true);
        }
        return a.getString("access_token");
    }
    static LinkedHashMap<String,String> models(Context c) throws Exception {
        String token=access(c);
        JSONArray list=exchange(MODELS,token,null).getJSONArray("models");
        LinkedHashMap<String,String> choices=new LinkedHashMap<>();
        for (int i=0;i<list.length();i++) {
            JSONObject item=list.getJSONObject(i);
            String slug=item.optString("slug");
            if ("list".equals(item.optString("visibility")) && slug.matches("[a-zA-Z0-9._-]{1,100}"))
                choices.put(slug,item.optString("display_name",slug));
        }
        if (choices.isEmpty()) throw new IOException();
        return choices;
    }
    static synchronized boolean signOut(Context c) throws Exception {
        JSONObject a=read(c);
        String token=a.optString("refresh_token");
        if (token.isEmpty()) return true;
        boolean revoked=false;
        try {
            String form="token="+enc(token)+"&token_type_hint=refresh_token&client_id="+enc(a.getString("client"));
            for (int n=0;n<2;n++) {
                try { exchange(REVOKE,null,form); revoked=true; break; }
                catch (IOException failure) { if (n==0) Thread.sleep(500); }
            }
        } finally {
            write(c,new JSONObject().put("client",a.getString("client")).put("sub",a.getString("sub")));
        }
        return revoked;
    }
}
