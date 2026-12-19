package ai.openpocket.standalone;

import java.net.URI;
import java.net.URISyntaxException;

/** Per-task configuration only. A URL, API key, model or goal is never loaded from an external Intent. */
final class ModelConfig {
    static final int MAX_TURNS = 12;
    final URI endpoint;
    final String model, key, task;

    ModelConfig(String url,String model,String key,String task) {
        this.endpoint = endpoint(url);
        if (!model.matches("[A-Za-z0-9][A-Za-z0-9_.:/-]{0,149}") || !key.matches("[!-~]{1,4096}")) {
            throw new IllegalArgumentException("请输入模型标识和有效的 API 密钥。");
        }
        Safety.requireSafeCommand(task);
        this.task=task;
        this.key=key;
        this.model=model;
    }

    private static URI endpoint(String input) {
        try {
            URI uri=new URI(input);
            if ("https".equalsIgnoreCase(uri.getScheme()) && uri.getHost()!=null
                    && uri.getUserInfo()==null && uri.getQuery()==null && uri.getFragment()==null
                    && uri.getPort()!=0 && uri.getPort()<=65535 && input.length()<=320
                    && uri.getPath().matches("[A-Za-z0-9._~/-]*")
                    && !uri.getRawPath().contains("%") && !uri.getPath().contains("..")) {
                String base=input.replaceAll("/+$","");
                return new URI(base.endsWith("/chat/completions")?base:base + "/chat/completions");
            }
        } catch (URISyntaxException invalid) { /* same error without echoing input */ }
        throw new IllegalArgumentException("请填写 HTTPS 基础地址，不含账号、查询参数或片段。");
    }
}
