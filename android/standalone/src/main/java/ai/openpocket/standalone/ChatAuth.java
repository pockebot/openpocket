package ai.openpocket.standalone;

import org.json.JSONArray;
import org.json.JSONObject;

import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.KeyFactory;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.Signature;
import java.security.spec.RSAPublicKeySpec;
import java.util.Arrays;
import java.util.Base64;
import java.util.List;

/** OpenAI public client. Never use a key URL or algorithm supplied by a token. */
final class ChatAuth {
    static final String ISSUER = "https://auth.openai.com";
    static final String AUTHORIZE = ISSUER + "/api/accounts/authorize";
    static final String TOKEN = ISSUER + "/api/accounts/oauth/token";
    static final String KEYS = ISSUER + "/.well-known/jwks.json";
    static final String RESOURCE = "https://api.openai.com/v1";
    static final String REGISTER = "dynamic_agent_client";
    static final String SCOPE = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct";

    private static final SecureRandom RANDOM = new SecureRandom();
    static String random() {
        byte[] bytes = new byte[32];
        RANDOM.nextBytes(bytes);
        return encode(bytes);
    }

    private static String encode(byte[] bytes) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static byte[] decode(String part) {
        byte[] bytes = Base64.getUrlDecoder().decode(part);
        check(bytes.length > 0 && encode(bytes).equals(part));
        return bytes;
    }

    static String challenge(String verifier) throws Exception {
        return encode(MessageDigest.getInstance("SHA-256").digest(verifier.getBytes(StandardCharsets.US_ASCII)));
    }

    static void check(boolean ok) {
        if (!ok) throw new IllegalArgumentException();
    }

    static String text(JSONObject obj, String key) throws Exception {
        Object raw = obj.get(key);
        check(raw instanceof String && !((String) raw).trim().isEmpty());
        return (String) raw;
    }

    private static long number(JSONObject obj, String key) throws Exception {
        Object raw = obj.get(key);
        check(raw instanceof Integer || raw instanceof Long);
        return ((Number) raw).longValue();
    }

    private static JSONObject json(String part) throws Exception {
        return ChatAuthJson.parse(StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(decode(part))).toString());
    }

    static boolean validClient(String id) {
        return id != null && id.matches("[a-zA-Z0-9._~-]{1,512}") && !id.equals(REGISTER);
    }

    static String validate(JSONObject response, JSONObject jwks, String client, String nonce,
                           String originalSubject, long now) throws Exception {
        check(validClient(client) && !nonce.isEmpty());
        String[] jwt = text(response, "id_token").split("\\.", -1);
        check(jwt.length == 3);
        JSONObject header = json(jwt[0]);
        check("RS256".equals(header.get("alg")) && !header.has("crit") && !header.has("b64"));
        String kid = text(header, "kid");
        JSONArray keys = jwks.getJSONArray("keys");
        JSONObject key = null;
        for (int i = 0; i < keys.length(); i++) {
            JSONObject item = keys.getJSONObject(i);
            if (kid.equals(item.opt("kid"))) {
                check(key == null);
                key = item;
            }
        }
        check(key != null && "RSA".equals(key.get("kty")) && "sig".equals(key.get("use"))
                && "RS256".equals(key.get("alg")));
        BigInteger n = new BigInteger(1, decode(text(key, "n")));
        BigInteger e = new BigInteger(1, decode(text(key, "e")));
        check(n.bitLength() >= 2048 && n.bitLength() <= 8192);
        Signature signature = Signature.getInstance("SHA256withRSA");
        signature.initVerify(KeyFactory.getInstance("RSA").generatePublic(new RSAPublicKeySpec(n, e)));
        signature.update((jwt[0] + "." + jwt[1]).getBytes(StandardCharsets.US_ASCII));
        check(signature.verify(decode(jwt[2])));

        JSONObject claims = json(jwt[1]);
        check(ISSUER.equals(claims.get("iss")) && nonce.equals(claims.get("nonce")));
        long expiry = number(claims, "exp"), issued = number(claims, "iat");
        check(expiry > now && issued > 0 && issued <= now + 60 && issued < expiry);
        if (claims.has("nbf")) check(number(claims, "nbf") <= now);
        Object aud = claims.get("aud");
        if (aud instanceof JSONArray) {
            JSONArray list = (JSONArray) aud;
            boolean matched = false;
            for (int i = 0; i < list.length(); i++) {
                check(list.get(i) instanceof String);
                matched |= client.equals(list.get(i));
            }
            check(matched && (list.length() == 1 || claims.has("azp")));
        } else check(client.equals(aud));
        if (claims.has("azp")) check(client.equals(claims.get("azp")));
        String subject = text(claims, "sub");
        check(originalSubject.isEmpty() || subject.equals(originalSubject));

        String access = text(response, "access_token");
        check(access.matches("[A-Za-z0-9._~+/\\-]+=*") && "Bearer".equalsIgnoreCase(text(response, "token_type")));
        if (claims.has("at_hash")) {
            byte[] digest = MessageDigest.getInstance("SHA-256").digest(access.getBytes(StandardCharsets.US_ASCII));
            check(encode(Arrays.copyOf(digest, 16)).equals(claims.get("at_hash")));
        }
        long expiresIn = number(response, "expires_in");
        check(expiresIn > 0 && expiresIn <= Integer.MAX_VALUE);
        text(response, "refresh_token");
        List<String> grants = Arrays.asList(text(response, "scope").split(" +"));
        if (!grants.containsAll(Arrays.asList("openid", "offline_access", "resource.invoke", "chatgpt.tokens.use.direct"))) {
            throw new MissingGrant();
        }
        return subject;
    }

    static final class MissingGrant extends Exception {
        private static final long serialVersionUID = 1L;
    }
}
