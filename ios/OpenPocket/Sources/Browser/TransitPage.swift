import Foundation

/// Example schedule is synthetic. No connection to a transit provider or booking API.
enum TransitPage {
    static let sample = "输入 目的地 西湖；点击 查询；点击 直达车；检查 08:45"
    static let html = #"""
    <!doctype html>
    <html lang="zh">
    <head>
      <meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; form-action 'none'; base-uri 'none'">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <style>
        :root {color-scheme:light dark; font:16px -apple-system, sans-serif}
        body {margin:18px; line-height:1.45}
        header, section {display:flex; align-items:center; gap:8px; justify-content:space-between; flex-wrap:wrap}
        small {color:#04715e; background:#d6f6e9; padding:4px 9px; border-radius:12px}
        label {display:block; margin:14px 0 6px; font-size:14px; opacity:.78}
        #search {display:flex; gap:8px}
        input,button {font:inherit; border-radius:12px; padding:10px 12px}
        input {flex:1; min-width:0; border:1px solid #89999b88}
        button {background:#06685a; color:white; font-weight:600; border:none}
        p {margin:14px 0 4px}
        section {justify-content:start; margin-top:12px}
        #detail:not(:empty) {border-left:4px solid #56caa8; padding-left:12px; margin-top:14px}
        .selected {outline:3px solid #f0a23c; outline-offset:2px}
      </style>
    </head>
    <body>
      <header><strong>云溪 · 接驳车时刻表</strong><small>虚构数据</small></header>
      <label for="to">目的地 · 西湖 / 博物馆 / 机场</label>
      <div id="search">
        <input id="to" type="text" aria-label="目的地" placeholder="输入目的地" maxlength="100" autocomplete="off">
        <button type="button" id="query">查询</button>
      </div>
      <p id="status" role="status"></p>
      <section id="options"></section>
      <div id="detail" aria-live="polite"></div>
      <script>
        const routes = new Map([
          ["西湖", ["08:45", "09:20"]],
          ["博物馆", ["09:10", "09:35"]],
          ["机场", ["07:30", "08:10"]]
        ]);
        const field = document.getElementById("to");
        const statusText = document.getElementById("status");
        const options = document.getElementById("options");
        const detail = document.getElementById("detail");
        function resetList() {
          options.replaceChildren(); detail.textContent = ""; statusText.textContent = "";
        }
        field.addEventListener("input", resetList);
        document.getElementById("query").onclick = () => {
          resetList();
          const place = field.value.trim(), times = routes.get(place);
          if (!times) {statusText.textContent = "未找到班次，请核对目的地。"; return}
          statusText.textContent = "中心广场 → " + place + " · 2 条线路";
          ["直达车", "普通车"].forEach((kind, i) => {
            const button = document.createElement("button");
            button.type = "button"; button.textContent = kind;
            button.onclick = () => {
              for (const other of options.children) other.classList.remove("selected");
              button.classList.add("selected");
              detail.textContent = kind + " · " + times[i] + " 发车 · " + (i+1) + " 号站台";
            };
            options.append(button);
          });
        };
      </script>
    </body>
    </html>
    """#
}
