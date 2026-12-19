package ai.openpocket.standalone;

import java.io.ByteArrayInputStream;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Signature;
import java.security.interfaces.RSAPublicKey;
import java.util.Base64;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/** No account, key file, Android Context, browser, server or network connection.
 * All tokens use an ephemeral synthetic issuer fixture and a synthetic clock. */
public final class ChatAuthTest {
    static final String STATE="s", CLIENT="oaiapp_synthetic", NONCE="nonce", SUB="subject";
    static final long NOW=12345L;
    static final String BASE="{\"sub\":\"subject\",\"exp\":13000,\"iat\":12000,\"aud\":\"oaiapp_synthetic\",\"iss\":\"https://auth.openai.com\",\"nonce\":\"nonce\"}";
    static int passed;
    interface Check { void run() throws Exception; }
    static void reject(Check operation) throws Exception {
        try { operation.run(); throw new AssertionError("unexpected acceptance at "+passed); }
        catch(IllegalArgumentException | ChatAuth.MissingGrant expected) { passed++; }
    }
    static void ok(boolean value) {
        if (!value) throw new AssertionError("failed "+passed);
        passed++;
    }
    static ChatAuthCallback callback(String path,String host,String selected)throws Exception{
        String request="GET "+path+" HTTP/1.1\r\nHost: "+host+"\r\n\r\n";
        return ChatAuthCallback.read(new ByteArrayInputStream(request.getBytes(StandardCharsets.US_ASCII)),5555,STATE,selected);
    }
    static ChatAuthCallback parse(String params,String selected)throws Exception{
        return callback("/auth/callback?"+params,"127.0.0.1:5555",selected);
    }
    static String b64(byte[] value) { return Base64.getUrlEncoder().withoutPadding().encodeToString(value); }
    static KeyPair pair;
    static JSONObject keys;
    static JSONObject token(String claims,String alg) throws Exception {
        String header="{\"alg\":\""+alg+"\",\"kid\":\"fixture\"}";
        String data=b64(header.getBytes(StandardCharsets.UTF_8))+"."+b64(claims.getBytes(StandardCharsets.UTF_8));
        Signature sig=Signature.getInstance("SHA256withRSA");
        sig.initSign(pair.getPrivate());
        sig.update(data.getBytes(StandardCharsets.US_ASCII));
        return new JSONObject().put("id_token",data+"."+b64(sig.sign()))
            .put("refresh_token","refresh").put("access_token","access")
            .put("token_type","bearer").put("expires_in",3600).put("scope",ChatAuth.SCOPE);
    }
    static String verify(JSONObject token)throws Exception {
        return ChatAuth.validate(token,keys,CLIENT,NONCE,SUB,NOW);
    }
    public static void main(String[] args)throws Exception{
        // RFC 7636 Appendix B and the production authorization URL builder.
        ok(ChatAuth.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk").equals("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"));
        ok(ChatAuth.random().length()==43 && !ChatAuth.random().equals(ChatAuth.random()));
        String redirect = "http://127.0.0.1:5555/auth/callback";
        String first=ChatLogin.authorization("","urn:uuid:one","sensitive",redirect,"state","nonce","verifier");
        ok(first.startsWith(ChatAuth.AUTHORIZE+"?response_type=code&client_id=dynamic_agent_client&agent_name_hint=OpenPocket"));
        ok(first.contains("ext_agent_host_id=urn%3Auuid%3Aone") && !first.contains("sensitive"));
        ok(first.contains("&scope="+URLEncoder.encode(ChatAuth.SCOPE,"UTF-8")));
        ok(first.contains("&redirect_uri="+URLEncoder.encode(redirect,"UTF-8")) && first.contains("&resource="+URLEncoder.encode(ChatAuth.RESOURCE,"UTF-8")));
        ok(first.contains("&code_challenge_method=S256&code_challenge="+ChatAuth.challenge("verifier")));
        String known=ChatLogin.authorization("oaiapp_synthetic","urn:uuid:one","hint",redirect,"state","nonce","verifier");
        ok(known.contains("&client_id=oaiapp_synthetic&id_token_hint=hint") && !known.contains("agent_name_hint"));
        // Test the production callback parser using bytes, never a socket.
        String callback="state=s&code=synthetic&client_id="+CLIENT;
        ok(parse(callback,"").client.equals(CLIENT));
        ok(parse("state=s&code=synthetic",CLIENT).client.equals(CLIENT));
        ok(parse("state=s&code=abc%2Bdef",CLIENT).code.equals("abc+def"));
        ok(parse("state=s&error=access_denied&code=anything",CLIENT).denied);
        for(String bad:List.of("state=s&code=x","state=x&error=access_denied","state=s&code=x&client_id=dynamic_agent_client",
                callback+"&state=s",callback+"&co%64e=x",callback+"&iss=https%3a%2f%2fwrong.invalid",callback+"&client_id=wrong"))
            reject(()->parse(bad,""));
        reject(()->parse(callback,"another"));
        reject(()->callback("/auth/callback?"+callback,"localhost:5555",""));
        reject(()->callback("/auth/wrong?"+callback,"127.0.0.1:5555",""));
        // Only in-memory credentials generated for this run, never printed.
        KeyPairGenerator generator=KeyPairGenerator.getInstance("RSA");
        generator.initialize(2048);
        pair=generator.generateKeyPair();
        RSAPublicKey rsa=(RSAPublicKey) pair.getPublic();
        JSONObject key=new JSONObject().put("kid","fixture").put("kty","RSA").put("alg","RS256").put("use","sig")
            .put("n",b64(rsa.getModulus().toByteArray())).put("e",b64(rsa.getPublicExponent().toByteArray()));
        keys=new JSONObject().put("keys",new JSONArray().put(key));
        ok(verify(token(BASE,"RS256")).equals(SUB));
        ok(verify(token(BASE.replace("\"aud\":\"oaiapp_synthetic\"","\"aud\":[\"oaiapp_synthetic\",\"more\"],\"azp\":\"oaiapp_synthetic\""),"RS256")).equals(SUB));
        for(String bad:List.of(BASE.replace("13000","12345"), BASE.replace("nonce\"}","other\"}"),
                BASE.replace("https://auth.openai.com","wrong"), BASE.replace("subject","another"), BASE.replace("oaiapp_synthetic","other"),
                BASE.replace("12000","12700"), BASE.replace("13000","\"13000\""),
                BASE.replace("13000","13000,\"exp\":13000"), BASE.replace("13000","13000,\"nbf\":12500"),
                BASE.replace("13000","13000,\"at_hash\":\"abc\""), BASE.replace("13000","13000,\"azp\":\"other\"")))
            reject(()->verify(token(bad,"RS256")));
        reject(()->verify(token(BASE,"none")));
        reject(()->verify(token(BASE,"HS256")));
        reject(()->verify(token(BASE,"RS256").put("access_token","a\nb")));
        reject(()->verify(token(BASE,"RS256").put("refresh_token","")));
        reject(()->verify(token(BASE,"RS256").put("scope","openid resource.invoke offline_access")));
        reject(()->verify(token(BASE,"RS256").put("token_type","MAC")));
        reject(()->verify(token(BASE,"RS256").put("expires_in",0)));
        reject(()->verify(token(BASE,"RS256").put("expires_in","1000")));
        JSONObject broken=token(BASE,"RS256");
        String original=(String)broken.get("id_token");
        broken.put("id_token",original.substring(0,original.lastIndexOf('.')+1)+b64(new byte[256]));
        reject(()->verify(broken));
        keys.getJSONArray("keys").put(key);
        reject(()->verify(token(BASE,"RS256")));
        if (passed!=45) throw new AssertionError("Unexpected synthetic check count");
        System.out.println("ChatAuth: "+passed+" synthetic checks passed (JVM only)");
    }
}
