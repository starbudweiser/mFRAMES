// mREVIEW — client navigateur : même protocole chiffré que l'app cliente (trames AES-GCM sur WebSocket), copie locale complète, retours hors ligne.
"use strict";
const $ = (id) => document.getElementById(id);
const UP = (s) => String(s).toUpperCase();
const hex = (b) => Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
const uuidOf = (b) => { const h = hex(b); return UP(`${h.slice(0,8)}-${h.slice(8,12)}-${h.slice(12,16)}-${h.slice(16,20)}-${h.slice(20)}`); };
const b64 = (u8) => { let s = ""; u8.forEach((c) => (s += String.fromCharCode(c))); return btoa(s); };
const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
const b64url = (s) => unb64(s.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((s.length + 3) % 4));
// identifiant au format UUID (le prestataire le relit comme tel) ; randomUUID n'existe pas sur une page http
const newId = () => { if (crypto.randomUUID) return UP(crypto.randomUUID()); const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128; return uuidOf(b); };
const dec = new TextDecoder(), enc = new TextEncoder();
// le stockage peut être refusé (navigation privée) ou plein : la review continue sans lui
const load = (k) => { try { return localStorage.getItem(k); } catch (e) { return null; } };
const save = (k, v) => { try { localStorage.setItem(k, v); } catch (e) { /* sans copie locale des retours */ } };

// ---------- langue : celle du navigateur (première langue préférée prise en charge), sinon l'anglais ; « lang=fr|en|es|it » dans le lien pour les essais ----------
const I18N = {
  fr: { prevPage: "Page précédente (←)", nextPage: "Page suivante (→)", page: "p.", pdfNoView: "Ce navigateur n'affiche pas les PDF dans la page. Ouvrez le document, puis écrivez vos retours ici en précisant la page.", join: "Ouvrez le lien d'invitation reçu de votre prestataire.", follow: "Suivez-moi", waiting: "En attente du média…", pin: "Épingle", zone: "Zone", feedback: "Retours",
        openCount: "{0} ouverts", placeholder: "Répondre ou annoter…", send: "Envoyer", askName: "Votre nom (visible de votre prestataire)", defaultName: "Client", enter: "Rejoindre",
        lost: "Connexion perdue : vos retours sont conservés, nouvelle tentative…", synced: "Synchronisé", offline: "hors ligne", localCopy: "Copie locale {0} %",
        you: "Vous", open: "Ouvert", resolved: "Résolu", delete: "Supprimer", version: "Version affichée", play: "Lecture / pause (Espace)", frameBack: "Image précédente (←)", frameFwd: "Image suivante (→)", mute: "Couper le son", fullscreen: "Plein écran",
        pdfNote: "Les épingles ne sont pas disponibles sur un PDF dans le navigateur : écrivez vos retours en précisant la page.", pdfOpen: "Ouvrir le PDF", badlink: "Ce lien est incomplet. Demandez à votre prestataire de vous le renvoyer.",
        k_video: "Vidéo", k_audio: "Audio", k_image: "Image", k_pdf: "PDF", k_design: "Maquette" },
  en: { prevPage: "Previous page (←)", nextPage: "Next page (→)", page: "p.", pdfNoView: "This browser can't show PDFs inside the page. Open the document, then write your feedback here and mention the page.", join: "Open the invitation link you received from your provider.", follow: "Follow me", waiting: "Waiting for the media…", pin: "Pin", zone: "Zone", feedback: "Feedback",
        openCount: "{0} open", placeholder: "Reply or annotate…", send: "Send", askName: "Your name (visible to your provider)", defaultName: "Client", enter: "Join",
        lost: "Connection lost: your feedback is kept, reconnecting…", synced: "Synced", offline: "offline", localCopy: "Local copy {0}%",
        you: "You", open: "Open", resolved: "Resolved", delete: "Delete", version: "Version shown", play: "Play / pause (Space)", frameBack: "Previous frame (←)", frameFwd: "Next frame (→)", mute: "Mute", fullscreen: "Full screen",
        pdfNote: "Pins are not available on a PDF in the browser: write your feedback and mention the page.", pdfOpen: "Open the PDF", badlink: "This link is incomplete. Ask your provider to send it again.",
        k_video: "Video", k_audio: "Audio", k_image: "Image", k_pdf: "PDF", k_design: "Design file" },
  es: { prevPage: "Página anterior (←)", nextPage: "Página siguiente (→)", page: "pág.", pdfNoView: "Este navegador no muestra PDF dentro de la página. Abre el documento y escribe aquí tus comentarios indicando la página.", join: "Abre el enlace de invitación recibido de tu proveedor.", follow: "Sígueme", waiting: "Esperando el archivo…", pin: "Chincheta", zone: "Zona", feedback: "Comentarios",
        openCount: "{0} abiertos", placeholder: "Responder o anotar…", send: "Enviar", askName: "Tu nombre (visible para tu proveedor)", defaultName: "Cliente", enter: "Entrar",
        lost: "Conexión perdida: tus comentarios se conservan, reconectando…", synced: "Sincronizado", offline: "sin conexión", localCopy: "Copia local {0} %",
        you: "Tú", open: "Abierto", resolved: "Resuelto", delete: "Eliminar", version: "Versión mostrada", play: "Reproducir / pausa (Espacio)", frameBack: "Fotograma anterior (←)", frameFwd: "Fotograma siguiente (→)", mute: "Silenciar", fullscreen: "Pantalla completa",
        pdfNote: "En un PDF no hay chinchetas en el navegador: escribe tus comentarios indicando la página.", pdfOpen: "Abrir el PDF", badlink: "Este enlace está incompleto. Pide a tu proveedor que lo reenvíe.",
        k_video: "Vídeo", k_audio: "Audio", k_image: "Imagen", k_pdf: "PDF", k_design: "Maqueta" },
  it: { prevPage: "Pagina precedente (←)", nextPage: "Pagina successiva (→)", page: "pag.", pdfNoView: "Questo browser non mostra i PDF nella pagina. Apri il documento, poi scrivi qui i commenti indicando la pagina.", join: "Apri il link d'invito ricevuto dal tuo fornitore.", follow: "Seguimi", waiting: "In attesa del file…", pin: "Spilla", zone: "Area", feedback: "Commenti",
        openCount: "{0} aperti", placeholder: "Rispondi o annota…", send: "Invia", askName: "Il tuo nome (visibile al tuo fornitore)", defaultName: "Cliente", enter: "Entra",
        lost: "Connessione persa: i tuoi commenti sono conservati, riconnessione…", synced: "Sincronizzato", offline: "offline", localCopy: "Copia locale {0}%",
        you: "Tu", open: "Aperto", resolved: "Risolto", delete: "Elimina", version: "Versione mostrata", play: "Riproduci / pausa (Spazio)", frameBack: "Fotogramma precedente (←)", frameFwd: "Fotogramma successivo (→)", mute: "Muto", fullscreen: "Schermo intero",
        pdfNote: "Su un PDF le spille non sono disponibili nel browser: scrivi i commenti indicando la pagina.", pdfOpen: "Apri il PDF", badlink: "Il link è incompleto. Chiedi al fornitore di inviarlo di nuovo.",
        k_video: "Video", k_audio: "Audio", k_image: "Immagine", k_pdf: "PDF", k_design: "Bozzetto" },
};
const frag = new URLSearchParams(location.hash.slice(1));
const LANG = (() => {
  const forced = frag.get("lang");
  if (forced && I18N[forced]) return forced;
  for (const l of (navigator.languages && navigator.languages.length ? navigator.languages : [navigator.language || "en"])) { const c = String(l).slice(0, 2).toLowerCase(); if (I18N[c]) return c; }
  return "en";
})();
const T = (k, ...a) => a.reduce((s, v, i) => s.replace("{" + i + "}", v), I18N[LANG][k] || I18N.en[k] || k);
document.documentElement.lang = LANG;
for (const el of document.querySelectorAll("[data-i18n]")) el.textContent = T(el.dataset.i18n);
for (const el of document.querySelectorAll("[data-i18n-title]")) { el.title = T(el.dataset.i18nTitle); el.setAttribute("aria-label", el.title); }
for (const el of document.querySelectorAll("[data-i18n-ph]")) { el.placeholder = T(el.dataset.i18nPh); el.setAttribute("aria-label", el.placeholder); }

const COLORS = ["#5e5ce6", "#c77800", "#d92d20", "#0e7c95", "#9333c7", "#c2255c"];
const ICON = {
  video: '<svg viewBox="0 0 24 24"><rect x="4" y="5" width="16" height="14" rx="2"/><path d="M8 5v14M16 5v14M4 12h16"/></svg>',
  image: '<svg viewBox="0 0 24 24"><rect x="4" y="5" width="16" height="14" rx="2"/><path d="M5 17l5-5 4 4 2-2 3 3"/><circle cx="15" cy="9" r="1.3"/></svg>',
  pdf: '<svg viewBox="0 0 24 24"><path d="M7 3h7l4 4v14H7zM10 12h5M10 16h5"/></svg>',
  audio: '<svg viewBox="0 0 24 24"><path d="M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4"/></svg>',
  design: '<svg viewBox="0 0 24 24"><path d="M12 3l9 5-9 5-9-5zM3 13l9 5 9-5"/></svg>',
  play: '<svg viewBox="0 0 24 24"><path class="f" d="M7 5v14l12-7z"/></svg>',
  pause: '<svg viewBox="0 0 24 24"><path class="f" d="M7 5h3.6v14H7zM13.4 5H17v14h-3.6z"/></svg>',
  sound: '<svg viewBox="0 0 24 24"><path class="f" d="M4 9h4l5-4v14l-5-4H4z"/><path d="M16 9a4 4 0 0 1 0 6M18.5 6.5a8 8 0 0 1 0 11"/></svg>',
  muted: '<svg viewBox="0 0 24 24"><path class="f" d="M4 9h4l5-4v14l-5-4H4z"/><path d="M16 9l5 6M21 9l-5 6"/></svg>',
};

const S = { key: null, ws: null, sendN: 0, recvN: 0, inbox: Promise.resolve(), outbox: Promise.resolve(), code: "", me: null, ops: new Map(), annotations: new Map(), born: new Map(), messages: new Map(), clock: 0, seq: 0,
            projects: [], offers: new Map(), chunks: new Map(), files: new Map(), progress: new Map(), requested: new Set(), shared: null, hostHave: null,
            versionID: null, page: 0, pages: 0, tool: "pin", selected: null, attempt: 0, cursor: null, drag: null, persistTimer: 0, bannerTimer: 0 };

// ---------- invitation ----------
if (!frag.get("c") || !frag.get("k")) {
  $("join").classList.remove("hidden");
  if (location.hash.length > 1 && !frag.get("lang")) $("joinmsg").textContent = T("badlink");
} else {
  S.code = frag.get("c");
  const saved = (() => { try { return JSON.parse(load("mreview:author:" + S.code)); } catch (e) { return null; } })();
  if (saved) start(saved);
  else {          // une question dans la page (les fenêtres « prompt » sont bloquées par certains navigateurs)
    $("join").classList.remove("hidden"); $("joinmsg").classList.add("hidden"); $("who").classList.remove("hidden");
    $("name").value = load("mreview:name") || ""; $("name").focus();
    $("who").onsubmit = (e) => { e.preventDefault(); const name = $("name").value.trim() || T("defaultName"); save("mreview:name", name); start({ id: "WEB-" + newId(), name, colorIndex: Math.floor(Math.random() * 6) }); };
  }
}
window.addEventListener("hashchange", () => location.reload());

async function start(me) {
  try { S.key = await MFCrypto.deriveKey(b64url(frag.get("k")), S.code); } catch (e) { $("join").classList.remove("hidden"); $("who").classList.add("hidden"); $("joinmsg").classList.remove("hidden"); $("joinmsg").textContent = T("badlink"); return; }
  S.me = me; save("mreview:author:" + S.code, JSON.stringify(me));
  let stored = []; try { stored = JSON.parse(load("mreview:ops:" + S.code) || "[]"); } catch (e) { stored = []; }
  for (const op of stored) { S.ops.set(op.id, op); S.clock = Math.max(S.clock, op.lamport); if (op.author === S.me.id) S.seq = Math.max(S.seq, op.seq); apply(op); }
  $("join").classList.add("hidden"); $("app").classList.remove("hidden"); setPeer(false); render(); connect();
}

// ---------- transport : les messages sont ouverts et envoyés un par un, dans l'ordre (le compteur anti-rejeu l'exige) ----------
function connect() {
  const ws = new WebSocket(`${location.protocol === "https:" ? "wss" : "ws"}://${location.host}/ws`);
  ws.binaryType = "arraybuffer"; S.ws = ws; S.sendN = 0; S.recvN = 0; S.inbox = Promise.resolve(); S.outbox = Promise.resolve(); S.requested.clear(); S.hostHave = null;
  ws.onopen = () => { send({ hello: { _0: { peer: { name: S.me.name, role: "client", authorID: S.me.id }, have: have() } } }); };
  ws.onmessage = (e) => { S.inbox = S.inbox.then(() => receive(ws, new Uint8Array(e.data))).catch((err) => { console.error(err); ws.close(); }); };
  ws.onclose = () => {
    if (S.ws !== ws) return;
    banner(T("lost"), false); setPeer(false); S.attempt++; setTimeout(connect, Math.min(1000 * 2 ** Math.min(S.attempt - 1, 4), 15000));
  };
}
async function receive(ws, data) {
  if (S.ws !== ws || ws.readyState !== 1) return;
  const plain = await MFCrypto.open(S.key, data);
  if (!plain || plain.length < 9) { ws.close(); return; }
  const dv = new DataView(plain.buffer, plain.byteOffset + 1, 8), n = dv.getUint32(0) * 4294967296 + dv.getUint32(4);   // compteur 64 bits lu en deux moitiés : getBigUint64 manque aux tablettes anciennes
  if (n !== S.recvN + 1) { ws.close(); return; }
  S.recvN = n;
  const body = plain.subarray(9);
  if (plain[0] === 0) onWire(JSON.parse(dec.decode(body)));
  else if (plain[0] === 1 && body.length >= 20) onChunk(uuidOf(body.subarray(0, 16)), new DataView(body.buffer, body.byteOffset + 16, 4).getUint32(0), body.subarray(20));
}
function send(wire) {
  const ws = S.ws; if (!ws || ws.readyState !== 1) return;
  const body = enc.encode(JSON.stringify(wire)), plain = new Uint8Array(9 + body.length);
  plain[0] = 0; { const dv = new DataView(plain.buffer), n = ++S.sendN; dv.setUint32(1, Math.floor(n / 4294967296)); dv.setUint32(5, n >>> 0); } plain.set(body, 9);
  S.outbox = S.outbox.then(async () => { const f = await MFCrypto.seal(S.key, plain); if (S.ws === ws && ws.readyState === 1) ws.send(f); });
}

// ---------- protocole ----------
function have() { const h = {}; for (const o of S.ops.values()) h[o.author] = Math.max(h[o.author] || 0, o.seq); return h; }
function onWire(w) {
  const [kind] = Object.keys(w), v = w[kind] && w[kind]._0;
  if (kind === "hello") {
    S.attempt = 0; banner(T("synced"), true, 1500); setPeer(true, v.peer.name); S.hostHave = v.have; sendMissing();
  } else if (kind === "ops") { let n = 0; for (const o of v) n += receiveOp(o) ? 1 : 0; if (n) { persist(); render(); } }
  else if (kind === "projects") { onProjects(v); sendMissing(); }
  else if (kind === "cursor") onCursor(v);
  else if (kind === "fileDone") finishFile(UP(v));
  else if (kind === "bye") S.ws.close();
}
// retours écrits hors ligne : envoyés dès que l'on sait ce que la session partage
function sendMissing() {
  if (!S.hostHave || !S.shared) return;
  const h = S.hostHave; S.hostHave = null;
  const missing = [...S.ops.values()].filter((o) => o.seq > (h[o.author] || 0) && S.shared.has(versionOf(o)));
  if (missing.length) send({ ops: { _0: missing.map(wireOp) } });
}
const decodeOp = (o) => JSON.parse(dec.decode(unb64(o.payload)));
const versionOf = (o) => { try { return UP(decodeOp(o).versionID); } catch (e) { return ""; } };
const wireOp = (o) => ({ id: o.id, author: o.author, seq: o.seq, lamport: o.lamport, kind: o.kind, payload: o.payload });
function receiveOp(o) { o.id = UP(o.id); if (S.ops.has(o.id)) return false; S.ops.set(o.id, o); S.clock = Math.max(S.clock, o.lamport); apply(o); return true; }
function apply(o) {
  let v; try { v = decodeOp(o); v.id = UP(v.id); v.versionID = UP(v.versionID); } catch (e) { return; }
  if (v.annotationID) v.annotationID = UP(v.annotationID);
  if (o.kind === "annotation") S.born.set(v.id, Math.min(S.born.has(v.id) ? S.born.get(v.id) : v.lamport, v.lamport));
  const map = o.kind === "annotation" ? S.annotations : S.messages, old = map.get(v.id);
  if (!old || old.lamport < v.lamport || (old.lamport === v.lamport && old.id < v.id)) map.set(v.id, v);
}
function persist() { clearTimeout(S.persistTimer); S.persistTimer = setTimeout(flush, 300); }
function flush() { clearTimeout(S.persistTimer); if (S.me) save("mreview:ops:" + S.code, JSON.stringify([...S.ops.values()])); }
window.addEventListener("pagehide", flush);
function record(kind, value) {
  S.clock++; S.seq++; value.lamport = S.clock;
  const op = { id: newId(), author: S.me.id, seq: S.seq, lamport: S.clock, kind, payload: b64(enc.encode(JSON.stringify(value))) };
  S.ops.set(op.id, op); flush(); apply(op); render();
  send({ ops: { _0: [wireOp(op)] } });
}
const iso = () => new Date().toISOString().replace(/\.\d+Z$/, "Z");

// ---------- projets et fichiers ----------
function onProjects(infos) {
  S.projects = infos.map((p) => ({ ...p, id: UP(p.id), versions: p.versions.map((v) => ({ ...v, id: UP(v.id), file: v.file && { ...v.file, versionID: UP(v.file.versionID) } })).sort((a, b) => a.number - b.number) }));
  const all = S.projects.flatMap((p) => p.versions);
  const added = S.shared ? all.filter((v) => !S.shared.has(v.id)) : [];
  S.shared = new Set(all.map((v) => v.id));
  if (!S.versionID || !S.shared.has(S.versionID)) S.versionID = latest();
  else if (added.length && $("follow").checked) S.versionID = added[added.length - 1].id;     // nouvelle version du prestataire
  if (S.cursor && $("follow").checked && S.shared.has(UP(S.cursor.versionID || ""))) S.versionID = UP(S.cursor.versionID);
  for (const v of all) {
    const f = v.file; if (!f) continue;
    const old = S.offers.get(v.id);
    if (old && old.sha256 !== f.sha256) { if (S.files.has(v.id)) { BLOBS.delete(S.files.get(v.id)); URL.revokeObjectURL(S.files.get(v.id)); } S.files.delete(v.id); S.chunks.delete(v.id); S.requested.delete(v.id); }   // le prestataire a refait ce fichier
    S.offers.set(v.id, f);
    if (S.files.has(v.id) || S.requested.has(v.id)) continue;
    if (!S.chunks.has(v.id)) S.chunks.set(v.id, []);
    S.requested.add(v.id); send({ fileRequest: { _0: { versionID: v.id, fromChunk: S.chunks.get(v.id).length } } });   // reprise après coupure
  }
  render();
}
const latest = () => { const p = S.projects[0]; return p && p.versions.length ? p.versions[p.versions.length - 1].id : null; };
function onChunk(id, idx, data) {
  const list = S.chunks.get(id), offer = S.offers.get(id);
  if (!list || !offer || idx !== list.length || list.length * offer.chunkSize >= offer.size) return;      // seulement le bloc suivant : un doublon après reprise est ignoré
  list.push(data.slice());
  S.progress.set(id, Math.min(1, list.length * offer.chunkSize / Math.max(offer.size, 1)));
  if (id === S.versionID) showProgress();
}
function showProgress() {
  const p = S.progress.get(S.versionID);
  $("prog").style.width = (p || 0) * 100 + "%";
  $("progtxt").textContent = p == null ? T("waiting") : T("localCopy", Math.round(p * 100));
  const c = $("copy"); c.classList.toggle("hidden", p == null); c.textContent = p == null ? "" : T("localCopy", Math.round(p * 100));
}
async function finishFile(id) {
  const offer = S.offers.get(id), list = S.chunks.get(id); if (!offer || !list) return;
  const size = list.reduce((n, c) => n + c.length, 0);
  const sum = size === offer.size ? hex(await MFCrypto.sha256Chunks(list)) : "";
  S.requested.delete(id);
  if (sum !== offer.sha256) { S.chunks.set(id, []); S.requested.add(id); send({ fileRequest: { _0: { versionID: id, fromChunk: 0 } } }); return; }   // copie altérée : on repart de zéro
  const ext = offer.name.split(".").pop().toLowerCase();
  const type = { mp4: "video/mp4", m4a: "audio/mp4", jpg: "image/jpeg", jpeg: "image/jpeg", png: "image/png", pdf: "application/pdf" }[ext] || "application/octet-stream";
  { const blob = new Blob(list, { type }), u = URL.createObjectURL(blob); S.files.set(id, u); BLOBS.set(u, blob); } S.progress.set(id, 1); S.chunks.delete(id);
  render();
}
function onCursor(c) {
  S.cursor = c; if (!$("follow").checked) return;
  if (c.versionID && S.shared && S.shared.has(UP(c.versionID)) && UP(c.versionID) !== S.versionID) { S.versionID = UP(c.versionID); S.selected = null; render(); }
  if (c.page != null && PDF.doc && c.page !== S.page && c.page < S.pages) gotoPage(c.page);
  const v = video(); if (!v) return;
  if (Math.abs(v.currentTime - c.time) > (c.playing ? 0.4 : 0.02)) v.currentTime = c.time;
  if (c.playing && v.paused) play(v); else if (!c.playing && !v.paused) v.pause();
}
// un navigateur refuse la lecture sonore sans geste de l'utilisateur : on suit alors sans le son
function play(v) { v.play().catch(() => { v.muted = true; v.play().catch(() => {}); updatePlayer(); }); }

// ---------- affichage ----------
function banner(t, ok, ms) { const b = $("banner"); clearTimeout(S.bannerTimer); b.textContent = t; b.className = "banner" + (ok ? " ok" : ""); if (ms) S.bannerTimer = setTimeout(() => b.classList.add("hidden"), ms); }
function setPeer(on, name) { $("peerdot").className = "dot" + (on ? " on" : ""); $("peername").textContent = on ? name : T("offline"); }
const curVersion = () => { for (const p of S.projects) for (const v of p.versions) if (v.id === S.versionID) return { p, v }; return null; };
const video = () => document.querySelector("#stage video, #stage audio");     // le lecteur, image ou son
const nameOf = (cv) => ((cv.v.file && cv.v.file.name) || "").toLowerCase();
const fps = () => { const o = S.offers.get(S.versionID); return (o && o.fps > 1 && o.fps < 1000) ? o.fps : 25; };
const annotationsOf = (id) => [...S.annotations.values()].filter((a) => a.versionID === id && !a.deleted);
// numéros identiques à ceux du prestataire : rang de création
const numbersOf = (id) => new Map(annotationsOf(id).sort((a, b) => String(a.created).localeCompare(String(b.created)) || (S.born.get(a.id) || 0) - (S.born.get(b.id) || 0) || a.id.localeCompare(b.id)).map((a, i) => [a.id, i + 1]));
const fmt = (t) => { const r = Math.max(1, Math.round(fps())), n = Math.max(0, Math.round(t * fps())), s = Math.floor(n / r), p = (x) => String(x).padStart(2, "0"); return (s >= 3600 ? Math.floor(s / 3600) + ":" : "") + `${p(Math.floor(s / 60) % 60)}:${p(s % 60)}:${p(n % r)}`; };

function render() { renderHeader(); renderStage(); renderMessages(); if (typeof updatePager === "function" && typeof PDF !== "undefined") updatePager(); }

function renderHeader() {
  const cv = curVersion(), sel = $("versions");
  if (cv) {
    $("title").textContent = `${cv.p.name} · V${cv.v.number}`; $("subtitle").textContent = cv.p.client || T("k_" + cv.p.kind);
    const t = $("kindtile"); t.className = "tile " + cv.p.kind; t.innerHTML = ICON[cv.p.kind] || ICON.design;
    document.title = `${cv.p.name} · mREVIEW`;
  }
  const all = S.projects.flatMap((p) => p.versions.map((v) => ({ p, v })));
  sel.classList.toggle("hidden", all.length < 2);
  const key = all.map((x) => x.v.id + x.p.name).join();
  if (sel.dataset.key !== key) {
    sel.dataset.key = key; sel.textContent = "";
    for (const x of all) { const o = document.createElement("option"); o.value = x.v.id; o.textContent = (S.projects.length > 1 ? x.p.name + " · " : "") + "V" + x.v.number; sel.appendChild(o); }
  }
  if (S.versionID) sel.value = S.versionID;
}

function renderStage() {
  const cv = curVersion(), stage = $("stage"), url = cv && S.files.get(cv.v.id);
  const isAudio = !!url && nameOf(cv).endsWith(".m4a"), isVideo = !!url && nameOf(cv).endsWith(".mp4"), isDoc = !!url && nameOf(cv).endsWith(".pdf");
  const usePdf = isDoc && PDF.ok !== false;
  $("card").classList.toggle("video", isVideo || isAudio || usePdf); $("dock").classList.toggle("hidden", !isVideo && !isAudio); $("tools").classList.toggle("hidden", !url || (isDoc && !usePdf));
  $("pager").classList.toggle("hidden", !usePdf || S.pages < 2);
  let m = stage.querySelector(".media");
  if (!url) {
    if (m) { m.remove(); }
    $("empty").classList.remove("hidden"); showProgress(); return;
  }
  $("empty").classList.add("hidden"); showProgress(); $("copy").classList.toggle("hidden", S.progress.get(cv.v.id) >= 1);
  if (!m || m.dataset.url !== url) {
    if (m) m.remove();
    m = document.createElement("div"); m.className = "media" + (isDoc ? (usePdf ? " pagedoc" : " doc") : ""); m.dataset.url = url;
    if (usePdf) {
      if (PDF.url !== url) { S.page = 0; S.pages = 0; }
      const cvs = document.createElement("canvas"); m.appendChild(cvs); wireMedia(m, cvs); stage.appendChild(m); openPdf(url, m, cvs); return;
    } else if (isAudio) {
      m.classList.add("sound");
      const wave = document.createElement("canvas"), el = document.createElement("audio"); el.preload = "auto";
      for (const n of ["loadedmetadata", "play", "pause", "seeked", "volumechange", "ended"]) el.addEventListener(n, () => { updatePlayer(); drawMarkers(); paintWave(); });
      el.addEventListener("play", () => tick(el)); el.src = url; m.append(wave, el); wireMedia(m, wave); loadWave(url);
    } else if (isDoc) {
      // tablettes et téléphones (Android surtout) n'affichent pas un PDF dans un cadre : page grise avec une icône de module manquant
      const inline = navigator.pdfViewerEnabled === true || (navigator.pdfViewerEnabled === undefined && !/Android|iPad|iPhone|iPod/.test(navigator.userAgent) && !(navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1));
      const note = document.createElement("div"); note.className = "note" + (inline ? "" : " big"); const s = document.createElement("span"); s.textContent = T(inline ? "pdfNote" : "pdfNoView");
      const a = document.createElement("a"); a.href = url; a.target = "_blank"; a.rel = "noopener"; a.download = (cv.v.file && cv.v.file.name) || "document.pdf"; a.textContent = T("pdfOpen"); note.append(s, a);
      if (inline) { const f = document.createElement("iframe"); f.src = url; f.title = cv.p.name; m.append(f, note); } else m.append(note);
    } else {
      const el = document.createElement(isVideo ? "video" : "img");
      if (isVideo) { el.playsInline = true; el.preload = "auto"; for (const n of ["loadedmetadata", "play", "pause", "seeked", "volumechange", "ended"]) el.addEventListener(n, () => { updatePlayer(); drawMarkers(); }); el.addEventListener("play", () => tick(el)); }
      else el.draggable = false;
      el.addEventListener(isVideo ? "loadedmetadata" : "load", layout);
      el.src = url; m.appendChild(el); wireMedia(m, el);
    }
    stage.appendChild(m);
  }
  layout(); drawMarkers(); if (isVideo || isAudio) updatePlayer();
}
// le média garde ses proportions dans la place disponible : les épingles tombent juste
function layout() {
  const stage = $("stage"), m = stage.querySelector(".media:not(.doc)"); if (!m) return;
  if (m.classList.contains("sound")) { m.style.width = stage.clientWidth + "px"; m.style.height = Math.min(260, stage.clientHeight) + "px"; paintWave(); return; }
  const el = m.firstElementChild, w = el.videoWidth || el.naturalWidth || (m.classList.contains("pagedoc") && PDF.w), h = el.videoHeight || el.naturalHeight || (m.classList.contains("pagedoc") && PDF.h); if (!w || !h) return;
  const k = Math.min(stage.clientWidth / w, stage.clientHeight / h);
  m.style.width = Math.floor(w * k) + "px"; m.style.height = Math.floor(h * k) + "px";
  if (m.classList.contains("pagedoc")) pdfPaint();
}
if (window.ResizeObserver) new ResizeObserver(layout).observe($("stage")); else window.addEventListener("resize", layout);

let shown = "";
function drawMarkers(force) {
  const m = $("stage").querySelector(".media:not(.doc)"), cv = curVersion(); if (!m || !cv) return;
  const v = video(), numbers = numbersOf(cv.v.id), r = fps();
  // sur une vidéo, une épingle n'apparaît que sur l'image exacte de son instant (comme dans l'application)
  const pdf = m.classList.contains("pagedoc");
  const sound = m.classList.contains("sound");
  const list = annotationsOf(cv.v.id).filter((a) => sound ? true : pdf ? (a.page || 0) === S.page : (!v || a.time == null || Math.abs(Math.round(v.currentTime * r) - Math.round(a.time * r)) < 1));
  const key = cv.v.id + S.page + S.selected + list.map((a) => a.id + a.lamport + numbers.get(a.id)).join();
  if (!force && key === shown && m.querySelector(".pin,.zone")) return;
  shown = key;
  for (const el of m.querySelectorAll(".pin,.zone:not(.draft)")) el.remove();
  for (const a of list) {
    const color = COLORS[Math.abs(a.author.colorIndex | 0) % COLORS.length], res = a.status === "resolved" ? " res" : "";
    if (a.kind === "zone") { const z = document.createElement("div"); z.className = "zone" + res; z.style.setProperty("--c", color); Object.assign(z.style, { left: a.x * 100 + "%", top: a.y * 100 + "%", width: a.w * 100 + "%", height: a.h * 100 + "%" }); m.appendChild(z); }
    const p = document.createElement("button"); p.type = "button"; p.className = "pin" + res + (S.selected === a.id ? " sel" : ""); p.textContent = numbers.get(a.id); p.style.setProperty("--c", color);
    Object.assign(p.style, { left: a.x * 100 + "%", top: a.y * 100 + "%" });
    p.onpointerdown = (e) => e.stopPropagation(); p.onclick = (e) => { e.stopPropagation(); select(a); }; m.appendChild(p);
  }
}

let listKey = "";
function renderMessages() {
  const box = $("msgs"), cv = curVersion();
  const ann = cv ? annotationsOf(cv.v.id) : [];
  const n = ann.filter((a) => a.status === "open").length;
  $("open").textContent = n; $("open").title = T("openCount", n);
  const items = cv ? [...ann.map((a) => ({ a, l: a.lamport })), ...[...S.messages.values()].filter((m) => m.versionID === cv.v.id && !m.deleted).map((m) => ({ m, l: m.lamport }))].sort((x, y) => x.l - y.l) : [];
  const key = S.versionID + S.selected + fps() + items.map((it) => (it.a || it.m).id + it.l).join();
  if (key === listKey) return;          // la liste n'est reconstruite que si elle change : on peut la faire défiler pendant la lecture
  const count = Number(box.dataset.count || 0), atEnd = box.scrollHeight - box.scrollTop - box.clientHeight < 40, top = box.scrollTop;
  listKey = key; box.dataset.count = items.length; box.textContent = "";
  const numbers = cv ? numbersOf(cv.v.id) : new Map();
  for (const it of items) {
    const x = it.a || it.m, mine = x.author.id === S.me.id, d = document.createElement("div"); d.className = "msg" + (mine ? " me" : "") + (it.a && S.selected === x.id ? " sel" : "");
    const who = document.createElement("div"); who.className = "who"; who.textContent = mine ? T("you") : x.author.name; d.appendChild(who);
    const label = it.a ? `${it.a.kind === "zone" ? T("zone") : T("pin")} ${numbers.get(it.a.id)}` : "";
    const b = document.createElement("div"); b.className = "bub" + (it.a && !x.text ? " empty-pin" : ""); b.textContent = x.text || label; d.appendChild(b);
    const row = document.createElement("div"); row.className = "chips";
    const chip = (cls, text, action) => { const c = document.createElement("button"); c.type = "button"; c.className = "chip " + cls; c.textContent = text; c.onclick = action; row.appendChild(c); return c; };
    if (it.a) {
      const a = it.a; b.onclick = () => select(a);
      chip("", a.time != null ? "◷ " + fmt(a.time) : (a.page != null ? `${label} · ${T("page")} ${a.page + 1}` : label), () => select(a));
      chip(a.status === "open" ? "o" : "g", a.status === "open" ? T("open") : T("resolved"), () => record("annotation", { ...a, status: a.status === "open" ? "resolved" : "open" }));
    }
    if (mine) chip("x", "✕", () => { if (it.a && S.selected === x.id) S.selected = null; record(it.a ? "annotation" : "message", { ...x, deleted: true }); }).title = T("delete");
    if (row.firstChild) d.appendChild(row);
    box.appendChild(d);
  }
  box.scrollTop = items.length > count && (atEnd || count === 0 || items[items.length - 1] && (items[items.length - 1].a || items[items.length - 1].m).author.id === S.me.id) ? box.scrollHeight : top;
}
function select(a) {
  S.selected = a.id; const v = video(); if (v && a.time != null) { v.pause(); v.currentTime = a.time; }
  if (a.page != null && a.page !== S.page && PDF.doc) { gotoPage(a.page); return; }
  drawMarkers(true); renderMessages();
}

// ---------- lecteur ----------
let ticking = false;
function tick(v) {                  // pendant la lecture seulement : l'affichage suit l'image, puis tout s'arrête
  if (ticking) return; ticking = true;
  const step = () => { updatePlayer(); drawMarkers(); paintWave(); if (!v.paused && v.isConnected) requestAnimationFrame(step); else ticking = false; };
  requestAnimationFrame(step);
}
let lastPlay = null, lastMute = null, marksKey = "";
function updatePlayer() {
  const v = video(); if (!v) return;
  const d = v.duration || 0, f = d ? v.currentTime / d : 0;
  $("played").style.width = $("head").style.left = f * 100 + "%";
  $("tcnow").textContent = fmt(v.currentTime); $("tcdur").textContent = " / " + fmt(d);
  if (lastPlay !== v.paused) { lastPlay = v.paused; $("bplay").innerHTML = v.paused ? ICON.play : ICON.pause; }
  if (lastMute !== v.muted) { lastMute = v.muted; $("bmute").innerHTML = v.muted ? ICON.muted : ICON.sound; }
  const marks = d ? annotationsOf(S.versionID).filter((a) => a.time != null) : [], key = d + marks.map((a) => a.id + a.lamport).join();
  if (key !== marksKey) { marksKey = key; $("marks").textContent = ""; for (const a of marks) { const i = document.createElement("i"); i.className = a.status === "resolved" ? "res" : ""; i.style.left = Math.min(1, a.time / d) * 100 + "%"; $("marks").appendChild(i); } }
}
function toggle() { const v = video(); if (v) v.paused ? play(v) : v.pause(); }
function stepFrame(n) { const v = video(); if (!v) return; v.pause(); v.currentTime = Math.max(0, Math.min(v.duration || 0, (Math.round(v.currentTime * fps()) + n) / fps() + 0.0001)); }
$("bplay").onclick = () => { const v = video(); if (v && v.paused && v.muted && lastPlay) v.muted = false; toggle(); };
$("bback").onclick = () => stepFrame(-1); $("bfwd").onclick = () => stepFrame(1);
$("bmute").onclick = () => { const v = video(); if (v) { v.muted = !v.muted; updatePlayer(); } };
$("bfull").onclick = () => { if (document.fullscreenElement) document.exitFullscreen(); else if ($("card").requestFullscreen) $("card").requestFullscreen(); };
const scrubTo = (e) => { const v = video(); if (!v || !v.duration) return; const r = $("scrub").getBoundingClientRect(); v.currentTime = Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)) * v.duration; };
$("scrub").addEventListener("pointerdown", (e) => { $("scrub").setPointerCapture(e.pointerId); scrubTo(e); });
$("scrub").addEventListener("pointermove", (e) => { if ($("scrub").hasPointerCapture(e.pointerId)) scrubTo(e); });
document.addEventListener("keydown", (e) => {
  if (e.metaKey || e.ctrlKey || e.altKey || /^(INPUT|SELECT|TEXTAREA|BUTTON)$/.test(e.target.tagName)) return;
  if (!video()) { if (PDF.doc && (e.code === "ArrowLeft" || e.code === "ArrowRight")) { e.preventDefault(); gotoPage(S.page + (e.code === "ArrowLeft" ? -1 : 1)); } return; }
  if (e.code === "Space") { e.preventDefault(); toggle(); }
  else if (e.code === "ArrowLeft" || e.code === "ArrowRight") { e.preventDefault(); stepFrame((e.code === "ArrowLeft" ? -1 : 1) * (e.shiftKey ? 10 : 1)); }
});

// ---------- annoter : clic = épingle, glissé = zone ----------
function wireMedia(m, target) {
  const norm = (e) => { const r = target.getBoundingClientRect(); return { x: Math.min(1, Math.max(0, (e.clientX - r.left) / r.width)), y: Math.min(1, Math.max(0, (e.clientY - r.top) / r.height)) }; };
  let draft = null;
  const end = () => { S.drag = null; if (draft) { draft.remove(); draft = null; } };
  m.addEventListener("pointerdown", (e) => { if (e.button !== 0) return; m.setPointerCapture(e.pointerId); S.drag = norm(e); if (video()) video().pause(); });
  m.addEventListener("pointermove", (e) => {
    if (!S.drag || S.tool !== "zone") return;
    const s = S.drag, n = norm(e), sound = m.classList.contains("sound"); if (!draft) { draft = document.createElement("div"); draft.className = "zone draft"; m.appendChild(draft); }
    Object.assign(draft.style, { left: Math.min(s.x, n.x) * 100 + "%", top: (sound ? 0 : Math.min(s.y, n.y)) * 100 + "%", width: Math.abs(n.x - s.x) * 100 + "%", height: (sound ? 1 : Math.abs(n.y - s.y)) * 100 + "%" });
  });
  m.addEventListener("pointercancel", end);
  m.addEventListener("pointerup", (e) => {
    if (!S.drag) return; const s = S.drag, n = norm(e); end();
    const cv = curVersion(), vid = video(), moved = Math.hypot(n.x - s.x, n.y - s.y) > 0.01;
    if (!cv) return;
    const a = { ...blank(cv, vid), x: s.x, y: s.y };
    if (S.tool === "zone" && moved) Object.assign(a, { kind: "zone", x: Math.min(s.x, n.x), y: Math.min(s.y, n.y), w: Math.abs(n.x - s.x), h: Math.abs(n.y - s.y) });
    if (m.classList.contains("sound")) {          // sur le son, la position horizontale est l'instant ; une zone est un passage
      if (!vid || !vid.duration) return;
      if (a.kind === "zone") { a.y = 0; a.h = 1; }
      a.time = a.x * vid.duration; vid.currentTime = a.time;
    }
    S.selected = a.id; record("annotation", a);
  });
}
function blank(cv, vid) {
  const a = { id: newId(), versionID: cv.v.id, author: S.me, deleted: false, created: iso(), text: "", status: "open", kind: "pin", w: 0, h: 0 };
  if (vid) a.time = vid.currentTime;
  if (nameOf(cv).endsWith(".pdf") && PDF.doc) a.page = S.page;
  return a;
}

function tool(t) { S.tool = t; for (const [id, k] of [["tpin", "pin"], ["tzone", "zone"]]) { $(id).classList.toggle("on", t === k); $(id).setAttribute("aria-pressed", t === k); } }
$("tpin").onclick = () => tool("pin"); $("tzone").onclick = () => tool("zone");
$("versions").onchange = () => { S.page = 0; S.versionID = $("versions").value; S.selected = null; $("follow").checked = false; render(); };
$("follow").onchange = () => { if ($("follow").checked && S.cursor) onCursor(S.cursor); };
$("form").onsubmit = (e) => {
  e.preventDefault(); const t = $("text").value.trim(), cv = curVersion(); if (!t || !cv) return;
  const sel = S.selected && S.annotations.get(S.selected);
  if (sel && !sel.deleted && sel.versionID === cv.v.id) record("message", { id: newId(), versionID: cv.v.id, author: S.me, annotationID: S.selected, text: t, deleted: false, created: iso() });
  else if (nameOf(cv).endsWith(".pdf") && !PDF.doc) record("message", { id: newId(), versionID: cv.v.id, author: S.me, text: t, deleted: false, created: iso() });
  else {          // aucune épingle sélectionnée : une est posée au centre, à l'image affichée (comme dans l'application)
    const vid = video(); if (vid) vid.pause();
    const x = nameOf(cv).endsWith(".m4a") && vid && vid.duration ? vid.currentTime / vid.duration : 0.5;
    const a = { ...blank(cv, vid), x, y: 0.5, text: t }; S.selected = a.id; record("annotation", a);
  }
  $("text").value = "";
};
window.__mreview = S;   // pour les essais automatiques

// ---------- PDF : pdf.js (chargé à la demande), une page à la fois ; les épingles et zones se posent comme sur une image ----------
const BLOBS = new Map();      // la CSP interdit de relire une adresse blob: par fetch : on garde le Blob
const PDF = { ok: undefined, lib: null, doc: null, url: "", w: 0, h: 0, token: 0, timer: 0, drawn: "" };
const loadScript = (src) => new Promise((ok, ko) => { const el = document.createElement("script"); el.src = src; el.onload = ok; el.onerror = ko; document.head.appendChild(el); });
async function openPdf(url, m, cvs) {
  PDF.doc = null; PDF.url = url; PDF.drawn = ""; PDF.w = PDF.h = 0;
  try {
    if (!PDF.lib) { await loadScript("pdf.min.js"); PDF.lib = window.pdfjsLib; PDF.lib.GlobalWorkerOptions.workerSrc = "pdf.worker.min.js"; }
    const data = await new Promise((ok, ko) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = ko; r.readAsArrayBuffer(BLOBS.get(url)); });
    const doc = await PDF.lib.getDocument({ data, isEvalSupported: false, disableFontFace: true }).promise;
    if (PDF.url !== url) return;
    PDF.doc = doc; S.pages = doc.numPages; S.page = Math.min(S.page, S.pages - 1);
    await pdfSize(); render();
  } catch (e) { console.error(e); PDF.ok = false; PDF.doc = null; PDF.url = ""; m.remove(); render(); }      // navigateur trop ancien : retour au bouton « Ouvrir le PDF »
}
async function pdfSize() { const page = await PDF.doc.getPage(S.page + 1), v = page.getViewport({ scale: 1 }); PDF.w = v.width; PDF.h = v.height; }
function pdfPaint() { clearTimeout(PDF.timer); PDF.timer = setTimeout(pdfDraw, 120); }
async function pdfDraw() {
  const m = $("stage").querySelector(".pagedoc"); if (!m || !PDF.doc) return;
  const cvs = m.firstElementChild, token = ++PDF.token, k = Math.min(window.devicePixelRatio || 1, 2);
  const wCss = m.clientWidth; if (!wCss) return;
  const key = PDF.url + S.page + wCss; if (key === PDF.drawn) return;
  const page = await PDF.doc.getPage(S.page + 1), base = page.getViewport({ scale: 1 }), vp = page.getViewport({ scale: wCss / base.width * k });
  if (token !== PDF.token) return;
  const off = document.createElement("canvas"); off.width = Math.floor(vp.width); off.height = Math.floor(vp.height);
  await page.render({ canvasContext: off.getContext("2d"), viewport: vp, background: "#ffffff" }).promise;
  if (token !== PDF.token) return;
  cvs.width = off.width; cvs.height = off.height; cvs.getContext("2d").drawImage(off, 0, 0); PDF.drawn = key;
}
async function gotoPage(n) {
  if (!PDF.doc) return; n = Math.max(0, Math.min(S.pages - 1, n)); if (n === S.page) return;
  S.page = n; S.selected = S.selected && (S.annotations.get(S.selected) || {}).page === n ? S.selected : null;
  await pdfSize(); layout(); drawMarkers(true); updatePager(); renderMessages();
}
function updatePager() { $("pnum").textContent = `${S.page + 1} / ${S.pages}`; $("pprev").disabled = S.page <= 0; $("pnext").disabled = S.page >= S.pages - 1; $("pager").classList.toggle("hidden", !PDF.doc || S.pages < 2); }
$("pprev").onclick = () => gotoPage(S.page - 1); $("pnext").onclick = () => gotoPage(S.page + 1);

// ---------- son : forme d'onde calculée dans le navigateur ----------
const WAVE = { url: "", peaks: [] };
async function loadWave(url) {
  WAVE.url = url; WAVE.peaks = [];
  try {
    const data = await new Promise((ok, ko) => { const r = new FileReader(); r.onload = () => ok(r.result); r.onerror = ko; r.readAsArrayBuffer(BLOBS.get(url)); });
    const ctx = new (window.OfflineAudioContext || window.webkitOfflineAudioContext)(1, 1, 44100);
    const buf = await new Promise((ok, ko) => ctx.decodeAudioData(data, ok, ko));
    const ch = buf.getChannelData(0), n = 900, per = Math.max(1, Math.floor(ch.length / n)), peaks = [];
    for (let i = 0; i + per <= ch.length; i += per) { let m = 0; for (let j = i; j < i + per; j += 4) m = Math.max(m, Math.abs(ch[j])); peaks.push(m); }
    const top = Math.max(0.001, ...peaks);
    if (WAVE.url === url) { WAVE.peaks = peaks.map((v) => v / top); paintWave(); }
  } catch (e) { console.error(e); }       // sans forme d'onde, les barres restent plates et la lecture marche
}
function paintWave() {
  const m = $("stage").querySelector(".media.sound"); if (!m) return;
  const c = m.querySelector("canvas"), v = video(), k = Math.min(window.devicePixelRatio || 1, 2), w = m.clientWidth, h = m.clientHeight; if (!w || !h) return;
  if (c.width !== Math.round(w * k) || c.height !== Math.round(h * k)) { c.width = Math.round(w * k); c.height = Math.round(h * k); }
  const g = c.getContext("2d"), css = getComputedStyle(document.documentElement), played = v && v.duration ? v.currentTime / v.duration : 0, n = Math.floor(w / 4), P = WAVE.peaks;
  g.setTransform(k, 0, 0, k, 0, 0); g.clearRect(0, 0, w, h);
  for (let i = 0; i < n; i++) {
    let p = 0; for (let j = Math.floor(i * P.length / n); j < Math.floor((i + 1) * P.length / n); j++) p = Math.max(p, P[j]);
    const bh = Math.max(2, p * (h - 24));
    g.fillStyle = css.getPropertyValue(i / n < played ? "--acc" : "--t3").trim(); g.fillRect(i * 4, (h - bh) / 2, 2.5, bh);
  }
  g.fillStyle = css.getPropertyValue("--t").trim(); g.fillRect(w * played - 1, 0, 2, h);
}
