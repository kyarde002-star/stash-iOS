import Foundation

/// The remote's web page, served by the phone at `/`. Self-contained (no outside scripts or
/// fonts), so it works on a network with no internet beyond the cover images.
enum RemotePage {
    static let html = ##"""
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#0b0b0d">
<title>Stash Remote</title>
<style>
  :root { --bg:#0b0b0d; --card:#151518; --raised:#1f1f24; --line:#2a2a30; --text:#f4f4f6; --dim:#9a9aa3; --faint:#62626b; --accent:#e8e8ec; }
  * { box-sizing:border-box; margin:0; padding:0; }
  html, body { height:100%; background:var(--bg); color:var(--text);
    font:15px/1.35 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif; -webkit-font-smoothing:antialiased; }
  button { font:inherit; color:inherit; background:none; border:0; cursor:pointer; }
  input { font:inherit; color:inherit; }
  img { display:block; }
  #glow { position:fixed; inset:-20%; background-size:cover; background-position:center; filter:blur(90px) saturate(1.4);
    opacity:.28; transition:background-image .6s, opacity .6s; pointer-events:none; z-index:0; }
  .app { position:relative; z-index:1; display:grid; grid-template-columns:280px 1fr; grid-template-rows:auto 1fr auto; height:100%; }
  header { grid-column:1 / -1; display:flex; align-items:center; gap:12px; padding:14px 20px; }
  .brand { font-weight:700; font-size:18px; letter-spacing:-.01em; }
  .device { margin-left:auto; display:flex; align-items:center; gap:8px; color:var(--dim); font-size:13px;
    background:rgba(255,255,255,.06); padding:6px 12px; border-radius:999px; }
  .dot { width:8px; height:8px; border-radius:50%; background:#3ddc84; box-shadow:0 0 8px #3ddc84; }
  .dot.off { background:#e5484d; box-shadow:0 0 8px #e5484d; }
  aside { overflow:auto; padding:4px 12px 20px 20px; }
  aside h3, main h3 { font-size:12px; text-transform:uppercase; letter-spacing:.08em; color:var(--faint); margin:8px 0 10px; }
  .pl { display:flex; align-items:center; gap:12px; width:100%; padding:7px 8px; border-radius:10px; text-align:left; }
  .pl:hover, .pl.sel { background:rgba(255,255,255,.07); }
  .pl img, .pl .ph { width:44px; height:44px; border-radius:6px; object-fit:cover; background:var(--raised); flex:none; }
  .pl .t { font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .pl .s { font-size:12px; color:var(--dim); }
  main { overflow:auto; padding:4px 24px 24px 12px; }
  .tabs { display:flex; gap:8px; margin:0 0 16px; position:sticky; top:0; padding:4px 0 10px; background:linear-gradient(var(--bg) 70%, transparent); z-index:2; }
  .tab { padding:7px 16px; border-radius:999px; background:var(--raised); font-weight:600; font-size:14px; }
  .tab.on { background:var(--text); color:#000; }
  .search { display:flex; gap:8px; margin-bottom:14px; }
  .search input { flex:1; background:var(--card); border:1px solid var(--line); border-radius:12px; padding:11px 14px; outline:none; }
  .search input:focus { border-color:#55555e; }
  .row { display:grid; grid-template-columns:28px 44px 1fr auto auto; align-items:center; gap:12px; padding:6px 8px; border-radius:10px; }
  .row:hover { background:rgba(255,255,255,.06); }
  .row .n { color:var(--faint); font-size:13px; text-align:right; font-variant-numeric:tabular-nums; }
  .row img, .row .ph { width:44px; height:44px; border-radius:5px; object-fit:cover; background:var(--raised); }
  .row .t { font-weight:600; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .row .a { font-size:13px; color:var(--dim); white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .row .d { color:var(--dim); font-size:13px; font-variant-numeric:tabular-nums; }
  .acts { display:flex; gap:4px; opacity:0; transition:opacity .15s; }
  .row:hover .acts { opacity:1; }
  .mini { font-size:12px; padding:5px 9px; border-radius:999px; background:var(--raised); color:var(--dim); }
  .mini:hover { color:var(--text); }
  .big { display:flex; gap:10px; margin:0 0 16px; }
  .pill { padding:9px 18px; border-radius:999px; font-weight:600; background:var(--raised); }
  .pill.w { background:var(--text); color:#000; }
  .empty { color:var(--dim); padding:30px 8px; }
  h2 { font-size:26px; letter-spacing:-.02em; margin:2px 0 4px; }
  .sub { color:var(--dim); margin-bottom:14px; }
  footer { grid-column:1 / -1; display:grid; grid-template-columns:minmax(0,1fr) minmax(0,1.4fr) minmax(0,1fr); align-items:center; gap:16px;
    padding:14px 20px calc(14px + env(safe-area-inset-bottom)); background:rgba(14,14,17,.92); backdrop-filter:blur(20px); border-top:1px solid var(--line); }
  .now { display:flex; align-items:center; gap:12px; min-width:0; }
  .now img, .now .ph { width:58px; height:58px; border-radius:8px; object-fit:cover; background:var(--raised); flex:none; box-shadow:0 6px 20px rgba(0,0,0,.4); }
  .now .t { font-weight:700; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .now .a { color:var(--dim); font-size:13px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .now .q { color:var(--faint); font-size:11px; margin-top:2px; }
  .heart { font-size:20px; color:var(--dim); padding:6px; }
  .heart.on { color:#ff5a7a; }
  .ctl { display:flex; flex-direction:column; align-items:center; gap:8px; }
  .btns { display:flex; align-items:center; gap:18px; }
  .btns button { width:36px; height:36px; display:grid; place-items:center; border-radius:50%; color:var(--dim); }
  .btns button:hover { color:var(--text); }
  .btns button.on { color:var(--text); position:relative; }
  .btns button.on::after { content:""; position:absolute; bottom:2px; width:4px; height:4px; border-radius:50%; background:currentColor; }
  .btns .play { width:44px; height:44px; background:var(--text); color:#000 !important; }
  .btns .play:hover { transform:scale(1.05); }
  svg { width:20px; height:20px; fill:currentColor; }
  .play svg { width:22px; height:22px; }
  .bar { display:flex; align-items:center; gap:10px; width:100%; max-width:620px; font-size:12px; color:var(--dim); font-variant-numeric:tabular-nums; }
  .track { position:relative; flex:1; height:16px; cursor:pointer; display:flex; align-items:center; }
  .track .rail { position:absolute; left:0; right:0; height:4px; border-radius:4px; background:rgba(255,255,255,.15); }
  .track .fill { position:absolute; left:0; height:4px; border-radius:4px; background:var(--text); }
  .track:hover .fill { background:#8fd3ff; }
  .track .knob { position:absolute; width:12px; height:12px; border-radius:50%; background:#fff; transform:translateX(-6px); opacity:0; }
  .track:hover .knob { opacity:1; }
  .ctx { justify-self:end; color:var(--dim); font-size:13px; text-align:right; min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  #pair { position:fixed; inset:0; display:none; place-items:center; background:var(--bg); z-index:10; padding:24px; }
  #pair .box { max-width:360px; text-align:center; }
  #pair h1 { font-size:24px; margin-bottom:8px; }
  #pair p { color:var(--dim); margin-bottom:18px; }
  #pair input { width:100%; text-align:center; letter-spacing:.3em; font-size:22px; background:var(--card); border:1px solid var(--line);
    border-radius:12px; padding:12px; outline:none; text-transform:lowercase; }
  #pair button { margin-top:12px; width:100%; }
  #toast { position:fixed; left:50%; bottom:120px; transform:translateX(-50%); background:var(--raised); padding:9px 16px; border-radius:999px;
    font-size:14px; opacity:0; transition:opacity .2s; pointer-events:none; z-index:5; }
  @media (max-width: 820px) {
    .app { grid-template-columns:1fr; }
    aside { display:none; }
    aside.show { display:block; grid-row:2; }
    main { padding:4px 14px 20px; }
    footer { grid-template-columns:1fr; gap:10px; }
    .ctx { display:none; }
    .acts { opacity:1; }
    .row { grid-template-columns:44px 1fr auto; }
    .row .n, .row .d { display:none; }
  }
</style>
</head>
<body>
<div id="glow"></div>
<div class="app">
  <header>
    <div class="brand">Stash Remote</div>
    <div class="device"><span class="dot off" id="dot"></span><span id="devname">Connecting…</span></div>
  </header>
  <aside id="side">
    <h3>Your playlists</h3>
    <div id="lists"><div class="empty">Loading…</div></div>
  </aside>
  <main>
    <div class="tabs">
      <button class="tab on" data-tab="queue">Queue</button>
      <button class="tab" data-tab="search">Search</button>
      <button class="tab" data-tab="lists" id="listsTab">Playlists</button>
    </div>
    <section id="view"></section>
  </main>
  <footer>
    <div class="now">
      <div class="ph" id="art"></div>
      <div style="min-width:0">
        <div class="t" id="title">Nothing playing</div>
        <div class="a" id="artist">Start something on your phone, or pick a playlist here.</div>
        <div class="q" id="quality"></div>
      </div>
      <button class="heart" id="like" title="Like">♡</button>
    </div>
    <div class="ctl">
      <div class="btns">
        <button id="shuffle" title="Shuffle"><svg viewBox="0 0 24 24"><path d="M17 3l4 4-4 4V8h-2.6l-3 3.5-1.3-1.5L13.5 6H17V3zM3 6h4.5l9 10H17v-3l4 4-4 4v-3h-1.4l-9-10H3V6zm0 10h3.6l2.2-2.6 1.3 1.5L7.5 18H3v-2z"/></svg></button>
        <button id="prev" title="Previous"><svg viewBox="0 0 24 24"><path d="M6 5h2v14H6zM20 5v14L9 12z"/></svg></button>
        <button id="toggle" class="play" title="Play/Pause"><svg viewBox="0 0 24 24" id="playIcon"><path d="M8 5v14l11-7z"/></svg></button>
        <button id="next" title="Next"><svg viewBox="0 0 24 24"><path d="M16 5h2v14h-2zM4 5l11 7-11 7z"/></svg></button>
        <button id="repeat" title="Repeat"><svg viewBox="0 0 24 24"><path d="M7 7h10v3l4-4-4-4v3H5v6h2V7zm10 10H7v-3l-4 4 4 4v-3h12v-6h-2v4z"/></svg></button>
      </div>
      <div class="bar">
        <span id="pos">0:00</span>
        <div class="track" id="seek"><div class="rail"></div><div class="fill" id="fill"></div><div class="knob" id="knob"></div></div>
        <span id="dur">0:00</span>
      </div>
    </div>
    <div class="ctx" id="ctx"></div>
  </footer>
</div>
<div id="pair"><div class="box">
  <h1>Pair with Stash</h1>
  <p>Enter the 6-character code from Stash › Settings › Remote control.</p>
  <input id="code" maxlength="6" autocomplete="off" autocapitalize="off" spellcheck="false">
  <button class="pill w" id="pairBtn">Connect</button>
</div></div>
<div id="toast"></div>
<script>
const $ = s => document.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
const clock = t => { t = Math.max(0, Math.floor(t || 0)); return Math.floor(t / 60) + ":" + String(t % 60).padStart(2, "0"); };
const img = (u, cls) => u ? `<img src="${esc(u)}" loading="lazy" ${cls ? `class="${cls}"` : ""} alt="">` : `<div class="ph"></div>`;

// Pairing code: from the link (?k=) the first time, then remembered in this browser.
const params = new URLSearchParams(location.search);
if (params.get("k")) { localStorage.setItem("stashKey", params.get("k")); history.replaceState(null, "", "/"); }
let key = localStorage.getItem("stashKey") || "";

let state = null, stamp = 0, tab = "queue", results = [], openList = null, dragging = false, failures = 0;

async function api(path, body) {
  const res = await fetch(path, {
    method: body ? "POST" : "GET",
    headers: { "X-Stash-Key": key, "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (res.status === 401) { showPair(); throw new Error("pair"); }
  if (!res.ok) throw new Error((await res.json().catch(() => ({}))).error || res.status);
  return res.json();
}

function toast(text) {
  const t = $("#toast"); t.textContent = text; t.style.opacity = 1;
  clearTimeout(toast.timer); toast.timer = setTimeout(() => t.style.opacity = 0, 1800);
}

function showPair() { $("#pair").style.display = "grid"; $("#code").focus(); }
$("#pairBtn").onclick = () => { key = $("#code").value.trim().toLowerCase(); localStorage.setItem("stashKey", key); $("#pair").style.display = "none"; poll(); loadLists(); };
$("#code").onkeydown = e => { if (e.key === "Enter") $("#pairBtn").click(); };

async function cmd(action, value) {
  try { apply(await api("/api/cmd", { action, value })); } catch (e) { if (e.message !== "pair") toast("Couldn't reach your phone"); }
}

function apply(s) {
  state = s; stamp = performance.now(); failures = 0;
  $("#dot").classList.remove("off");
  $("#devname").textContent = "Playing on " + (s.device || "your phone");
  const c = s.current;
  $("#title").textContent = c ? c.title : "Nothing playing";
  $("#artist").textContent = c ? c.artist : "Start something on your phone, or pick a playlist here.";
  $("#quality").textContent = c ? (c.quality || "") : "";
  const art = $("#art");
  const want = c && c.art ? c.art : "";
  if (art.dataset.src !== want) {
    art.outerHTML = want ? `<img id="art" src="${esc(want)}" data-src="${esc(want)}" alt="">` : `<div class="ph" id="art" data-src=""></div>`;
    $("#glow").style.backgroundImage = want ? `url("${want.replace(/"/g, "%22")}")` : "none";
  }
  $("#like").textContent = c && c.liked ? "♥" : "♡";
  $("#like").classList.toggle("on", !!(c && c.liked));
  $("#playIcon").innerHTML = s.playing ? '<path d="M7 5h4v14H7zM13 5h4v14h-4z"/>' : '<path d="M8 5v14l11-7z"/>';
  $("#shuffle").classList.toggle("on", s.shuffle);
  $("#repeat").classList.toggle("on", s.repeat !== "off");
  $("#repeat").title = "Repeat: " + s.repeat;
  $("#repeat").style.opacity = s.repeat === "one" ? 1 : "";
  $("#ctx").textContent = s.context ? "Playing from " + s.context : "";
  document.title = c ? `${c.title} · ${c.artist}` : "Stash Remote";
  if (tab === "queue") renderQueue();
}

function position() {
  if (!state) return 0;
  const p = state.position + (state.playing ? (performance.now() - stamp) / 1000 : 0);
  return Math.min(p, state.duration || p);
}

function frame() {
  if (state && !dragging) {
    const d = state.duration || 0, p = position();
    $("#pos").textContent = clock(p); $("#dur").textContent = clock(d);
    const pct = d ? (p / d) * 100 : 0;
    $("#fill").style.width = pct + "%"; $("#knob").style.left = pct + "%";
  }
  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);

async function poll() {
  clearTimeout(poll.timer);
  if (key) {
    try { apply(await api("/api/state")); }
    catch (e) {
      if (e.message !== "pair" && ++failures > 2) {
        $("#dot").classList.add("off");
        $("#devname").textContent = "Can't reach your phone. Is Stash open on the same Wi-Fi?";
      }
    }
  } else { showPair(); return; }
  poll.timer = setTimeout(poll, document.hidden ? 5000 : 1000);
}
document.addEventListener("visibilitychange", () => { if (!document.hidden) poll(); });

// Seeking: click or drag along the bar.
const seekEl = $("#seek");
function seekTo(e) {
  const r = seekEl.getBoundingClientRect();
  const x = ((e.touches ? e.touches[0].clientX : e.clientX) - r.left) / r.width;
  return Math.max(0, Math.min(1, x)) * (state ? state.duration : 0);
}
seekEl.addEventListener("pointerdown", e => {
  if (!state || !state.duration) return;
  dragging = true; seekEl.setPointerCapture(e.pointerId);
  const show = t => { const pct = (t / state.duration) * 100; $("#fill").style.width = pct + "%"; $("#knob").style.left = pct + "%"; $("#pos").textContent = clock(t); };
  show(seekTo(e));
  seekEl.onpointermove = ev => show(seekTo(ev));
  seekEl.onpointerup = ev => { dragging = false; seekEl.onpointermove = null; cmd("seek", seekTo(ev)); };
});

$("#toggle").onclick = () => cmd("toggle");
$("#next").onclick = () => cmd("next");
$("#prev").onclick = () => cmd("prev");
$("#shuffle").onclick = () => cmd("shuffle");
$("#repeat").onclick = () => cmd("repeat");
$("#like").onclick = () => cmd("like");
document.addEventListener("keydown", e => {
  if (e.target.tagName === "INPUT") return;
  if (e.code === "Space") { e.preventDefault(); cmd("toggle"); }
  if (e.key === "ArrowRight" && e.shiftKey) cmd("next");
  if (e.key === "ArrowLeft" && e.shiftKey) cmd("prev");
});

// Tabs
document.querySelectorAll(".tab").forEach(b => b.onclick = () => {
  tab = b.dataset.tab;
  document.querySelectorAll(".tab").forEach(x => x.classList.toggle("on", x === b));
  render();
});
function render() {
  if (tab === "queue") renderQueue();
  else if (tab === "search") renderSearch();
  else renderLists();
}

function renderQueue() {
  const v = $("#view");
  if (!state) { v.innerHTML = `<div class="empty">Connecting…</div>`; return; }
  const up = state.upNext || [];
  let html = `<h3>Up next</h3>`;
  if (!up.length) html += `<div class="empty">Nothing queued after this song.</div>`;
  html += up.map((t, i) => `
    <div class="row">
      <div class="n">${i + 1}</div>${img(t.art)}
      <div style="min-width:0"><div class="t">${esc(t.title)}</div><div class="a">${esc(t.artist)}</div></div>
      <div class="acts"><button class="mini" onclick="cmd('jump', ${i})">Play</button><button class="mini" onclick="cmd('remove', ${i})">Remove</button></div>
      <div></div>
    </div>`).join("");
  if (v.dataset.html !== html) { v.innerHTML = html; v.dataset.html = html; }
}

function renderSearch() {
  const v = $("#view"); v.dataset.html = "";
  v.innerHTML = `
    <form class="search" id="sform"><input id="q" placeholder="Search songs" autocomplete="off"><button class="pill w">Search</button></form>
    <div id="results">${results.length ? "" : `<div class="empty">Search YouTube Music and play it on your phone.</div>`}</div>`;
  if (results.length) showResults();
  const q = $("#q"); q.value = renderSearch.last || ""; q.focus();
  $("#sform").onsubmit = async e => {
    e.preventDefault();
    renderSearch.last = q.value;
    $("#results").innerHTML = `<div class="empty">Searching…</div>`;
    try { results = (await api("/api/search?q=" + encodeURIComponent(q.value))).results; showResults(); }
    catch { $("#results").innerHTML = `<div class="empty">Search didn't work. Try again.</div>`; }
  };
}
function showResults() {
  $("#results").innerHTML = results.length ? results.map(r => `
    <div class="row">
      <div class="n">${r.i + 1}</div>${img(r.art)}
      <div style="min-width:0"><div class="t">${esc(r.title)}</div><div class="a">${esc(r.artist)}${r.album ? " · " + esc(r.album) : ""}</div></div>
      <div class="acts">
        <button class="mini" onclick="playSearch(${r.i}, 'now')">Play</button>
        <button class="mini" onclick="playSearch(${r.i}, 'next')">Next</button>
        <button class="mini" onclick="playSearch(${r.i}, 'queue')">Queue</button>
      </div>
      <div class="d">${r.duration ? clock(r.duration) : ""}</div>
    </div>`).join("") : `<div class="empty">No results.</div>`;
}
async function playSearch(i, mode) {
  try { apply(await api("/api/play-search", { i, mode })); toast(mode === "now" ? "Playing" : mode === "next" ? "Plays next" : "Added to queue"); }
  catch { toast("Couldn't reach your phone"); }
}

let lists = [];
async function loadLists() {
  try { lists = await api("/api/playlists"); } catch { lists = []; }
  $("#lists").innerHTML = lists.length ? lists.map(listButton).join("") : `<div class="empty">No playlists yet.</div>`;
  if (tab === "lists") renderLists();
}
function listButton(p) {
  return `<button class="pl ${openList === p.key ? "sel" : ""}" onclick="openPlaylist('${esc(p.key)}')">${p.art ? `<img src="${esc(p.art)}" loading="lazy" alt="">` : `<div class="ph"></div>`}
    <div style="min-width:0"><div class="t">${esc(p.name)}</div><div class="s">${p.count} songs</div></div></button>`;
}
function renderLists() {
  const v = $("#view"); v.dataset.html = "";
  v.innerHTML = lists.length ? lists.map(listButton).join("") : `<div class="empty">No playlists yet.</div>`;
}
async function openPlaylist(k) {
  openList = k;
  document.querySelectorAll(".pl").forEach(b => b.classList.toggle("sel", b.getAttribute("onclick").includes(`'${k}'`)));
  tab = "playlist";
  document.querySelectorAll(".tab").forEach(x => x.classList.remove("on"));
  const v = $("#view"); v.dataset.html = "";
  v.innerHTML = `<div class="empty">Loading…</div>`;
  try {
    const p = await api("/api/playlist?key=" + encodeURIComponent(k));
    v.innerHTML = `
      <h2>${esc(p.name)}</h2><div class="sub">${p.tracks.length} songs</div>
      <div class="big"><button class="pill w" onclick="playList('${esc(k)}', false, 0)">Play</button><button class="pill" onclick="playList('${esc(k)}', true)">Shuffle</button></div>
      ${p.tracks.map((t, i) => `
        <div class="row" ondblclick="playList('${esc(k)}', false, ${i})">
          <div class="n">${i + 1}</div>${img(t.art)}
          <div style="min-width:0"><div class="t">${esc(t.title)}</div><div class="a">${esc(t.artist)}</div></div>
          <div class="acts"><button class="mini" onclick="playList('${esc(k)}', false, ${i})">Play</button></div>
          <div class="d">${t.duration ? clock(t.duration) : ""}</div>
        </div>`).join("")}`;
  } catch { v.innerHTML = `<div class="empty">Couldn't open this playlist.</div>`; }
}
async function playList(k, shuffle, index) {
  try { apply(await api("/api/play-playlist", { key: k, shuffle, index: index || 0 })); toast(shuffle ? "Shuffling" : "Playing"); }
  catch { toast("Couldn't reach your phone"); }
}

if (key) { poll(); loadLists(); } else { showPair(); }
render();
</script>
</body>
</html>
"""##
}
