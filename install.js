// 홈 화면에 앱처럼 설치 (PWA). 버튼은 app.js 가 제목 줄 오른쪽에 붙임
(function () {
  "use strict";
  var ua = navigator.userAgent;
  var ios = /iPhone|iPad|iPod/.test(ua) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
  var android = /Android/.test(ua);
  var inApp = /KAKAOTALK|NAVER\(|Instagram|FBAN|FBAV|Line\/|DaumApps|everytimeApp/i.test(ua);
  var deferred = null;

  function installed() {
    return (window.matchMedia && matchMedia("(display-mode: standalone)").matches) || navigator.standalone === true;
  }
  function h(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }

  var btn = h("button", "btn install-btn");
  btn.type = "button";
  btn.innerHTML = '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M8 2v8M4.5 6.5 8 10l3.5-3.5M3 13h10" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>앱 설치';
  function refresh() { btn.hidden = installed() || !(deferred || ios || android); }
  refresh();

  window.addEventListener("beforeinstallprompt", function (e) { e.preventDefault(); deferred = e; refresh(); });
  window.addEventListener("appinstalled", function () { deferred = null; refresh(); });

  var SHARE = '<svg class="ico" viewBox="0 0 16 16" aria-label="공유"><path d="M8 1.8v8.4M5.2 4.4 8 1.6l2.8 2.8M5.5 6.5H4a1 1 0 0 0-1 1V13a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1V7.5a1 1 0 0 0-1-1h-1.5" fill="none" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"/></svg>';
  var MORE = '<b class="key">⋮</b>';
  var DOTS = '<b class="key"><svg viewBox="0 0 16 16" aria-label="더보기"><circle cx="3.5" cy="8" r="1.4"/><circle cx="8" cy="8" r="1.4"/><circle cx="12.5" cy="8" r="1.4"/></svg></b>';

  function steps() {
    if (inApp) return ios
      ? ["오른쪽 아래 " + SHARE + " 또는 " + MORE + " 메뉴", "<b>Safari로 열기</b>", "Safari에서 다시 <b>앱 설치</b>"]
      : ["오른쪽 위 " + MORE + " 메뉴", "<b>다른 브라우저로 열기</b>", "Chrome에서 다시 <b>앱 설치</b>"];
    if (ios) return ["주소창 옆 " + SHARE + " 공유 (안 보이면 " + DOTS + " 먼저)", "<b>홈 화면에 추가</b>", "오른쪽 위 <b>추가</b>"];
    return ["오른쪽 위 " + MORE + " 메뉴", "<b>홈 화면에 추가</b> 또는 <b>앱 설치</b>", "<b>설치</b>"];
  }

  function guide() {
    var old = document.getElementById("install-guide"); if (old) old.remove();
    var ov = h("div", "confirm-ov"); ov.id = "install-guide";
    var box = h("div", "confirm-box install-box");
    box.setAttribute("role", "dialog"); box.setAttribute("aria-modal", "true"); box.setAttribute("aria-labelledby", "install-title");
    var top = h("div", "install-top");
    var ic = h("img"); ic.src = "apple-touch-icon.png?v=2.2.0"; ic.alt = ""; ic.width = 44; ic.height = 44;
    var q = h("p", "confirm-q", "홈 화면에 추가"); q.id = "install-title";
    top.appendChild(ic); top.appendChild(q); box.appendChild(top);
    var ol = h("ol", "install-steps");
    steps().forEach(function (s) { var li = h("li"); li.innerHTML = s; ol.appendChild(li); });
    box.appendChild(ol);
    var row = h("div", "confirm-row"), ok = h("button", "btn primary", "확인"); ok.type = "button";
    row.appendChild(ok); box.appendChild(row); ov.appendChild(box);
    function close() { document.removeEventListener("keydown", onKey, true); ov.remove(); btn.focus(); }
    function onKey(e) { if (e.key === "Escape" || e.key === "Enter") { e.preventDefault(); close(); } e.stopPropagation(); }
    ok.onclick = close;
    ov.addEventListener("pointerdown", function (e) { if (e.target === ov) close(); });
    document.addEventListener("keydown", onKey, true);
    document.body.appendChild(ov);
    ok.focus();
  }

  btn.onclick = function () {
    if (deferred && !inApp) {
      var p = deferred; deferred = null;
      p.prompt();
      (p.userChoice || Promise.resolve()).then(refresh, refresh);
    } else guide();
  };

  window.PWA = { button: btn, guide: guide };
})();
