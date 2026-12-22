"use strict";
/* Pulse. Everything shown comes from the artifact database. Nothing is
   written when the page loads: only your taps (an answer, an idea, "seen"). */

const $ = (s, r = document) => r.querySelector(s);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const MONTHS = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
const DAYS = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"];
const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : "");
const plural = (n, one, many) => `${n} ${n > 1 ? many || one + "s" : one}`;

const G = {
  ok: '<svg class="g ok" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="5.5" fill="none" stroke="currentColor" stroke-width="2"/></svg>',
  none: '<svg class="g none" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="5.5" fill="none" stroke="currentColor" stroke-width="2"/></svg>',
  watch: '<svg class="g watch" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 1.5 15.2 14.5H.8z" fill="currentColor"/></svg>',
  alert: '<svg class="g alert" viewBox="0 0 16 16" aria-hidden="true"><rect x="1.5" y="1.5" width="13" height="13" fill="currentColor"/></svg>',
  yes: '<svg class="g yes" viewBox="0 0 16 16" aria-hidden="true"><path d="M2.5 8.5 6.5 12.5 13.5 4" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>',
  no: '<svg class="g no" viewBox="0 0 16 16" aria-hidden="true"><path d="M3.5 3.5l9 9m0-9-9 9" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/></svg>',
  run: '<svg class="g" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="5.5" fill="none" stroke="currentColor" stroke-width="2"/><path d="M8 4.5V8l2.5 1.5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>',
};
const CHEV = '<svg class="chev" viewBox="0 0 9 16" aria-hidden="true"><path d="M1.5 1.5 7.5 8l-6 6.5" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
const ASK = { "décider": "À décider", faire: "À faire", tester: "À tester", "répondre": "À répondre" };
const KIND = { news: "nouveauté", decision: "décision", later: "plus tard", idea: "idée", incident: "incident", deploy: "mise en ligne", todo: "à toi", doc: "document" };
const POSTS = { builds: "builds", publishing: "publication", "mac-journeys": "parcours Mac de KissMail", tpe: "TPE", boox: "tablettes BOOX", "ioniontv-runners": "runners d'ionionTV", somneo: "réveil Somneo" };

/* ------------------------------------------------------------------ state */
const S = { projects: [], items: [], jobs: [], health: {}, machines: {}, processes: [], work: [], seen: {}, live: {} };
const KEYED = new Set(["health", "machines", "seen", "live"]);
const COLLECTIONS = ["projects", "items", "jobs", "health", "machines", "processes", "work", "seen", "live"];
const loaded = new Set();
let db = null;
let tts = null;
let speaking = false;
let status = "loading"; // loading | slow | nodb
const justAnswered = new Set();
let visit = { pid: null, since: 0 };
const stack = [];
const scrollOf = new Map();
const FIRST_VISIT_WINDOW = 2 * 864e5;
const OPENED = Date.now();

/* ------------------------------------------------------------------ dates */
const D = (iso) => new Date(iso);
const NB = "\u00a0"; // a time or a date never breaks across two lines
const clock = (d) => `${d.getHours()}${NB}h${NB}${String(d.getMinutes()).padStart(2, "0")}`;
const shortDate = (d) => `${d.getDate()}${d.getDate() === 1 ? "er" : ""}${NB}${MONTHS[d.getMonth()]}`;
function dayDiff(d, now = new Date()) {
  const a = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  const b = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  return Math.round((a - b) / 864e5);
}
function when(iso, approx) {
  const d = D(iso);
  if (approx) return `${MONTHS[d.getMonth()]} ${d.getFullYear()}`;
  const dd = dayDiff(d);
  if (dd === 0) return "aujourd'hui";
  if (dd === -1) return "hier";
  if (dd === -2) return "avant-hier";
  return shortDate(d) + (d.getFullYear() !== new Date().getFullYear() ? " " + d.getFullYear() : "");
}
function whenLe(iso) {
  const w = when(iso);
  return /^\d/.test(w) ? "le " + w : w;
}
function whenTime(iso) {
  const d = D(iso);
  const dd = dayDiff(d);
  if (dd === 0) return (d.getHours() < 6 ? "cette nuit à " : "aujourd'hui à ") + clock(d);
  if (dd === -1) return "hier à " + clock(d);
  return `le ${shortDate(d)} à ${clock(d)}`;
}
function ago(iso) {
  if (!iso) return "";
  const d = D(iso);
  const m = Math.round((Date.now() - d) / 6e4);
  if (m < 1) return "à l'instant";
  if (m < 60) return `il y a ${m}${NB}min`;
  if (m < 60 * 20 && dayDiff(d) >= -1) return `il y a ${Math.round(m / 60)}${NB}h`;
  return whenLe(iso);
}
function nextWords(iso, approx) {
  let d = D(iso);
  const now = new Date();
  if (approx) d = new Date(Math.round(d.getTime() / 18e5) * 18e5); // an estimate is told to the half hour
  const dd = dayDiff(d, now);
  // an hour estimated for today stays, even once behind us: nothing newer is known until the next refresh
  if (d < now && !(approx && dd === 0)) return "d'une minute à l'autre";
  const c = approx ? "vers " + (d.getMinutes() ? clock(d) : `${d.getHours()}${NB}h`) : "à " + clock(d);
  if (dd === 0) return (d.getHours() < 6 ? "cette nuit " : "aujourd'hui ") + c;
  if (dd === 1) return (d.getHours() < 6 && now.getHours() >= 17 ? "cette nuit " : "demain ") + c;
  if (dd < 7) return `${DAYS[d.getDay()]} ${c}`;
  return `le ${shortDate(d)} ${c}`;
}
/* A GitHub schedule is five cron fields, in UTC. The page works the next hour out again once the stored one is
   behind us, so the answer stays right between two refreshes. Same reading as cron_next in pulse/collect.py. */
function cronField(field, low, high) {
  const out = new Set();
  for (let part of field.split(",")) {
    let step = 1;
    if (part.includes("/")) {
      const cut = part.split("/");
      part = cut[0];
      step = Number(cut[1]);
    }
    let start = low;
    let end = high;
    if (part.includes("-")) [start, end] = part.split("-").map(Number);
    else if (part !== "*" && part !== "") {
      start = Number(part);
      end = step > 1 ? high : start;
    }
    if (![start, end, step].every(Number.isInteger) || step < 1) return null;
    for (let v = start; v <= end; v += step) out.add(v);
  }
  return out;
}
function cronNext(expr, after) {
  const f = String(expr).trim().split(/\s+/);
  if (f.length !== 5) return null;
  const [m, h, dom, mon, dow] = f;
  const sets = [cronField(m, 0, 59), cronField(h, 0, 23), cronField(dom, 1, 31), cronField(mon, 1, 12), cronField(dow, 0, 7)];
  if (sets.some((x) => !x)) return null;
  const [minutes, hours, doms, mons] = sets;
  const dows = new Set([...sets[4]].map((d) => d % 7));
  const t = new Date(Math.floor(after.getTime() / 6e4) * 6e4 + 6e4);
  for (let i = 0; i < 60 * 24 * 32; i++, t.setTime(t.getTime() + 6e4)) {
    if (!minutes.has(t.getUTCMinutes()) || !hours.has(t.getUTCHours()) || !mons.has(t.getUTCMonth() + 1)) continue;
    const domOk = doms.has(t.getUTCDate());
    const dowOk = dows.has(t.getUTCDay());
    if ((dom === "*" && dowOk) || (dow === "*" && domOk) || (dom !== "*" && dow !== "*" && (domOk || dowOk))) return t;
  }
  return null;
}
/* When a task runs next: { at, approx }. `lateMin` is how long GitHub usually waits before it starts the schedule. */
function nextRun(j) {
  if (!j.nextAt) return null;
  const now = new Date();
  const lv = liveOf(j);
  if (lv && lv.nextAt && !lv.paused) return { at: D(lv.nextAt), approx: false };
  const approx = !!j.nextIsEstimate;
  let at = D(j.nextAt);
  if (at < now && Array.isArray(j.cron) && j.cron.length && !(approx && dayDiff(at, now) === 0)) {
    const late = (j.lateMin || 0) * 6e4;
    const nexts = j.cron.map((e) => cronNext(e, new Date(now.getTime() - late))).filter(Boolean);
    if (nexts.length) at = new Date(Math.min(...nexts) + late);
  }
  return { at, approx };
}
const nextText = (j) => {
  const n = nextRun(j);
  return n ? nextWords(n.at, n.approx) : "";
};
function soonest(list) {
  return list.filter((j) => j.nextAt).sort((a, b) => nextRun(a).at - nextRun(b).at)[0];
}
function inWords(iso) {
  const m = Math.round((D(iso) - Date.now()) / 6e4);
  if (m <= 0) return "";
  if (m < 60) return `Dans ${m}${NB}min.`;
  if (m < 48 * 60) return `Dans ${Math.round(m / 60)}${NB}h.`;
  return `Dans ${Math.round(m / 1440)}${NB}jours.`;
}
function dur(min) {
  if (min == null) return "?";
  if (min < 1) return `moins d'1${NB}min`;
  if (min < 90) return `${Math.round(min)}${NB}min`;
  let h = Math.floor(min / 60);
  let m = Math.round(min % 60);
  if (m === 60) { h += 1; m = 0; }
  return `${h}${NB}h${m ? NB + String(m).padStart(2, "0") : ""}`;
}
function about(min) {
  if (min < 90) return dur(min);
  const half = Math.round(min / 30) / 2;
  return Number.isInteger(half) ? `${half}${NB}h` : `${Math.floor(half)}${NB}h${NB}30`;
}
function seconds(s) {
  if (s == null) return "?";
  if (s < 90) return `${Math.round(s)}${NB}s`;
  return dur(s / 60);
}

/* ----------------------------------------------------------------- lookups */
const byDateDesc = (a, b) => String(b.at || "").localeCompare(String(a.at || ""));
const projects = () => S.projects.slice().sort((a, b) => (a.order || 99) - (b.order || 99));
const project = (pid) => S.projects.find((p) => p.id === pid);
const projectName = (pid) => (project(pid) || {}).name || (pid === "general" ? "Sans projet" : pid || "");
const of = (pid, ...kinds) => S.items.filter((i) => i.project === pid && kinds.includes(i.kind)).sort(byDateDesc);
const openTodos = (pid) =>
  S.items
    .filter((i) => i.kind === "todo" && (i.state === "open" || justAnswered.has(i.id)) && (!pid || i.project === pid))
    .sort((a, b) => (a.state === "open" ? 0 : 1) - (b.state === "open" ? 0 : 1) || byDateDesc(a, b));
const openIncidents = (pid) => of(pid, "incident").filter((i) => i.state === "open");
const jobsOf = (pid) => S.jobs.filter((j) => j.project === pid);
const jobName = (j) => (j.source === "github" ? `Vérification « ${j.name} »` : j.name);
/* What an agent is doing now (`work`). A fiche stays while its agent gives signs of life: grey after half an hour
   of silence, gone after six, or as soon as you remove it. It comes back if the agent writes again. */
const QUIET_MIN = 30;
const lastSign = (w) => Date.parse(w.updatedAt || w.startedAt) || 0;
const dropped = (w) => !!w.dismissedAt && Date.parse(w.dismissedAt) >= lastSign(w);
const isRunning = (w) => w.state === "running" && !dropped(w) && Date.now() - lastSign(w) < 6 * 36e5;
const isWaiting = (w) => w.state === "waiting" && !dropped(w);
const isQuiet = (w) => Date.now() - lastSign(w) > QUIET_MIN * 6e4;
const runningNow = (pid) => S.work.filter((w) => isRunning(w) && (!pid || w.project === pid)).sort((a, b) => lastSign(b) - lastSign(a));
const waitingNow = (pid) => S.work.filter((w) => isWaiting(w) && (!pid || w.project === pid)).sort((a, b) => lastSign(a) - lastSign(b));
/* The agent's own list of steps, plain sentences, and the number of the one in progress, counted from 1. */
function stepsOf(w) {
  const list = (Array.isArray(w.steps) ? w.steps : [])
    .map((x) => (typeof x === "string" ? x : x && (x.t || x.text || x.title)))
    .filter((x) => typeof x === "string" && x.trim());
  if (!list.length) return null;
  return { list, n: Math.min(Math.max(Math.round(Number(w.step)) || 1, 1), list.length) };
}
const httpsLink = (url) => (typeof url === "string" && url.startsWith("https://") ? url : "");

function seenAt(pid) {
  const s = S.seen["p-" + pid];
  return s && s.at ? Date.parse(s.at) : OPENED - FIRST_VISIT_WINDOW;
}
function isNew(i, since) {
  if (i.kind === "doc") return !!i.unread && !S.seen["d-" + i.id];
  if (!["news", "decision", "incident", "deploy"].includes(i.kind)) return false;
  return Date.parse(i.at) > since;
}
const newCount = (pid) => S.items.filter((i) => i.project === pid && isNew(i, seenAt(pid))).length;
const sinceFor = (pid) => (visit.pid === pid ? visit.since : seenAt(pid));

function pulse(pid) {
  const h = S.health[pid];
  const inc = openIncidents(pid)[0];
  const failed = S.jobs.find((j) => j.project === pid && j.source !== "github" && j.last && j.last.ok === false);
  let level = "ok";
  if (h && h.level === "alert") level = "alert";
  else if ((h && h.level === "watch") || inc || failed) level = "watch";
  let text;
  if (inc) text = inc.title;
  else if (h && (h.level === "alert" || h.level === "watch")) text = h.headline;
  else if (failed) text = `« ${failed.name} » a échoué ${ago(failed.last.at)}`;
  else {
    const last = of(pid, "news", "deploy")[0];
    text = (h && h.level === "ok" ? "Tout est vert" : "Rien à signaler") + (last ? ` · dernier changement ${whenLe(last.at)}` : "");
  }
  return { level, text };
}
function freshest() {
  const times = Object.values(S.health).map((h) => h.refreshedAt).filter(Boolean).sort();
  return times.length ? times[times.length - 1] : null;
}

/* -------------------------------------------------------------------- live */
/* The cloud scheduled tasks, read straight from Claude once you have allowed it (your first tap on "Mettre à jour").
   Only hours and states are kept: a task's instructions never enter the page. Matched to `jobs` by `triggerId`. */
const REMOTE = "Claude Code Remote";
const UPDATE_JOB = "cloud-mise-a-jour-de-pulse";
const ASK_AGAIN_MIN = 10;
let mcp = null;
const live = { canList: false, canFire: false, watching: false, ok: false, at: 0, byId: {}, firing: false, note: "" };
const iso = (x) => (typeof x === "string" && !Number.isNaN(Date.parse(x)) ? x : "");
function onTriggers(ev) {
  if (!ev || ev.type !== "data") {
    /* a refusal takes the live hours away; a passing failure keeps the last ones on screen */
    const code = ev && ev.error && ev.error.code;
    if (["not_granted", "consent_required", "not_in_manifest", "blocked_by_policy", "server_not_connected", "needs_reauth", "user_changed"].includes(code)) {
      live.ok = false;
      live.byId = {};
      draw();
    }
    return;
  }
  let p = ev.result && ev.result.payload;
  if (typeof p === "string") {
    try {
      p = JSON.parse(p);
    } catch (e) {
      p = null;
    }
  }
  const byId = {};
  for (const t of (p && Array.isArray(p.data) ? p.data : [])) {
    if (!t || typeof t.id !== "string") continue;
    byId[t.id] = { nextAt: iso(t.next_run_at), firedAt: iso(t.last_fired_at), paused: t.enabled === false };
  }
  live.byId = byId;
  live.ok = true;
  live.at = (ev.result.cache && ev.result.cache.storedAt) || Date.now();
  draw();
}
function watchTriggers() {
  if (!mcp || live.watching || !live.canList) return;
  live.watching = true;
  try {
    mcp.watchTool(REMOTE, "list_triggers", { all_in_account: true, recurring: true, limit: 50 }, onTriggers, { refetchInterval: 120000 });
  } catch (e) {
    live.watching = false;
  }
}
async function initLive() {
  try {
    mcp = await window.claude.use("mcp");
  } catch (e) {
    mcp = null;
  }
  if (!mcp) return;
  try {
    const info = ((await mcp.listTools(REMOTE)).servers || []).find((x) => x.server === REMOTE);
    const names = new Set(((info && info.tools) || []).map((t) => t.name));
    live.canList = names.has("list_triggers");
    live.canFire = names.has("fire_trigger");
    /* never ask at load: the question comes with your first tap on "Mettre à jour" */
    if (info && info.authStatus === "connected") watchTriggers();
  } catch (e) {
    /* no live hours here: the page keeps what the last update wrote */
  }
  draw();
}
const liveOf = (j) => (live.ok && j && j.triggerId && live.byId[j.triggerId]) || null;
const askedAt = () => Math.max(Date.parse((S.seen["refresh-asked"] || {}).at || "") || 0, live.askedAt || 0);
/* An update was asked for and its figures are not there yet. */
function updatePending() {
  const asked = askedAt();
  const fresh = Date.parse(freshest() || "") || 0;
  return asked > fresh && Date.now() - asked < ASK_AGAIN_MIN * 6e4 ? asked : 0;
}
async function refreshNow() {
  const job = S.jobs.find((x) => x.id === UPDATE_JOB);
  if (!mcp || !job || !job.triggerId || live.firing || updatePending()) return;
  live.firing = true;
  live.note = "";
  render();
  try {
    await mcp.callTool(REMOTE, "fire_trigger", { trigger_id: job.triggerId }, { cache: false });
    live.askedAt = Date.now();
    markSeen("refresh-asked");
    watchTriggers();
  } catch (e) {
    const code = e && e.code;
    live.note = ["server_not_connected", "needs_reauth", "selection_required"].includes(code)
      ? "Claude Code n'est pas relié ici. Regarde dans les réglages de Claude, Connecteurs."
      : ["not_granted", "consent_required", "approval_required", "blocked_by_policy", "not_in_manifest", "cancelled"].includes(code)
        ? "Pulse n'a pas reçu le droit de lancer la mise à jour."
        : "La mise à jour n'a pas pu être lancée. Réessaie dans un moment.";
  }
  live.firing = false;
  render();
}

/* ---------- the Macs, live ----------
   A Mac where Pulse is installed as an app writes live/<mac> itself (next block): the builds running or waiting,
   its runners, its background jobs. Every other Pulse, the phone first, only reads it. A feed is a document like
   any other: its words are shown as text, and nothing in it is ever run. */
const FEED_STALE = 7 * 6e4; // a Mac writes when something changes, and every five minutes at least
const macName = (id) => (((S.machines.macs || {}).macs || []).find((x) => x.id === id) || {}).name || (id === "github" ? "GitHub" : "");
const feeds = () => Object.values(S.live).filter((f) => f && typeof f === "object" && iso(f.at));
const feedAge = (f) => Date.now() - Date.parse(f.at);
const liveFeeds = () => feeds().filter((f) => f.mac && !f.asks && !f.down && feedAge(f) < FEED_STALE);
function buildsNow(pid) {
  const seen = new Set();
  const out = [];
  for (const f of liveFeeds().sort((a, b) => feedAge(a) - feedAge(b)))
    for (const b of Array.isArray(f.builds) ? f.builds : []) {
      if (!b || typeof b.id !== "string" || seen.has(b.id) || (pid && b.project !== pid)) continue;
      /* a run that has waited since this morning is stuck, not in progress */
      if (b.state !== "running" && !(Date.now() - Date.parse(b.since) < 6 * 36e5)) continue;
      seen.add(b.id);
      out.push(b);
    }
  return out.sort((a, b) => (a.state === "running" ? 0 : 1) - (b.state === "running" ? 0 : 1) || String(a.since).localeCompare(String(b.since)));
}
const onMacs = (b) => (Array.isArray(b.macs) ? b.macs : []).map(macName).filter(Boolean);
function buildLine(b, withProject) {
  const macs = onMacs(b);
  const where = b.state !== "running" ? (b.waitsFor === "mac" ? "attend un Mac" : "attend son tour") : macs.length ? "sur " + macs.join(" et ") : "en cours";
  const since = iso(b.since) ? `depuis ${dayDiff(D(b.since)) === 0 ? clock(D(b.since)) : when(b.since)}` : "";
  const meta = [withProject ? projectName(b.project) : "", where, since].filter(Boolean).join(" · ");
  return `<li><span class="mark">${b.state === "running" ? G.run : ""}</span><span><span class="title">Build « ${esc(b.workflow)} »</span><span class="meta">${esc(meta)}</span></span></li>`;
}
/* A Mac that holds jobs of its own (posts.txt) is expected to speak. One that holds none, a laptop, reads:
   whatever its app says about itself stays in its own window. */
const staysOn = (id) => !id || ((((S.machines.macs || {}).macs || []).find((x) => x.id === id) || {}).posts || []).length > 0;
const NO_SCRIPT = "son dossier mac-setup n'a pas encore le relevé. Lance make sync sur ce Mac";
const NO_READ = "l'app n'a pas le droit de lire son dossier mac-setup";
/* A script that did not start: the system error's number tells a missing file (2) from a refused one (1, 13). */
const scriptWhy = (code, errno) => (code !== "SCRIPT" ? "" : errno === 2 ? NO_SCRIPT : errno === 1 || errno === 13 ? NO_READ : "");
const FEED_DOWN = { NAME: "ce Mac n'a pas encore de nom", SCRIPT: "le relevé du dépôt mac-setup ne répond pas", EPERM: "l'autorisation a été retirée", ENOSYS: "les commandes y sont désactivées" };
/* What a Mac's feed needs from you, if anything: one sentence, or nothing. */
function feedTrouble(f) {
  if (!staysOn(f.mac)) return "";
  const name = macName(f.mac);
  if (f.asks && feedAge(f) < 864e5)
    return f.asks === "denied" ? `Tu as refusé à Pulse l'accès à ${name || "un Mac"} : pas de direct.`
      : f.asks === "off" ? `Pas de direct sur ${name || "ce Mac"} : l'app Claude n'y donne pas à Pulse l'accès aux commandes.`
        : `${name || "Un Mac"} attend ton autorisation pour le direct. Ouvre Pulse sur ce Mac.`;
  if (f.asks) return "";
  if (f.down && feedAge(f) < 864e5) return `Le direct ${name || f.mac ? "de " + (name || f.mac) : "d'un Mac"} est en panne : ${scriptWhy(f.down, f.errno) || FEED_DOWN[f.down] || "erreur inattendue"}.`;
  if (!f.mac) return "";
  if (feedAge(f) >= FEED_STALE && feedAge(f) < 3 * 864e5) return `${name || f.mac} ne dit plus rien depuis ${dayDiff(D(f.at)) === 0 ? clock(D(f.at)) : when(f.at)}. Ouvre Pulse sur ce Mac.`;
  return "";
}
/* The home row of the Macs: what runs now when a Mac says so, the week's figure otherwise. */
function machinesLine(u) {
  const asks = feeds().find((f) => f.asks === "allow" && feedAge(f) < 864e5 && staysOn(f.mac));
  if (asks) return `${G.watch}<span>${esc((macName(asks.mac) || "Un Mac") + " attend ton autorisation pour le direct")}</span>`;
  if (liveFeeds().length) {
    const b = buildsNow().filter((x) => x.state === "running");
    if (!b.length) return "Aucun build en cours";
    const names = b.slice(0, 2).map((x) => projectName(x.project) + (onMacs(x).length ? " sur " + onMacs(x).join(" et ") : ""));
    return esc(`${plural(b.length, "build")} en cours : ${names.join(", ")}${b.length > 2 ? "…" : ""}`);
  }
  return u && u.jobs ? esc(`Un build en cours environ ${about(u.unionMin / u.windowDays)} par jour`) : "Qui fait quoi, et la charge";
}
function nowBlock() {
  const all = feeds();
  if (!all.length) return "";
  let h = "";
  const on = liveFeeds();
  if (on.length) {
    const builds = buildsNow();
    h += builds.length ? `<ul class="feed">${builds.map((b) => buildLine(b, true)).join("")}</ul>` : `<p class="muted">Aucun build en cours.</p>`;
    const others = on.reduce((n, f) => n + (Number(f.others) || 0), 0);
    if (others) h += `<p class="small muted" style="margin:10px 0 0">Et ${esc(plural(others, "build"))} d'un autre dépôt.</p>`;
    const names = on.map((f) => macName(f.mac) || f.mac);
    h += `<p class="stamp tight">${esc(names.join(" et "))} ${names.length > 1 ? "le disent" : "le dit"} en direct.${on.some((f) => f.github && f.github.ok === false) ? " GitHub ne lui répond pas : seuls ses propres builds sont sûrs." : ""}</p>`;
  }
  h += all.map(feedTrouble).filter(Boolean).map((t) => `<p class="note">${esc(t)}</p>`).join("");
  return h ? sec("En ce moment") + h : "";
}
function macLive(x) {
  const f = liveFeeds().find((y) => y.mac === x.id);
  if (!f) return "";
  const parts = [];
  const r = f.runners;
  if (r && typeof r === "object") parts.push(r.state === "stopped" ? "runners arrêtés" : r.state === "paused" || r.mode === "off" ? "runners en pause" : `${Number(r.busy) || 0} ${r.busy > 1 ? "runners occupés" : "runner occupé"} sur ${Number(r.total) || 0}`);
  const bad = f.jobs && Array.isArray(f.jobs.bad) ? f.jobs.bad.length : -1;
  if (bad >= 0) parts.push(bad ? plural(bad, "tâche de fond en échec", "tâches de fond en échec") : "tâches de fond en ordre");
  return parts.length ? `<span class="meta">En direct : ${esc(parts.join(" · "))}</span>` : "";
}
const badJobs = () => liveFeeds().filter((f) => f.jobs && Array.isArray(f.jobs.bad) && f.jobs.bad.length);

/* ---------- this Mac ----------
   Installed as an app from the Claude desktop app, on a Mac, the page may run commands there once you allow it.
   It runs one, always the same: the repo's own pulse/live.py, which prints what runs on that Mac as JSON, every
   30 seconds. The page checks that answer field by field and writes it to live/<mac>, when it changed and every
   five minutes otherwise. No word read from the database, from a connector or from Claude ever reaches a command. */
const HERE_EVERY = 30e3;
const HERE_BEAT = 5 * 6e4;
const MAC_ID = /^(?!app$)[a-z]{2,12}$/;
let desk = null;
const here = { on: false, app: false, perm: "", bar: "", mac: "", home: "", sig: "", wroteAt: 0, error: "", code: "", fails: 0, waits: 0, busy: false, busyAt: 0, since: "", reads: 0, hid: 0, refused: "", host: "", role: "", badge: null, install: "", flagged: "", tray: "" };
const HERE_WHY = Object.assign({}, FEED_DOWN, { HOME: "dossier personnel inattendu", DB: "l'écriture dans la base de Pulse a échoué" });
function recall() {
  try {
    const m = localStorage.getItem("pulse-mac") || "";
    return MAC_ID.test(m) ? m : "";
  } catch (e) {
    return "";
  }
}
/* What Pulse's app is for on this Mac. A reader shows Pulse and runs nothing; a feeder also says what runs on
   this Mac. One Mac has to speak, the server, the one that stays on; the others read. Kept in the app, per Mac:
   "" until you have chosen, unless this Mac spoke before. */
function role() {
  if (here.role) return here.role;
  let r = "";
  try {
    r = localStorage.getItem("pulse-role") || "";
  } catch (e) {
    /* asked again */
  }
  return r === "reader" || r === "feeder" ? r : recall() ? "feeder" : "";
}
function setRole(r) {
  here.role = r;
  try {
    localStorage.setItem("pulse-role", r);
  } catch (e) {
    /* kept for this window only */
  }
}
/* This Mac's name before the script has answered: `make name` calls the host mac-<name>. A known Mac only. */
async function hostName() {
  if (here.host || !loaded.has("machines")) return;
  here.host = "-";
  try {
    const m = String(await desk.os.hostname()).toLowerCase().match(/^mac-([a-z]+)/);
    const id = m ? { old: "retro", glossy: "gloss" }[m[1]] || m[1] : "";
    if (MAC_ID.test(id) && macName(id)) {
      here.host = id;
      if (!recall()) remember(id);
    }
  } catch (e) {
    /* not told: the script's own answer names this Mac */
  }
}
const whoHere = () => here.mac || recall() || (MAC_ID.test(here.host) ? here.host : "");
function remember(m) {
  try {
    localStorage.setItem("pulse-mac", m);
  } catch (e) {
    /* this window keeps nothing: the name comes back with the next reading */
  }
}
const clip = (x, n) => (typeof x === "string" ? x.slice(0, n) : "");
/* The app's own words for a refusal, kept to mend it from afar: one line, without any path. */
const calm = (x) => String((x && x.message) || x || "").replace(/(?:~|\/)[^\s"'`:,;)]*\/[^\s"'`:,;)]*/g, "…").replace(/\s+/g, " ").slice(0, 120);
const whole = (x) => (Number.isFinite(x) && x > 0 ? Math.min(Math.round(x), 999) : 0);
/* The script's answer, rebuilt field by field: only what the readers show, at the sizes they expect. */
function cleanFeed(raw) {
  if (!raw || typeof raw !== "object" || !MAC_ID.test(raw.mac || "") || !iso(raw.at)) return null;
  const r = raw.runners && typeof raw.runners === "object" ? { total: whole(raw.runners.total), busy: whole(raw.runners.busy), state: clip(raw.runners.state, 12), mode: clip(raw.runners.mode, 4) } : null;
  const builds = (Array.isArray(raw.builds) ? raw.builds : [])
    .slice(0, 12)
    .filter((b) => b && typeof b === "object" && typeof b.id === "string" && b.id)
    .map((b) => ({ id: clip(b.id, 60), project: clip(b.project, 30), workflow: clip(b.workflow, 80), state: b.state === "running" ? "running" : "waiting", since: iso(b.since), macs: (Array.isArray(b.macs) ? b.macs : []).slice(0, 4).map((m) => clip(m, 12)), running: whole(b.running), waiting: whole(b.waiting), waitsFor: b.waitsFor === "mac" ? "mac" : "" }));
  const j = raw.jobs && typeof raw.jobs === "object" ? { at: iso(raw.jobs.at), count: whole(raw.jobs.count), bad: (Array.isArray(raw.jobs.bad) ? raw.jobs.bad : []).slice(0, 8).map((x) => ({ name: clip(x && x.name, 80), text: clip(x && x.text, 60) })) } : null;
  const g = raw.github && typeof raw.github === "object" ? raw.github : {};
  return { id: raw.mac, v: 1, mac: raw.mac, at: raw.at, sig: clip(raw.sig, 32), runners: r, builds, others: whole(raw.others), jobs: j, github: { at: iso(g.at), ok: g.ok === true }, errors: (Array.isArray(raw.errors) ? raw.errors : []).slice(0, 6).map((e) => clip(e, 12)) };
}
const PULSE_LINE = "M1 10h8l3-8 5 14 4-9 2 3h10";
function iconPng(size, ink, plate) {
  const c = document.createElement("canvas");
  c.width = c.height = size;
  const g = c.getContext("2d");
  if (plate) {
    const m = size * 0.09;
    g.fillStyle = plate;
    g.beginPath();
    if (g.roundRect) g.roundRect(m, m, size - 2 * m, size - 2 * m, size * 0.19);
    else g.rect(m, m, size - 2 * m, size - 2 * m);
    g.fill();
  }
  const k = (size * (plate ? 0.56 : 0.94)) / 34;
  g.translate((size - 34 * k) / 2, (size - 18 * k) / 2);
  g.scale(k, k);
  g.strokeStyle = ink;
  g.lineWidth = plate ? 2.6 : 3.2;
  g.lineCap = g.lineJoin = "round";
  g.stroke(new Path2D(PULSE_LINE));
  return c.toDataURL("image/png");
}
async function readPerms() {
  try {
    const st = await desk.permissions.state();
    here.perm = st["full-access"] || "unavailable";
    here.bar = st["menu-bar"] || "unavailable";
  } catch (e) {
    here.perm = "unavailable";
  }
}
/* The menu bar item: how many things wait for you, and a press brings the window back. */
function trayNow() {
  if (!here.app || !desk.tray || here.bar !== "granted" || !loaded.has("items") || !loaded.has("work")) return;
  const mine = openTodos().filter((t) => t.state === "open").length + waitingNow().length;
  const builds = buildsNow().filter((b) => b.state === "running").length;
  const tip = `${mine ? (mine > 1 ? mine + " choses t'attendent" : "Une chose t'attend") : "Rien ne t'attend"}${builds ? " · " + plural(builds, "build") + " en cours" : ""}`;
  if (tip === here.tray) return;
  here.tray = tip;
  const opt = { icon: iconPng(36, "#000000", ""), toolTip: tip, click: () => desk.window.show().catch(() => {}) };
  if (mine) opt.title = String(mine);
  try {
    Promise.resolve(desk.tray.set(opt)).catch(() => {
      here.tray = "";
    });
  } catch (e) {
    here.tray = "";
  }
}
/* The app's Dock tile: how many things wait for you. It asks for no permission, so a reader has it too. */
function badgeNow() {
  if (!here.app || !desk.app || !desk.app.dock || !desk.app.dock.setBadge || !loaded.has("items") || !loaded.has("work")) return;
  const mine = openTodos().filter((t) => t.state === "open").length + waitingNow().length;
  const text = mine ? String(mine) : "";
  if (text === here.badge) return;
  here.badge = text;
  try {
    Promise.resolve(desk.app.dock.setBadge(text)).catch(() => {
      here.badge = null;
    });
  } catch (e) {
    here.badge = null;
  }
}
/* The nameless flag served while this Mac had no name: lift it once the Mac speaks under its own. */
function liftNameless(at) {
  if (S.live.app && (S.live.app.asks || S.live.app.down)) Promise.resolve(db.doc("live/app").set({ id: "app", v: 1, mac: "", at, asks: "" })).catch(() => {});
}
/* Not allowed to read this Mac (a new version of the page asks again): say so where the phone sees it. */
async function flag(fields) {
  const id = whoHere() || "app";
  const key = id + JSON.stringify(fields);
  if (key === here.flagged) return;
  here.flagged = key;
  try {
    const at = new Date().toISOString();
    await db.doc("live/" + id).set(Object.assign({ id, v: 1, mac: id === "app" ? "" : id, at }, fields));
    if (id !== "app") liftNameless(at);
    here.sig = ""; // the next good reading is written at once, over this
  } catch (e) {
    here.flagged = "";
  }
}
async function readHere() {
  if (!here.home) {
    const home = await desk.os.homedir();
    if (!/^\/Users\/[\w.-]+$/.test(home)) throw new Error("HOME");
    here.home = home;
  }
  const out = await desk.childProcess.exec(`/usr/bin/python3 "${here.home}/code/mac-setup/pulse/live.py"`, { timeout: 25000 });
  let raw = null;
  try {
    raw = JSON.parse(out.stdout);
  } catch (e) {
    /* no answer to read: told below */
  }
  const feed = cleanFeed(raw);
  if (!feed) {
    const err = new Error(raw && Array.isArray(raw.errors) && raw.errors.includes("name") ? "NAME" : "SCRIPT");
    /* What helps to mend it, without a path or a value: the exit code, the system error's number, the kind of error. */
    if (out && Number.isInteger(out.code)) err.exit = out.code;
    const said = String((out && out.stderr) || "").slice(-4000);
    const no = said.match(/\[Errno (\d{1,3})\]/);
    if (no) err.errno = Number(no[1]);
    const kinds = said.match(/^[A-Za-z_][\w.]{0,50}(?:Error|Exception)(?=:|\s*$)/gm);
    if (kinds) err.kind = kinds[kinds.length - 1].replace(/[^\w.]/g, "").slice(0, 60);
    throw err;
  }
  here.reads += 1;
  if (document.visibilityState === "hidden") here.hid += 1;
  here.mac = feed.mac;
  remember(feed.mac);
  if (feed.sig && feed.sig === here.sig && Date.now() - here.wroteAt < HERE_BEAT) return;
  try {
    /* the pace of this window, for whoever checks that the feed holds while it is hidden */
    await db.doc("live/" + feed.mac).set(Object.assign(feed, { app: { since: here.since, reads: here.reads, hidden: here.hid } }));
  } catch (e) {
    throw new Error("DB");
  }
  here.sig = feed.sig;
  here.wroteAt = Date.now();
  here.flagged = "";
  liftNameless(feed.at);
}
async function relay() {
  /* a call that never answers must not stop the feed for good: after a minute and a half, start again */
  if (!here.app || !db || (here.busy && Date.now() - here.busyAt < 9e4)) return;
  here.busy = true;
  here.busyAt = Date.now();
  const key = () => [here.perm, here.bar, here.code, here.mac, here.waits > 2, role()].join();
  const before = key();
  await readPerms();
  if (here.perm !== "unavailable") here.waits = 0;
  const r = role();
  if (r === "reader") {
    /* a reader runs nothing on this Mac and asks for nothing */
    trayNow();
  } else if (here.perm === "granted") {
    if (r !== "feeder") setRole("feeder");
    await hostName();
    try {
      await readHere();
      here.code = here.error = "";
      here.fails = 0;
    } catch (e) {
      const said = String((e && e.message) || e || "");
      const code = (said.match(/^[A-Z]{2,}\b/) || ["?"])[0];
      here.code = code;
      here.error = scriptWhy(code, e && e.errno) || HERE_WHY[code] || "erreur inattendue";
      here.sig = "";
      here.fails += 1;
      /* One missed reading is a hiccup; two in a row is worth telling the phone, with what helps to mend it:
         the script's exit code, error number and kind of error, or the app's own words for a refusal, without any path. */
      const more = {};
      if (Number.isInteger(e && e.exit)) more.exit = e.exit;
      if (Number.isInteger(e && e.errno)) more.errno = e.errno;
      if (e && typeof e.kind === "string" && e.kind) more.kind = e.kind;
      if (!["HOME", "NAME", "SCRIPT", "DB"].includes(code)) more.why = calm(said);
      if (here.fails > 1 && code !== "DB") await flag(Object.assign({ down: code }, more));
    }
    trayNow();
  } else if (here.perm === "prompt" || here.perm === "denied") {
    /* only a Mac meant to speak is missed by the phone: a new install asks in its own window, and nowhere else */
    if (r === "feeder") await flag(Object.assign({ asks: here.perm === "denied" ? "denied" : "allow" }, here.refused ? { why: here.refused } : {}));
  } else {
    /* "unavailable" can mean "not known yet" while the app signs in: after a minute, it is the answer */
    here.waits += 1;
    if (here.waits > 2 && r === "feeder") await flag({ asks: "off" });
  }
  badgeNow();
  here.busy = false;
  if (before !== key()) draw();
}
async function initDesk() {
  if (here.on) return;
  here.on = true;
  try {
    desk = await window.claude.use("desktop");
  } catch (e) {
    desk = null;
  }
  if (!desk) return;
  try {
    if (desk.install)
      Promise.resolve(desk.install.state())
        .then((st) => {
          here.install = st;
          draw();
        })
        .catch(() => {});
  } catch (e) {
    /* no offer to install here */
  }
  if (desk.fs && desk.childProcess && desk.permissions) {
    here.app = true;
    here.since = new Date().toISOString();
    try {
      Promise.resolve(desk.app.dock.setIcon(iconPng(256, "#ffffff", "#000000"))).catch(() => {});
    } catch (e) {
      /* the app keeps its stock icon */
    }
    await relay();
    setInterval(relay, HERE_EVERY);
  }
  draw();
}
/* A reading may be in flight when you answer: let it end, then read again with the new permission. */
async function relayNow() {
  for (let i = 0; i < 100 && here.busy; i++) await new Promise((r) => setTimeout(r, 100));
  await relay();
  render();
}
/* Your click says this Mac is the one that speaks, and is what lets Claude ask: its own dialog says what the
   access covers. */
async function allowHere() {
  if (!here.app) return;
  setRole("feeder");
  let said = "";
  try {
    await desk.permissions.request(["full-access", "menu-bar"]);
  } catch (e) {
    said = calm(e) || "?";
    try {
      /* the menu bar item is a comfort; the reading is what matters */
      await desk.permissions.request(["full-access"]);
      said = "";
    } catch (e2) {
      said = calm(e2) || said;
    }
  }
  here.refused = said;
  await relayNow();
}
/* This Mac only reads: nothing runs here any more, and what it said about itself is taken back. */
async function readOnly() {
  if (!here.app) return;
  for (let i = 0; i < 100 && here.busy; i++) await new Promise((r) => setTimeout(r, 100));
  const id = whoHere();
  setRole("reader");
  here.error = here.code = here.sig = here.flagged = here.refused = here.mac = "";
  here.fails = 0;
  if (db) {
    if (id)
      try {
        await db.doc("live/" + id).delete();
      } catch (e) {
        /* the readers drop a silent feed by themselves */
      }
    liftNameless(new Date().toISOString());
  }
  render();
}
async function managePerms() {
  try {
    await desk.permissions.manage();
  } catch (e) {
    /* nothing opened */
  }
  await relayNow();
}
async function installApp(open) {
  try {
    const r = await (open ? desk.install.open() : desk.install.request());
    if (r === "installed" || r === "opened") here.install = "installed";
    else if (r === "unavailable" || r === "failed") toast(open ? "L'app Pulse n'a pas pu s'ouvrir." : "L'installation n'a pas pu se faire ici.");
  } catch (e) {
    toast("Pas possible ici.");
  }
  render();
}
/* In the app's own window: the one question a new install asks, then the state of this Mac's feed. */
function hereCard() {
  if (!here.app) return "";
  const r = role();
  if (r === "reader") return "";
  const name = macName(whoHere());
  const just = `<button class="linkbtn" type="button" data-act="reader">Ce Mac lit seulement</button>`;
  if (here.perm === "granted")
    return here.error ? `<p class="note">Le direct de ce Mac est en panne : ${esc(here.error)}. ${just}</p>`
      : here.mac ? `<p class="stamp tight">${esc(name || "Ce Mac")} dit ici ce qui tourne, en direct.${here.bar === "granted" ? "" : " Garde cette fenêtre ouverte : sans l'icône de la barre de menus, la fermer arrête le direct."}</p>` : "";
  if (here.perm === "prompt") {
    const what = "une seule commande, toujours la même, toutes les 30 secondes : le relevé du dépôt mac-setup. Il lit les builds en cours, les runners et les tâches de fond, et n'écrit qu'un petit cache à lui.";
    const said = here.refused ? `<p class="small muted" style="margin:10px 0 0">Claude n'a pas ouvert sa demande d'accès. Réessaie.</p>` : "";
    if (r === "feeder")
      return `<article class="card wait here"><div class="tag">${esc(name || "Ce Mac")} · Le direct</div><h3>Laisser Pulse dire ce qui tourne sur ce Mac</h3>
      <p class="ctx">Claude demande ton accord, et le redemande à chaque nouvelle version de Pulse. Pulse lance ${what}</p>
      <div class="opts"><button class="opt" type="button" data-act="allow">Autoriser</button><button class="opt" type="button" data-act="reader">Ce Mac lit seulement</button></div>${said}</article>`;
    return `<article class="card wait here"><div class="tag">Ce Mac · Le direct</div><h3>Ce Mac doit-il dire ce qui tourne sur lui ?</h3>
      <p class="ctx">Un seul Mac suffit : ton serveur, celui qui reste allumé. Les autres lisent, sans rien autoriser. Sur le serveur, Pulse lance ${what}</p>
      <div class="opts"><button class="opt" type="button" data-act="allow">Oui, c'est mon serveur</button><button class="opt" type="button" data-act="reader">Non, il lit seulement</button></div>${said}</article>`;
  }
  if (r !== "feeder") return "";
  if (here.perm === "denied") return `<p class="note">Tu as refusé à Pulse l'accès à ce Mac : pas de direct ici. <button class="linkbtn" type="button" data-act="perms">Ouvrir les autorisations</button> · ${just}</p>`;
  return here.waits > 2 ? `<p class="note">Ici, l'app Claude ne donne pas à Pulse l'accès aux commandes de ce Mac : pas de direct. C'est un réglage de l'app ou du compte. ${just}</p>` : "";
}
/* At the bottom of the Macs page, in the app's window: what this Mac's app does, and how to change it. */
function hereRole() {
  if (!here.app) return "";
  const r = role();
  if (r === "feeder") return here.perm === "granted" && !here.error && here.mac ? `<p class="stamp">Ce Mac dit ce qui tourne sur lui. <button class="linkbtn" type="button" data-act="reader">Qu'il lise seulement</button></p>` : "";
  if (here.perm === "unavailable") return here.waits > 2 ? `<p class="stamp">Ce Mac lit seulement : ici, l'app Claude ne donne pas à Pulse l'accès aux commandes.</p>` : "";
  if (r === "reader" || here.perm === "denied") return `<p class="stamp">Ce Mac lit seulement : il ne dit pas ce qui tourne sur lui. <button class="linkbtn" type="button" data-act="${here.perm === "denied" ? "perms" : "allow"}">Le faire parler</button></p>`;
  return "";
}

/* ------------------------------------------------------------------ pieces */
const sec = (label, cls, link) =>
  `<div class="sec${cls ? " " + cls : ""}"><span>${esc(label)}</span>${link ? `<a href="${esc(link[0])}">${esc(link[1])}</a>` : ""}</div>`;

const openCards = new Set();
const CHEVDOWN = '<svg class="chev" viewBox="0 0 16 9" aria-hidden="true"><path d="M1.5 1.5 8 7.5l6.5-6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
const CHEVUP = '<svg class="chev" viewBox="0 0 16 9" aria-hidden="true"><path d="M1.5 7.5 8 1.5l6.5 6" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>';
/* A thing that waits for you. Folded until tapped, so a page stays short;
   open on the "À toi" page, where it is the only content. */
function card(t, unfolded) {
  const tag = `${esc(projectName(t.project))} · ${esc(ASK[t.ask] || "À toi")}`;
  if (t.state !== "open") {
    return `<article class="card answered"><div class="tag">${tag}</div><h3>${esc(t.title)}</h3>
      <div class="answer">${G.yes}<span>${esc(t.answer || "Répondu")}</span></div>
      <div class="muted small">Noté ${esc(ago(t.answeredAt))}. L'agent du projet le lira au début de sa prochaine tâche.</div>
      <button class="linkbtn" type="button" data-act="undo" data-id="${esc(t.id)}">Annuler ma réponse</button></article>`;
  }
  const isOpen = unfolded || openCards.has(t.id);
  const head = unfolded
    ? `<div class="tag">${tag}</div><h3>${esc(t.title)}</h3>`
    : `<button class="cardhead" type="button" data-act="toggle" data-id="${esc(t.id)}" aria-expanded="${isOpen}"><span class="tag">${tag}</span><span class="h">${esc(t.title)}</span>${isOpen ? CHEVUP : CHEVDOWN}</button>`;
  if (!isOpen) return `<article class="card folded">${head}</article>`;
  const opts = t.options && t.options.length ? t.options : ["C'est fait"];
  return `<article class="card">${head}
    ${t.detail ? `<p class="ctx">${esc(t.detail)}</p>` : ""}${t.source ? `<div class="src">${esc(t.source)}</div>` : ""}
    <div class="opts">${opts.map((o, i) => `<button class="opt" type="button" data-act="answer" data-id="${esc(t.id)}" data-i="${i}">${esc(o)}</button>`).join("")}</div></article>`;
}

/* An agent that stopped to ask you something. Pulse cannot carry the answer: it goes in the agent's conversation. */
function waitCard(w) {
  const since = D(w.updatedAt || w.startedAt);
  const sinceText = dayDiff(since) === 0 ? clock(since) : whenTime(since.toISOString()).replace(/^le /, "le ");
  const link = httpsLink(w.link);
  return `<article class="card wait"><div class="tag">${esc(projectName(w.project))} · Un agent t'attend</div><h3>${esc(w.waiting || w.title)}</h3>
    ${w.waiting && w.title ? `<p class="ctx">${esc(w.title)}</p>` : ""}
    <div class="muted small" style="margin-top:8px">Il attend depuis ${esc(sinceText)}. Réponds-lui dans sa conversation${w.thread && w.thread !== w.title ? ` « ${esc(w.thread)} »` : ""}.</div>
    <div class="acts">${link ? `<a class="linkbtn" href="${esc(link)}" target="_blank" rel="noopener">Ouvrir la conversation</a>` : ""}<button class="linkbtn" type="button" data-act="drop" data-id="${esc(w.id)}">Retirer de la liste</button></div></article>`;
}
/* One thing in progress: what, which step, and how long ago the agent last gave a sign of life. */
function workLine(w, withProject) {
  const st = stepsOf(w);
  const quiet = isQuiet(w);
  const silent = Math.round((Date.now() - lastSign(w)) / 6e4);
  const sign = quiet ? `sans nouvelles depuis ${dur(silent)}` : w.updatedAt ? `actif ${ago(w.updatedAt)}` : `depuis ${clock(D(w.startedAt))}`;
  const meta = [withProject ? projectName(w.project) : "", sign].filter(Boolean).join(" · ");
  const link = httpsLink(w.link);
  let steps = "";
  if (st) {
    const items = st.list.map((t, i) => `<li class="${i + 1 < st.n ? "done" : i + 1 === st.n ? "doing" : "todo"}"><span class="m">${i + 1 < st.n ? G.yes : ""}</span><span>${esc(t)}</span></li>`).join("");
    steps = `<details class="prog" data-k="w-${esc(w.id)}"><summary><span>Étape ${st.n} sur ${st.list.length} · ${esc(st.list[st.n - 1])}</span>${CHEVDOWN}</summary><ol>${items}</ol>
      <span class="meta">Commencé ${esc(whenTime(w.startedAt))}.${link ? ` <a href="${esc(link)}" target="_blank" rel="noopener">Ouvrir la conversation</a>` : ""}</span></details>`;
  }
  return `<li${quiet ? ' class="quiet"' : ""}><span class="mark">${G.run}</span><span><span class="title">${esc(w.title)}</span>${steps}<span class="meta">${esc(meta)}</span>
    ${quiet ? `<button class="linkbtn" type="button" data-act="drop" data-id="${esc(w.id)}">Retirer de la liste</button>` : ""}</span></li>`;
}

function feedLine(i, since, full) {
  const fresh = isNew(i, since);
  const meta = [cap(when(i.at, i.approx)), i.kind === "deploy" ? "mise en ligne" : "", full && i.source ? i.source : ""].filter(Boolean).join(" · ");
  const more = i.link && i.link.startsWith("#") ? ` · <a href="${esc(i.link)}">détail</a>` : "";
  return `<li><span class="mark">${fresh ? '<i class="dot" title="nouveau"></i>' : ""}</span><span><span class="title${fresh ? " strong" : ""}">${esc(i.title)}</span>
    ${full && i.detail ? `<span class="detail">${esc(i.detail)}</span>` : ""}<span class="meta">${esc(meta)}${more}</span></span></li>`;
}

function menuRow(href, name, line, extra) {
  return `<li><a class="row menu" href="${esc(href)}"><span class="main"><span class="name">${esc(name)}</span>
    <span class="line">${line}</span></span>${extra || ""}${CHEV}</a></li>`;
}

function bars(vals, opt = {}) {
  const n = vals.length;
  const GAP = n > 20 ? 4 : 6;
  const H = 70;
  const width = 350;
  const W = (width - GAP * (n - 1)) / n;
  const nums = vals.map((x) => x.v || 0);
  const max = Math.max(...nums, 0.0001);
  const pos = nums.filter((x) => x > 0).sort((a, b) => a - b);
  const med = pos.length ? pos[Math.floor(pos.length / 2)] : max;
  const top = max > 4 * med ? 2.5 * med : max;
  let s = `<svg viewBox="0 0 ${width} ${H + 14}" role="img" aria-label="${esc(opt.label || "")}">`;
  vals.forEach((x, i) => {
    const v = x.v || 0;
    const hh = v ? Math.max(3, Math.round((Math.min(v, top) / top) * H)) : 2;
    const xx = (i * (W + GAP)).toFixed(1);
    s += `<rect class="bar${v ? (x.bad ? " bad" : "") : " soft"}" x="${xx}" y="${H - hh + 14}" width="${W.toFixed(1)}" height="${hh}" rx="2"/>`;
    if (v > top) s += `<text x="${(i * (W + GAP) + W / 2).toFixed(1)}" y="9" text-anchor="middle">${esc(opt.fmt ? opt.fmt(v) : Math.round(v))}</text>`;
  });
  return s + `<line class="axis" x1="0" x2="${width}" y1="${H + 14}" y2="${H + 14}"/></svg>`;
}
const chart = (svg, left, right, title) =>
  `<div class="chart">${title ? `<div class="small muted" style="margin-bottom:6px">${esc(title)}</div>` : ""}${svg}<div class="cap"><span>${esc(left)}</span><span>${esc(right)}</span></div></div>`;
const tile = (big, what) => `<div class="tile"><span class="big">${esc(big)}</span><span class="what">${esc(what)}</span></div>`;

/* -------------------------------------------------------------------- home */
function viewHome() {
  const now = new Date();
  const fresh = freshest();
  const todos = openTodos();
  const waits = waitingNow();
  const open = todos.filter((t) => t.state === "open").length + waits.length;
  /* Three updates a day, twelve hours apart at most: older than that, the update itself is what broke. */
  const stale = fresh && Date.now() - Date.parse(fresh) > 13.5 * 36e5;
  const upd = S.jobs.find((x) => x.id === "cloud-mise-a-jour-de-pulse");
  let h = `<p class="stamp">${esc(cap(DAYS[now.getDay()]))} ${esc(shortDate(now))}${
    !fresh ? "" : stale ? ` · <a class="late" href="${upd ? "#job-" + esc(upd.id) : "#sources"}">${G.watch}plus mis à jour depuis ${esc(ago(fresh).replace(/^il y a\s/, ""))}</a>` : ` · mis à jour ${esc(ago(fresh))}`
  }</p>`;
  const pending = updatePending();
  if (pending) h += `<p class="stamp tight">Mise à jour demandée à ${esc(clock(new Date(pending)))}. Les chiffres arrivent dans trois minutes environ.</p>`;
  else if (live.firing) h += `<p class="stamp tight">Demande envoyée à Claude…</p>`;
  else if (mcp && live.canFire && upd && upd.triggerId && fresh && Date.now() - Date.parse(fresh) > ASK_AGAIN_MIN * 6e4) h += `<p class="stamp tight"><button class="linkbtn" type="button" data-act="refresh">Mettre à jour maintenant</button></p>`;
  if (live.note) h += `<p class="note">${esc(live.note)}</p>`;
  h += hereCard();
  h += sec(`À toi${open ? " · " + open : ""}`, "you", todos.length > 3 ? ["#a-toi", "Tout voir"] : null);
  h += waits.map(waitCard).join("");
  h += todos.length ? todos.slice(0, 3).map((t) => card(t, false)).join("") : waits.length ? "" : `<div class="calm">Rien n'attend ta décision.</div>`;
  const running = runningNow();
  if (running.length) h += sec("En cours") + `<ul class="feed">${running.map((w) => workLine(w, true)).join("")}</ul>`;
  h += sec("Projets");
  h += `<ul class="rows">${projects()
    .map((p) => {
      const pu = pulse(p.id);
      const n = newCount(p.id);
      return `<li><a class="row" href="#p-${esc(p.id)}"><span class="main"><span class="name">${esc(p.name)}</span>
        <span class="line">${G[pu.level]}<span>${esc(pu.text)}</span></span></span>
        ${n ? `<span class="count" aria-label="${n} nouveautés"><i class="dot"></i>${n}</span>` : ""}${CHEV}</a></li>`;
    })
    .join("")}</ul>`;
  const u = S.machines.usage;
  h += sec("Machines");
  h += `<ul class="rows">${menuRow("#machines", "Macs et builds", machinesLine(u))}</ul>`;
  const loose = S.items.filter((i) => i.kind === "idea" && i.project === "general" && i.state === "open");
  if (loose.length) h += sec("Tes idées sans projet") + `<ul class="feed">${loose.sort(byDateDesc).map((i) => feedLine(i, 0, true)).join("")}</ul>`;
  return h;
}

function viewTodos() {
  const todos = openTodos();
  const waits = waitingNow();
  return `<h1>À toi</h1>` + (todos.length || waits.length ? `<div style="margin-top:18px">${waits.map(waitCard).join("")}${todos.map((t) => card(t, true)).join("")}</div>` : `<div class="calm" style="margin-top:18px">Rien n'attend ta décision.</div>`);
}

/* ----------------------------------------------------------------- project */
function viewProject(r) {
  const p = project(r.pid);
  if (!p) return notFound();
  const sub = { nouveau: pNews, etat: pWatch, prevu: pPlanned, "plus-tard": pLater, decisions: pDecisions, documents: pDocs, sante: pHealth, marche: pHow }[r.sec];
  return sub ? sub(p) : pRoot(p);
}

function watchCount(pid) {
  const h = S.health[pid];
  const fails = h && h.failing ? h.failing.length : 0;
  const inc = openIncidents(pid).length;
  const failedJobs = jobsOf(pid).filter((j) => j.source !== "github" && j.last && j.last.ok === false).length;
  return { fails, inc, failedJobs, total: fails + inc + failedJobs };
}

function pRoot(p) {
  const pid = p.id;
  const pu = pulse(pid);
  const since = sinceFor(pid);
  let h = `<h1>${esc(p.name)}</h1>${p.about ? `<p class="about">${esc(p.about)}</p>` : ""}`;
  h += `<p class="lead state ${pu.level}">${G[pu.level]}<span>${esc(pu.text)}</span></p>`;
  const todos = openTodos(pid);
  const waits = waitingNow(pid);
  if (todos.length || waits.length) h += sec("À toi", "you") + waits.map(waitCard).join("") + todos.map((t) => card(t, false)).join("");
  const running = runningNow(pid);
  const builds = buildsNow(pid);
  if (running.length || builds.length) h += sec("En cours") + `<ul class="feed">${running.map((w) => workLine(w, false)).join("")}${builds.map((b) => buildLine(b, false)).join("")}</ul>`;
  const news = of(pid, "news", "deploy");
  h += sec("Nouveau", "", news.length > 3 ? [`#p-${pid}-nouveau`, `Tout voir (${news.length})`] : null);
  h += news.length ? `<ul class="feed">${news.slice(0, 3).map((i) => feedLine(i, since)).join("")}</ul>` : `<p class="muted">Rien de neuf pour l'instant.</p>`;

  const rows = [];
  const w = watchCount(pid);
  if (w.total) {
    const parts = [];
    if (w.fails) parts.push(plural(w.fails, "vérification rouge", "vérifications rouges"));
    if (w.inc) parts.push(plural(w.inc, "incident ouvert", "incidents ouverts"));
    if (w.failedJobs) parts.push(plural(w.failedJobs, "tâche en échec", "tâches en échec"));
    rows.push(menuRow(`#p-${pid}-etat`, "À regarder", `${G.watch}<span>${esc(parts.join(" · "))}</span>`));
  }
  const jobs = jobsOf(pid);
  if (jobs.length) {
    const soon = soonest(jobs);
    rows.push(menuRow(`#p-${pid}-prevu`, "Prévu", esc(soon ? `${jobName(soon)}, ${nextText(soon)}` : plural(jobs.length, "tâche de fond", "tâches de fond"))));
  }
  const later = of(pid, "later", "idea").filter((i) => i.state === "open");
  if (later.length) rows.push(menuRow(`#p-${pid}-plus-tard`, "Plus tard", esc(later.length === 1 ? later[0].title : plural(later.length, "sujet") + " en attente")));
  const dec = decisionsOf(pid);
  if (dec.length) {
    const nNew = dec.filter((i) => isNew(i, since)).length;
    rows.push(menuRow(`#p-${pid}-decisions`, "Décisions", esc(`${dec.length} · la dernière ${whenLe(dec[0].at)}`), nNew ? `<span class="count"><i class="dot"></i>${nNew}</span>` : ""));
  }
  const docs = of(pid, "doc");
  if (docs.length) {
    const unread = docs.filter((i) => isNew(i, since)).length;
    rows.push(menuRow(`#p-${pid}-documents`, "Documents", esc(`${docs.length}${unread ? ` · ${unread} non lu${unread > 1 ? "s" : ""}` : ""}`), unread ? `<span class="count"><i class="dot"></i>${unread}</span>` : ""));
  }
  const hl = S.health[pid];
  if (hl && hl.workflows && hl.workflows.length) {
    const red = hl.workflows.filter((x) => x.failingSince).length;
    rows.push(menuRow(`#p-${pid}-sante`, "Santé", esc(red ? `${hl.workflows.length - red} vérifications vertes sur ${hl.workflows.length}` : `${hl.workflows.length} vérifications, toutes vertes`)));
  }
  const procs = S.processes.filter((x) => x.project === pid);
  if (procs.length) rows.push(menuRow(`#p-${pid}-marche`, "Comment ça marche", esc(procs.sort((a, b) => (a.order || 9) - (b.order || 9))[0].name)));
  if (rows.length) h += `<ul class="rows" style="margin-top:26px">${rows.join("")}</ul>`;
  return h;
}

function grouped(items, line) {
  let h = "";
  let day = null;
  let open = false;
  for (const i of items) {
    const label = cap(when(i.at, i.approx));
    if (label !== day) {
      if (open) h += "</ul>";
      h += `<div class="day">${esc(label)}</div><ul class="feed">`;
      open = true;
      day = label;
    }
    h += line(i);
  }
  return h + (open ? "</ul>" : "");
}
const plainLine = (i, since, extra) =>
  `<li><span class="mark">${isNew(i, since) ? '<i class="dot" title="nouveau"></i>' : ""}</span><span><span class="title strong">${esc(i.title)}</span>
   ${i.detail ? `<span class="detail">${esc(i.detail)}</span>` : ""}${extra || ""}</span></li>`;

function pNews(p) {
  const since = sinceFor(p.id);
  const list = of(p.id, "news", "deploy");
  return `<h1>Nouveau</h1>` + (list.length ? grouped(list, (i) => plainLine(i, since, i.kind === "deploy" ? `<span class="meta">Mise en ligne</span>` : "")) : `<p class="muted">Rien de neuf pour l'instant.</p>`);
}

function pWatch(p) {
  const pid = p.id;
  const hl = S.health[pid];
  let h = `<h1>À regarder</h1>`;
  const open = openIncidents(pid);
  if (open.length) {
    h += sec("Incidents ouverts");
    h += `<ul class="feed">${open.map((i) => `<li><span class="mark">${G.watch}</span><span><span class="title strong">${esc(i.title)}</span>${i.detail ? `<span class="detail">${esc(i.detail)}</span>` : ""}<span class="meta">${esc([cap(whenTime(i.at)), i.source].filter(Boolean).join(" · "))}</span></span></li>`).join("")}</ul>`;
  }
  const failing = (hl && hl.failing) || [];
  if (failing.length) {
    h += sec("Vérifications rouges");
    h += `<ul class="feed">${failing
      .map((f) => {
        const where = (f.where || []).slice(0, 2).join(" ; ");
        const link = f.url && f.url.startsWith("https://") ? `<span class="meta"><a href="${esc(f.url)}" target="_blank" rel="noopener">Ouvrir sur GitHub</a></span>` : "";
        return `<li><span class="mark">${G.alert}</span><span><span class="title strong">${esc(f.name)}</span>
          <span class="detail">Rouge depuis ${esc(whenLe(f.since))}, ${Number(f.streak) || 1} fois de suite.${where ? ` Ça casse à : ${esc(where)}.` : ""}</span>${link}</span></li>`;
      })
      .join("")}</ul>`;
  }
  const failedJobs = jobsOf(pid).filter((j) => j.source !== "github" && j.last && j.last.ok === false);
  if (failedJobs.length) {
    h += sec("Tâches en échec");
    h += `<ul class="rows">${failedJobs.map((j) => menuRow("#job-" + j.id, j.name, `${G.no}<span>${esc(cap(whenTime(j.last.at)))}</span>`)).join("")}</ul>`;
  }
  const closed = of(pid, "incident").filter((i) => i.state !== "open").slice(0, 5);
  if (closed.length) {
    h += sec("Réglés récemment");
    h += `<ul class="feed">${closed.map((i) => `<li><span class="mark">${G.yes}</span><span><span class="title">${esc(i.title)}</span>${i.detail ? `<span class="detail">${esc(i.detail)}</span>` : ""}<span class="meta">${esc(cap(when(i.at)))}</span></span></li>`).join("")}</ul>`;
  }
  if (!open.length && !failing.length && !failedJobs.length) h += `<p class="lead state ok">${G.ok}<span>Rien à regarder.</span></p>`;
  return h;
}

function jobRow(j) {
  const lines = [];
  if (j.last) lines.push(`${j.last.ok ? G.yes : G.no}<span>${esc(cap(j.schedule))}</span>`);
  else lines.push(`<span>${esc(cap(j.schedule))}</span>`);
  const nextLine = j.nextAt ? `<span class="line">Prochain passage ${esc(nextText(j))}</span>` : "";
  return `<li><a class="row menu" href="#job-${esc(j.id)}"><span class="main"><span class="name">${esc(jobName(j))}</span><span class="line">${lines[0]}</span>${nextLine}</span>${CHEV}</a></li>`;
}
function sortJobs(list) {
  const at = new Map(list.map((j) => [j, j.nextAt ? nextRun(j).at.getTime() : Infinity]));
  return list.slice().sort((a, b) => (at.get(a) === at.get(b) ? 0 : at.get(a) - at.get(b)) || a.name.localeCompare(b.name));
}
function pPlanned(p) {
  const jobs = sortJobs(jobsOf(p.id));
  const timed = jobs.filter((j) => j.source !== "mac");
  const onMacs = jobs.filter((j) => j.source === "mac").sort((x, y) => x.name.localeCompare(y.name));
  let h = `<h1>Prévu</h1><p class="about">Ce qui tourne tout seul pour ce projet.</p>`;
  if (!jobs.length) return h + `<p class="muted">Aucune tâche automatique.</p>`;
  if (timed.length) h += `<ul class="rows" style="margin-top:16px">${timed.map(jobRow).join("")}</ul>`;
  if (onMacs.length) {
    /* A long list of background jobs stays folded: the dated tasks are what one comes here for. */
    const list = `<ul class="rows">${onMacs.map(jobRow).join("")}</ul>`;
    h += timed.length && onMacs.length > 3
      ? `<details data-k="macjobs-${esc(p.id)}"><summary>${esc(plural(onMacs.length, "tâche de fond", "tâches de fond"))} sur tes Macs</summary>${list}</details>`
      : sec("Sur tes Macs") + list;
  }
  return h;
}

function pLater(p) {
  const list = of(p.id, "later", "idea").filter((i) => i.state === "open");
  let h = `<h1>Plus tard</h1><p class="about">Ce qu'on a remis à plus tard, et tes idées.</p>`;
  if (!list.length) return h + `<p class="muted">Rien en attente.</p>`;
  h += `<ul class="feed" style="margin-top:12px">${list
    .map((i) => {
      const meta = i.kind === "idea" ? `Idée notée ${whenLe(i.at)}` : `Reporté ${whenLe(i.at)}`;
      const remind = i.remind ? `<span class="weak" style="display:flex;gap:8px;align-items:baseline;margin-top:4px">${G.watch}<span>À rappeler ${esc(i.remind)}</span></span>` : "";
      return `<li><span class="mark"></span><span><span class="title strong">${esc(i.title)}</span>${i.detail ? `<span class="detail">${esc(i.detail)}</span>` : ""}${remind}<span class="meta">${esc(meta)}</span></span></li>`;
    })
    .join("")}</ul>`;
  return h;
}

function decisionsOf(pid) {
  const own = S.items
    .filter((i) => i.project === pid && i.kind === "todo" && i.state === "answered")
    .map((i) => ({ id: i.id, kind: "decision", project: pid, mine: true, title: i.title, why: `Ta réponse : ${i.answer}`, at: i.answeredAt || i.at, ackAt: i.ackAt }));
  return of(pid, "decision").concat(own).sort(byDateDesc);
}
function pDecisions(p) {
  const since = sinceFor(p.id);
  const list = decisionsOf(p.id);
  let h = `<h1>Décisions</h1><p class="about">Ce qui a été tranché, et pourquoi.</p>`;
  if (!list.length) return h + `<p class="muted">Aucune décision notée.</p>`;
  h += `<ul class="feed" style="margin-top:12px">${list
    .map((i) => {
      const meta = [cap(when(i.at, i.approx)), i.mine ? (i.ackAt ? "pris en compte par l'agent" : "pas encore lu par un agent") : ""].filter(Boolean).join(" · ");
      return `<li><span class="mark">${isNew(i, since) ? '<i class="dot" title="nouveau"></i>' : ""}</span><span><span class="title strong">${esc(i.title)}</span>
        ${i.why ? `<span class="detail">${esc(i.why)}</span>` : ""}<span class="meta">${esc(meta)}</span></span></li>`;
    })
    .join("")}</ul>`;
  return h;
}

function pDocs(p) {
  const since = sinceFor(p.id);
  const docs = of(p.id, "doc").sort((a, b) => (isNew(b, since) ? 1 : 0) - (isNew(a, since) ? 1 : 0) || byDateDesc(a, b));
  let h = `<h1>Documents</h1><p class="about">Ce que tes agents ont écrit ou dessiné pour ce projet.</p>`;
  if (!docs.length) return h + `<p class="muted">Aucun document.</p>`;
  h += `<ul class="feed" style="margin-top:12px">${docs
    .map((i) => {
      const fresh = isNew(i, since);
      const safe = i.link && i.link.startsWith("https://");
      const title = safe
        ? `<a class="title${fresh ? " strong" : ""}" href="${esc(i.link)}" target="_blank" rel="noopener" data-doc="${esc(i.id)}">${esc(i.title)}</a>`
        : `<span class="title">${esc(i.title)}</span>`;
      return `<li><span class="mark">${fresh ? '<i class="dot" title="non lu"></i>' : ""}</span><span>${title}<span class="meta">${esc([i.docType || "Doc", when(i.at), fresh ? "non lu" : ""].filter(Boolean).join(" · "))}</span></span></li>`;
    })
    .join("")}</ul>`;
  return h;
}

function checkTile(w, does) {
  const res = w.last ? w.last.result : "none";
  const red = !!w.failingSince || res === "fail";
  const glyph = res === "running" ? G.run : red ? G.no : res === "ok" ? G.yes : G.none;
  const bits = [];
  if (w.failingSince) bits.push(`Rouge depuis ${whenLe(w.failingSince)}`);
  else if (w.okRate != null) bits.push(`${w.okRate} % réussis`);
  if (w.medMin != null) bits.push("dure " + dur(w.medMin));
  return `<div class="tile check${red ? " no" : ""}"><div class="top">${glyph}<span>${esc(w.name)}</span></div>${does ? `<span class="does">${esc(does)}</span>` : ""}<span class="what">${esc(bits.join(" · "))}</span></div>`;
}
function pHealth(p) {
  const hl = S.health[p.id];
  let h = `<h1>Santé</h1>`;
  if (!hl || !hl.workflows || !hl.workflows.length) return h + `<p class="muted">Pas de vérification automatique sur ce projet.</p>`;
  h += `<p class="lead state ${hl.level}">${G[hl.level] || G.ok}<span>${esc(hl.headline)}</span></p>`;
  const known = openIncidents(p.id).find((i) => i.explains === "checks"); // only an incident that says it is the cause
  if (known && hl.level !== "ok") h += `<p class="small" style="margin:8px 0 0"><a href="#p-${esc(p.id)}-etat">Cause connue : ${esc(known.title.replace(/^[^:]*:\s*/, ""))}</a></p>`;
  const main = hl.workflows.find((w) => w.name === hl.main) || hl.workflows[0];
  const pts = main.series.filter((d) => d.med != null);
  if (pts.length) {
    const last14 = main.series.slice(-14);
    const recent = pts.slice(-5).map((d) => d.med);
    const older = pts.slice(-10, -5).map((d) => d.med);
    const avg = (a) => a.reduce((x, y) => x + y, 0) / a.length;
    let trend = "";
    if (older.length >= 2 && (main.okRate || 0) >= 50) {
      const diff = avg(recent) - avg(older);
      trend = Math.abs(diff) < Math.max(1, avg(older) * 0.1) ? "Stable ces derniers jours." : diff > 0 ? `En hausse de ${dur(Math.abs(diff))} ces derniers jours.` : `En baisse de ${dur(Math.abs(diff))} ces derniers jours.`;
    }
    h += sec(`Durée de « ${main.name} »`);
    h += `<div class="tiles">${tile(dur(main.medMin), (main.okRate || 0) >= 50 ? "du début à la fin, en médiane" : "quand il réussit, en médiane")}${tile(main.okRate != null ? main.okRate + " %" : "?", `réussis sur ${main.runs} en ${hl.windowDays} jours`)}</div>`;
    h += chart(bars(last14.map((d) => ({ v: d.med || 0, bad: d.n > 0 && d.fail === d.n })), { label: "Durée par jour", fmt: (v) => Math.round(v) + " min" }), when(last14[0].d + "T12:00:00"), when(last14[last14.length - 1].d + "T12:00:00"), "Durée par jour, 14 derniers jours. En couleur : jour entièrement rouge.");
    if (trend) h += `<p class="small muted" style="margin:8px 0 0">${esc(trend)}</p>`;
  }
  // What each check verifies, in plain words: written by hand in the project's own document.
  const does = {};
  for (const c of p.checks || []) if (c && c.name && c.what) does[c.name] = c.what;
  const explained = hl.workflows.some((w) => does[w.name]);
  h += sec("Les vérifications");
  h += `<div class="tiles${explained ? " one" : ""}">${hl.workflows.map((w) => checkTile(w, does[w.name])).join("")}</div>`;
  const act = hl.days.slice(-14);
  if (act.some((d) => d.runs)) {
    h += sec("Activité");
    h += chart(bars(act.map((d) => ({ v: d.runs })), { label: "Passages par jour" }), when(act[0].d + "T12:00:00"), when(act[act.length - 1].d + "T12:00:00"), "Nombre de passages par jour.");
  }
  if (hl.deploys && hl.deploys.length) {
    h += sec("Mises en ligne");
    h += `<ul class="feed">${hl.deploys.slice(0, 6).map((d) => `<li><span class="mark">${d.ok ? G.yes : G.no}</span><span><span class="title">${esc(cap(whenTime(d.at)))}</span><span class="meta">${esc(d.name)}${d.min != null ? " · " + esc(dur(d.min)) : ""}</span></span></li>`).join("")}</ul>`;
  }
  h += `<p class="stamp">Mesuré sur GitHub ${esc(ago(hl.refreshedAt))}.</p>`;
  return h;
}

function pHow(p) {
  const procs = S.processes.filter((x) => x.project === p.id).sort((a, b) => (a.order || 9) - (b.order || 9));
  let h = `<h1>Comment ça marche</h1>`;
  if (!procs.length) return h + `<p class="muted">Pas encore de schéma.</p>`;
  for (const pr of procs) {
    h += sec(pr.name);
    h += `<ol class="steps">${(pr.steps || [])
      .map((s) => `<li class="${s.weak ? "frail" : ""}"><span class="t">${esc(s.t)}</span>${s.s ? `<span class="s">${esc(s.s)}</span>` : ""}${s.weak ? `<span class="weak">${G.watch}<span>${esc(s.weak)}</span></span>` : ""}</li>`)
      .join("")}</ol>`;
    if (pr.weak) h += `<p class="note">${esc(pr.weak)}</p>`;
  }
  return h;
}

/* --------------------------------------------------------------------- job */
function viewJob(r) {
  const j = S.jobs.find((x) => x.id === r.id);
  if (!j) return notFound();
  const fact = (k, strong, sub) => `<div><dt>${esc(k)}</dt><dd>${strong ? `<strong>${strong}</strong>` : ""}${sub ? `<span>${sub}</span>` : ""}</dd></div>`;
  let h = `<h1>${esc(jobName(j))}</h1>${j.what ? `<p class="lead">${esc(j.what)}</p>` : ""}<dl class="facts">`;
  const lv = liveOf(j);
  const next = nextRun(j);
  if (lv && lv.paused) h += fact("Prochain", "En pause", "Cette tâche est arrêtée pour l'instant.");
  else if (next) h += fact("Prochain", esc(cap(nextWords(next.at, next.approx))), esc(next.approx ? "Estimation, d'après les passages précédents." : [inWords(next.at), lv ? `Lu en direct ${ago(new Date(live.at).toISOString())}.` : ""].filter(Boolean).join(" ")));
  // GitHub can start a schedule hours after its hour: say so, or the last run seems to contradict the rhythm
  const late = j.lateMin >= 90 ? Math.round(j.lateMin / 60) * 60 : j.lateMin;
  h += fact("Rythme", esc(cap(j.schedule || "?")), late ? esc(`GitHub le lance environ ${dur(late)} après l'heure prévue.`) : "");
  h += fact("Où", esc(j.source === "mac" ? `Sur ${j.where}` : j.where || "?"));
  if (j.last) {
    const sub = [j.last.min != null ? `Durée : ${dur(j.last.min)}.` : "", j.last.text || ""].filter(Boolean).join(" ");
    h += fact("Dernier", `${j.last.ok ? G.yes : G.no} ${esc(j.last.ok ? "Réussi" : "Échec")} ${esc(whenTime(j.last.at))}`, esc(sub));
    /* it ran since the last update: its result is not known yet */
    if (lv && lv.firedAt && Date.parse(lv.firedAt) - Date.parse(j.last.at) > 5 * 6e4) h += fact("Depuis", esc(`Relancée ${whenTime(lv.firedAt)}`), "Son résultat arrive avec la prochaine mise à jour.");
  } else if (j.source === "mac") {
    h += fact("Dernier", "Pas encore relié", "Pulse connaît cette tâche par le dépôt mac-setup. Son état en direct n'est pas encore relié.");
  }
  if (j.onFail) h += fact("Si ça échoue", "", esc(j.onFail));
  const hist = j.history || [];
  if (hist.length > 1) {
    const ok = hist.filter((x) => x.ok).length;
    h += fact("Historique", `${ok} réussis sur ${hist.length}`, `<span class="runs">${hist.map((x) => `<i class="run${x.ok ? "" : " no"}" title="${esc(whenTime(x.at))}">${x.ok ? G.yes : G.no}</i>`).join("")}</span>Le plus récent est à droite.`);
  }
  h += `</dl>`;
  if (j.last && j.last.url && j.last.url.startsWith("https://")) h += `<p class="stamp"><a href="${esc(j.last.url)}" target="_blank" rel="noopener">Ouvrir le dernier passage sur GitHub</a></p>`;
  return h;
}

/* ---------------------------------------------------------------- machines */
function machineSentence(u) {
  const perDay = u.unionMin / u.windowDays;
  const pct = Math.round((100 * u.unionMin) / (u.windowDays * 1440));
  let s = `Cette semaine, un build tournait environ ${about(perDay)} par jour. `;
  s += pct < 35 ? "Il reste beaucoup de place." : pct < 70 ? "Il reste de la place." : "Les Macs sont très chargés.";
  if (u.waitP90S > 600) s += ` Pourtant un build sur dix attend plus de ${dur(u.waitP90S / 60)}.`;
  return s;
}
function viewMachines() {
  const u = S.machines.usage;
  const m = S.machines.macs;
  const right = nowBlock();
  let h = `<h1>Macs et builds</h1>` + right;
  if (right) h += sec("Cette semaine");
  if (u && u.jobs) {
    const pct = Math.round((100 * u.unionMin) / (u.windowDays * 1440));
    h += `<p class="lead">${esc(machineSentence(u))}</p>`;
    h += `<div class="tiles">${tile(pct + " %", "du temps avec un build en cours")}${tile(seconds(u.waitMedS), "d'attente avant de démarrer, en médiane")}${tile(String(u.maxPar), "builds en même temps, au plus")}${tile(about(u.busyMin), `de calcul en ${u.windowDays} jours, ${u.jobs} jobs`)}</div>`;
    h += chart(bars(u.days.map((d) => ({ v: d.unionMin / 60 })), { label: "Heures de build par jour", fmt: (v) => Math.round(v) + " h" }), when(u.days[0].d + "T12:00:00"), when(u.days[u.days.length - 1].d + "T12:00:00"), "Heures avec au moins un build en cours, par jour.");
    const maxH = Math.max(...u.hours, 0.001);
    h += `<div class="chart"><div class="small muted">À quelle heure les Macs travaillent. Plus c'est foncé, plus c'est chargé.</div><div class="hours">${u.hours.map((x, i) => `<i style="opacity:${(0.08 + 0.92 * (x / maxH)).toFixed(2)}" title="${i} h"></i>`).join("")}</div><div class="cap"><span>0 h</span><span>6 h</span><span>12 h</span><span>18 h</span><span>24 h</span></div></div>`;
    const shares = Object.entries(u.byProject).sort((x, y) => y[1] - x[1]);
    const total = shares.reduce((x, y) => x + y[1], 0) || 1;
    const who = shares.length === 1 ? `Tout ce temps est pour ${projectName(shares[0][0])}.` : shares.slice(0, 3).map(([pid, min]) => `${projectName(pid)} ${Math.round((100 * min) / total)}${NB}%`).join(", ") + ".";
    const away = projects().filter((p) => !u.byProject[p.id] && S.health[p.id] && S.health[p.id].workflows && S.health[p.id].workflows.length).map((p) => p.name);
    h += `<p class="small muted" style="margin:14px 0 0">${esc(who)}${away.length ? " " + esc(away.join(" et ")) + (away.length > 1 ? " se vérifient" : " se vérifie") + " sur les machines de GitHub, pas sur tes Macs." : ""}</p>`;
  } else {
    h += `<p class="muted">Pas encore de mesure.</p>`;
  }
  if (m && m.macs) {
    h += sec("Les Macs");
    /* Load per Mac, once the runners say which Mac they are on. */
    const perMac = {};
    for (const d of (u && u.days) || []) for (const [mac, v] of Object.entries(d.byMac || {})) {
      const t = (perMac[mac] = perMac[mac] || { unionMin: 0, busyMin: 0 });
      t.unionMin += v.unionMin || 0;
      t.busyMin += v.busyMin || 0;
    }
    const named = Object.keys(perMac).filter((x) => x !== "inconnu");
    /* Builds from before the runners carried their Mac's name: while some are in the week, a share of the week would be wrong. */
    const lost = perMac.inconnu && perMac.inconnu.busyMin >= 1 ? perMac.inconnu : null;
    const load = (x) => {
      const t = perMac[x.id];
      if (!named.length) return "";
      if (!t) return `<span class="meta">${lost ? "Aucun build à son nom cette semaine" : "Aucun build cette semaine"}</span>`;
      if (lost) return `<span class="meta">${esc(about(t.busyMin))} de calcul à son nom</span>`;
      const share = Math.round((100 * t.unionMin) / (u.windowDays * 1440));
      return `<span class="meta">Un build en cours ${share < 1 ? "moins de 1" : share}${NB}% du temps · ${esc(about(t.busyMin))} de calcul</span>`;
    };
    h += `<ul class="feed">${m.macs.map((x) => `<li><span class="mark"></span><span><span class="title strong">${esc(x.name)} <span class="muted" style="font-weight:400">· ${esc(x.model)}</span></span><span class="detail">${esc(x.line)}</span>${macLive(x)}${load(x)}${x.posts && x.posts.length ? `<span class="meta">Tient : ${esc(x.posts.map((p) => POSTS[p] || p).join(", "))}</span>` : ""}</span></li>`).join("")}</ul>`;
    if (u && u.jobs) {
      h += `<p class="note">${named.length
        ? (lost ? `${esc(about(lost.busyMin))} de calcul ne sont pas attribuées : ces builds datent d'avant que chaque build porte le nom de son Mac.` : "Chaque build porte le nom de son Mac.")
        : "La charge n'est pas encore séparée par Mac. Chaque build porte maintenant le nom de son Mac : les chiffres arrivent avec les prochains builds."}</p>`;
    }
  }
  const rows = [];
  const jobs = S.jobs.filter((j) => j.source === "mac");
  const bad = badJobs();
  if (jobs.length) rows.push(menuRow("#machines-taches", "Tâches de fond", bad.length ? `${G.watch}<span>${esc(bad.map((f) => `${plural(f.jobs.bad.length, "en échec", "en échec")} sur ${macName(f.mac) || f.mac}`).join(" · "))}</span>` : esc(`${jobs.length} tâches tournent seules sur tes Macs`)));
  if (rows.length) h += `<ul class="rows" style="margin-top:26px">${rows.join("")}</ul>`;
  /* Seen from the Claude desktop app, on a Mac: Pulse can be installed there, and that Mac then speaks for itself. */
  h += hereRole();
  if (desk && !here.app && here.install === "available") h += `<p class="note">Pulse s'installe aussi comme une app sur ce Mac, avec sa fenêtre à elle. <button class="linkbtn" type="button" data-act="install">Installer Pulse sur ce Mac</button></p>`;
  else if (desk && !here.app && here.install === "installed" && desk.install.open) h += `<p class="note">Pulse est installé sur ce Mac. <button class="linkbtn" type="button" data-act="open-app">Ouvrir l'app Pulse</button></p>`;
  if (u && u.longest && u.longest.length) {
    h += `<details data-k="longest"><summary>Les builds les plus longs</summary><ul class="feed">${u.longest.slice(0, 5).map((j) => `<li><span class="mark"></span><span><span class="title">${esc(j.name)}</span><span class="meta">${esc(dur(j.min))} · ${esc(when(j.at))}</span></span></li>`).join("")}</ul></details>`;
  }
  if (u && u.refreshedAt) h += `<p class="stamp">Mesuré sur GitHub ${esc(ago(u.refreshedAt))}.</p>`;
  return h;
}

/* The background jobs of the Macs, by the Mac that runs them. */
function viewMacJobs() {
  const jobs = S.jobs.filter((j) => j.source === "mac");
  let h = `<h1>Tâches de fond</h1><p class="about">Ce qui tourne tout seul sur tes Macs.</p>`;
  if (!jobs.length) return h + `<p class="muted">Aucune tâche connue.</p>`;
  for (const f of badJobs())
    h += sec(`En échec sur ${macName(f.mac) || f.mac}`) + `<ul class="feed">${f.jobs.bad.map((x) => `<li><span class="mark">${G.watch}</span><span><span class="title">${esc(x.name)}</span><span class="meta">${esc(x.text)}${iso(f.jobs.at) ? " · vu " + esc(ago(f.jobs.at)) : ""}</span></span></li>`).join("")}</ul>`;
  const groups = new Map();
  for (const j of jobs) {
    const k = j.where || "?";
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(j);
  }
  const rank = (k) => (/^chaque/i.test(k) ? 9 : / et /.test(k) ? 8 : k === "Gloss" ? 0 : 1);
  for (const k of [...groups.keys()].sort((x, y) => rank(x) - rank(y) || x.localeCompare(y))) {
    h += sec(/^chaque/i.test(k) ? "Sur chaque Mac" : `Sur ${k}`);
    h += `<ul class="rows">${groups.get(k).sort((x, y) => x.name.localeCompare(y.name)).map(jobRow).join("")}</ul>`;
  }
  const told = liveFeeds().filter((f) => f.jobs && iso(f.jobs.at));
  h += `<p class="stamp">Liste tirée du dépôt mac-setup. ${told.length ? esc(told.map((f) => `${macName(f.mac) || f.mac} a vérifié ses ${f.jobs.count} tâches ${ago(f.jobs.at)}`).join(". ") + ".") : "L'état en direct de chaque tâche n'est pas encore relié."}</p>`;
  return h;
}

/* ----------------------------------------------------------- journal, etc. */
let journalMax = 20;
function viewJournal() {
  const all = S.items.filter((i) => i.kind !== "doc").sort(byDateDesc);
  const list = all.slice(0, journalMax);
  let h = `<h1>Journal</h1><p class="about">Tout ce qui s'est passé, tous projets confondus.</p>`;
  h += grouped(list, (i) => `<li><span class="mark"></span><span><span class="title">${esc(i.title)}</span><span class="meta">${esc(projectName(i.project))} · ${esc(KIND[i.kind] || i.kind)}</span></span></li>`);
  if (all.length > list.length) h += `<p><button class="opt" type="button" data-act="more-journal">Voir la suite (${all.length - list.length})</button></p>`;
  return h;
}

function viewSources() {
  const fresh = freshest();
  const line = (t, d) => `<li><span class="mark"></span><span><span class="title strong">${esc(t)}</span><span class="detail">${esc(d)}</span></span></li>`;
  const upd = S.jobs.find((x) => x.id === "cloud-mise-a-jour-de-pulse");
  let h = `<h1>D'où viennent ces infos</h1>
    <p class="about">Pulse ne devine rien. Chaque ligne vient d'une source que tu peux vérifier.</p>`;
  h += sec("Relevé tout seul") + `<ul class="feed">
    ${line("GitHub", `Builds, vérifications, durées, mises en ligne${fresh ? ". Dernier relevé " + ago(fresh) : ""}.`)}
    ${line("Tâches planifiées de Claude", `Leur horaire, leur dernier passage et leur résultat.${live.ok ? " Horaires lus en direct " + ago(new Date(live.at).toISOString()) + "." : ""}`)}
    ${line("Tes documents Claude", "Les nouveaux documents de chaque projet, avec un point tant que tu ne les as pas ouverts.")}
    ${line("Le dépôt mac-setup", "Tes Macs, ce que chacun tient, et la liste de leurs tâches de fond.")}
    ${liveFeeds().length ? line("Tes Macs, en direct", `Pulse installé sur ${liveFeeds().map((f) => macName(f.mac) || f.mac).join(" et ")} dit ce qui tourne : builds en cours, runners, tâches de fond. Sans IA, toutes les 30 secondes.`) : ""}
    </ul>`;
  if (upd) h += `<ul class="rows" style="margin-top:14px">${menuRow("#job-" + upd.id, "La mise à jour", esc(upd.schedule || ""))}</ul>`;
  h += sec("Écrit par tes agents et par toi") + `<ul class="feed">
    ${line("Tes agents", "Où ils en sont, étape par étape, pendant qu'ils travaillent. Ce qu'ils ont changé, décidé ou remis à plus tard, et ce qu'ils attendent de toi. Ils lisent aussi tes réponses. Actif pour tes agents Claude. Codex n'écrit pas encore.")}
    ${line("Toi", "Tes réponses aux cartes « À toi » et tes idées.")}
    </ul>`;
  h += sec("Pas encore relié") + `<ul class="feed">
    ${line("Mails d'alerte d'ionionTV", "Lus à la main pour l'instant. La lecture automatique attend ton accord.")}
    ${liveFeeds().length ? "" : line("Le direct des Macs", "Prêt : Pulse s'installe comme une app sur un Mac, depuis l'app Claude, et ce Mac dit alors ce qui tourne.")}
    ${line("Tests par domaine", "Santé dit ce que vérifie chaque contrôle. Le détail par fonction de l'app reste à faire.")}
    </ul>`;
  return h;
}

const notFound = () => `<h1>Introuvable</h1><p class="about">Cette page n'existe plus.</p><p><a href="#accueil">Revenir à l'accueil</a></p>`;

/* ----------------------------------------------------------------- routing */
function parseRoute(hash) {
  const h = decodeURIComponent((hash ?? location.hash).replace(/^#/, "")) || "accueil";
  if (h.startsWith("job-")) return { v: "job", id: h.slice(4) };
  if (h.startsWith("p-")) {
    const rest = h.slice(2);
    const p = S.projects.slice().sort((a, b) => b.id.length - a.id.length).find((x) => rest === x.id || rest.startsWith(x.id + "-"));
    return p ? { v: "project", pid: p.id, sec: rest.slice(p.id.length + 1) } : { v: "project", pid: null, sec: "" };
  }
  if (["machines", "machines-taches", "journal", "sources", "a-toi"].includes(h)) return { v: h };
  return { v: "home" };
}
const SECTION = { nouveau: "Nouveau", etat: "À regarder", prevu: "Prévu", "plus-tard": "Plus tard", decisions: "Décisions", documents: "Documents", sante: "Santé", marche: "Comment ça marche" };
function titleOf(hash) {
  const r = parseRoute(hash);
  if (r.v === "project") return r.sec ? SECTION[r.sec] || "Projet" : projectName(r.pid) || "Projet";
  if (r.v === "job") return "Tâche";
  return { machines: "Macs et builds", "machines-taches": "Tâches de fond", journal: "Journal", sources: "Sources", "a-toi": "À toi" }[r.v] || "Pulse";
}
function parentOf(r) {
  if (r.v === "project" && r.sec) return "#p-" + r.pid;
  if (r.v === "job") {
    const j = S.jobs.find((x) => x.id === r.id);
    return j && project(j.project) && j.source !== "mac" ? `#p-${j.project}-prevu` : "#machines-taches";
  }
  if (r.v === "machines-taches") return "#machines";
  return "#accueil";
}

function chrome(r) {
  const home = r.v === "home";
  $("#brand").hidden = !home;
  const back = $("#back");
  back.hidden = home;
  if (!home) {
    const target = stack.length > 1 ? stack[stack.length - 2] : parentOf(r);
    back.setAttribute("href", target || "#accueil");
    let label = titleOf(target);
    if (label.length > 16) label = "Retour";
    $("#backLabel").textContent = label;
  }
  const canSay = !!tts && loaded.has("projects") && (home || (r.v === "project" && !r.sec && r.pid));
  $("#say").hidden = !canSay;
  const root = home || (r.v === "project" && !r.sec && !!r.pid);
  $("#idea").hidden = !(db && loaded.has("projects") && root);
  $("#foot").hidden = !(home && loaded.has("projects"));
  if (root) {
    $("#idea label").textContent = home ? "Une idée ?" : `Une idée pour ${projectName(r.pid)} ?`;
    paintIdea();
  }
  document.title = home ? "Pulse" : `${titleOf(location.hash)} · Pulse`;
}

/* French spacing for text that people or agents wrote: "20 déc.", "3 h 17", "88 %" stay on one line. */
const UNIT = /(\d) (?=(?:h|min|s|%|jours?|fois|Go|Mo)(?![\wÀ-ÿ])|(?:janv|févr|mars|avr|mai|juin|juil|août|sept|oct|nov|déc)\.?(?![\wÀ-ÿ]))/g;
const tidy = (html) => html.replace(UNIT, "$1" + NB).replace(/(\d\u00a0h) (?=\d\d(?!\d))/g, "$1" + NB).replace(/ ([?!:;»])/g, NB + "$1").replace(/« /g, "«" + NB);

let shown = null; // what the view holds: an unchanged page is not painted again (e-ink)
let queued = false;
function draw() {
  if (queued) return;
  queued = true;
  requestAnimationFrame(() => {
    queued = false;
    render();
  });
}
function render() {
  const r = parseRoute();
  if (loaded.has("projects") && loaded.has("seen")) enter(r);
  const view = $("#view");
  const open = new Set([...view.querySelectorAll("details[open]")].map((d) => d.dataset.k));
  let html;
  if (status === "nodb") html = `<h1>Pulse</h1><p class="lead">Pulse n'arrive pas à lire ses données ici.</p><p class="about">Ouvre-le depuis Claude, connecté à ton compte.</p><p><button class="opt" type="button" data-act="retry">Réessayer</button></p>`;
  else if (!loaded.has("projects")) html = status === "slow" ? `<p class="skeleton">Les données mettent du temps à arriver…</p><p><button class="opt" type="button" data-act="retry">Réessayer</button></p>` : `<p class="skeleton">Pulse prend le pouls de tes projets…</p>`;
  else if (!S.projects.length) html = `<h1>Pulse</h1><p class="lead">Aucun projet pour l'instant.</p><p class="about">Les données arrivent à la première mise à jour.</p>`;
  else html = { home: viewHome, project: viewProject, job: viewJob, machines: viewMachines, "machines-taches": viewMacJobs, journal: viewJournal, sources: viewSources, "a-toi": viewTodos }[r.v](r);
  const next = tidy(html);
  if (next !== shown) {
    view.innerHTML = shown = next;
    for (const d of view.querySelectorAll("details")) if (open.has(d.dataset.k)) d.open = true;
  }
  chrome(r);
}

function enter(r) {
  if (r.v === "project" && r.pid) {
    if (visit.pid !== r.pid) {
      visit = { pid: r.pid, since: seenAt(r.pid) };
      const pid = r.pid;
      setTimeout(() => markSeen("p-" + pid), 1500);
    }
  } else if (r.v !== "job") {
    visit = { pid: null, since: 0 };
  }
}

function onRoute() {
  const hash = location.hash || "#accueil";
  let isBack = false;
  if (stack.length > 1 && stack[stack.length - 2] === hash) {
    stack.pop();
    isBack = true;
  } else if (stack[stack.length - 1] !== hash) {
    if (hash === "#accueil") stack.length = 0;
    stack.push(hash);
  }
  stopSpeaking();
  render();
  window.scrollTo(0, isBack ? scrollOf.get(hash) || 0 : 0);
}

/* ------------------------------------------------------------------ writes */
async function patch(path, fields) {
  if (!db) return false;
  const ref = db.doc(path);
  try {
    await ref.update(fields);
    return true;
  } catch (e) {
    try {
      const snap = await ref.get();
      if (snap && snap.exists) {
        await ref.set(Object.assign({}, snap.data(), fields));
        return true;
      }
    } catch (e2) {
      /* shown below */
    }
    return false;
  }
}
function markSeen(key) {
  if (!db || document.hidden) return;
  const at = new Date().toISOString();
  try {
    Promise.resolve(db.doc("seen/" + key).set({ id: key, at })).catch(() => {});
  } catch (e) {
    /* not saved: the dot comes back next time */
  }
}
async function answer(id, index) {
  const t = S.items.find((i) => i.id === id);
  if (!t) return;
  const label = (t.options && t.options[index]) || "Fait";
  const fields = { state: "answered", answer: label, answeredAt: new Date().toISOString(), ackAt: null };
  justAnswered.add(id);
  Object.assign(t, fields);
  render();
  const ok = await patch("items/" + id, fields);
  if (!ok) {
    Object.assign(t, { state: "open" });
    justAnswered.delete(id);
    render();
    toast("Réponse non enregistrée. Réessaie.");
  }
}
async function undo(id) {
  const t = S.items.find((i) => i.id === id);
  if (!t) return;
  t.state = "open";
  justAnswered.delete(id);
  render();
  await patch("items/" + id, { state: "open", answer: null, answeredAt: null });
}
/* Take a line out of "À toi" or "En cours". The agent's own fiche keeps its state; a newer sign of life brings it back. */
async function drop(id) {
  const w = S.work.find((x) => x.id === id);
  if (!w) return;
  const before = w.dismissedAt;
  w.dismissedAt = new Date().toISOString();
  render();
  if (!(await patch("work/" + id, { dismissedAt: w.dismissedAt }))) {
    w.dismissedAt = before;
    render();
    toast("Pas enregistré. Réessaie.");
  }
}
function toast(text) {
  const el = $("#ideaSaved");
  el.hidden = false;
  el.textContent = text;
}

/* -------------------------------------------------------------------- idea */
let ideaProject = null;
function paintIdea() {
  const r = parseRoute();
  const text = $("#ideaText").value.trim();
  const home = r.v === "home";
  const chips = $("#ideaChips");
  if (home && text) {
    chips.hidden = false;
    chips.innerHTML = projects()
      .map((p) => `<button class="chip" type="button" data-chip="${esc(p.id)}" aria-pressed="${ideaProject === p.id}">${esc(p.name)}</button>`)
      .join("");
  } else {
    chips.hidden = true;
  }
  $("#ideaSend").hidden = !text;
  $("#ideaSend").disabled = !text;
  $("#ideaSend").textContent = home && ideaProject ? `Garder pour ${projectName(ideaProject)}` : "Garder cette idée";
}
let savingIdea = false;
async function saveIdea(ev) {
  if (ev) ev.preventDefault();
  const box = $("#ideaText");
  const text = box.value.trim();
  if (!text || !db || savingIdea) return;
  savingIdea = true;
  const r = parseRoute();
  const pid = r.v === "project" ? r.pid : ideaProject || "general";
  const id = "idea-" + Date.now().toString(36);
  const item = { id, project: pid, kind: "idea", title: text.slice(0, 400), at: new Date().toISOString(), state: "open", by: "toi" };
  $("#ideaSend").disabled = true;
  try {
    await db.doc("items/" + id).set(item);
    box.value = "";
    box.style.height = "";
    ideaProject = null;
    paintIdea();
    const el = $("#ideaSaved");
    el.hidden = false;
    el.innerHTML = `${G.yes}<span>Gardée${pid !== "general" ? ` dans « Plus tard » de ${esc(projectName(pid))}` : ""}.</span>`;
  } catch (e) {
    toast("Idée non enregistrée. Réessaie.");
    $("#ideaSend").disabled = false;
  }
  savingIdea = false;
}

/* ------------------------------------------------------------------- voice */
const MONTH_ALOUD = { janv: "janvier", févr: "février", avr: "avril", juil: "juillet", sept: "septembre", oct: "octobre", nov: "novembre", déc: "décembre" };
/* The same sentence, said: no abbreviation, no quote marks, one full stop. */
const spoken = (t) =>
  String(t)
    .replace(/\u00a0/g, " ")
    .replace(/(\d+) h 00(?!\d)/g, "$1 heures")
    .replace(/(\d+) h (\d\d)(?!\d)/g, "$1 heures $2")
    .replace(/(\d+) h(?![\wÀ-ÿ])/g, "$1 heures")
    .replace(/(\d) min(?![\wÀ-ÿ])/g, "$1 minutes")
    .replace(/(janv|févr|avr|juil|sept|oct|nov|déc)\./g, (m, a) => MONTH_ALOUD[a])
    .replace(/[«»]/g, "")
    .replace(/ · /g, ", ")
    .replace(/~\//g, "")
    .replace(/\s{2,}/g, " ")
    .replace(/\s+([,.])/g, "$1")
    .replace(/([.?!])\.+/g, "$1")
    .trim();
function workAloud(w, withProject) {
  const st = stepsOf(w);
  return `En cours${withProject ? " sur " + projectName(w.project) : ""} : ${w.title}${st ? `, étape ${st.n} sur ${st.list.length}` : ""}.`;
}
function summary(r) {
  const out = [];
  if (r.v === "project") {
    const p = project(r.pid);
    if (!p) return out;
    out.push(`${p.name}. ${pulse(p.id).text}.`);
    for (const w of waitingNow(p.id)) out.push(`Un agent attend ta réponse : ${w.waiting || w.title}`);
    const todos = openTodos(p.id).filter((t) => t.state === "open");
    for (const t of todos) out.push(`À toi : ${t.title}`);
    for (const w of runningNow(p.id).slice(0, 3)) out.push(workAloud(w, false));
    const news = of(p.id, "news", "deploy").slice(0, 3);
    if (news.length) out.push("Quoi de neuf. " + news.map((n) => `${cap(when(n.at))} : ${n.title}.`).join(" "));
    const soon = soonest(jobsOf(p.id));
    if (soon) out.push(`Prochaine tâche prévue : ${jobName(soon)}, ${nextText(soon)}.`);
    return out.map(spoken);
  }
  const todos = openTodos().filter((t) => t.state === "open");
  const waits = waitingNow();
  const mine = todos.length + waits.length;
  out.push(mine ? (mine > 1 ? `${mine} choses t'attendent.` : "Une chose t'attend.") : "Rien n'attend ta décision.");
  for (const w of waits) out.push(`${projectName(w.project)} : un agent attend ta réponse. ${w.waiting || w.title}`);
  for (const t of todos.slice(0, 3)) out.push(`${projectName(t.project)} : ${t.title}`);
  for (const w of runningNow().slice(0, 3)) out.push(workAloud(w, true));
  for (const p of projects()) {
    const n = newCount(p.id);
    out.push(`${p.name}. ${pulse(p.id).text}.${n ? ` ${n > 1 ? n + " nouveautés" : "Une nouveauté"}.` : ""}`);
  }
  const building = buildsNow().filter((b) => b.state === "running");
  if (building.length) out.push(`En ce moment, ${building.length > 1 ? building.length + " builds tournent" : "un build tourne"} : ${building.slice(0, 3).map((b) => projectName(b.project) + (onMacs(b).length ? " sur " + onMacs(b).join(" et ") : "")).join(", ")}.`);
  const u = S.machines.usage;
  if (u && u.jobs) out.push(machineSentence(u));
  return out.map(spoken);
}
function paintSay() {
  const b = $("#say");
  b.setAttribute("aria-pressed", String(speaking));
  $("#sayLabel").textContent = speaking ? "Stop" : "Écouter";
  $("#sayIcon").setAttribute("d", speaking ? "M2 2h10v10H2z" : "M2 1.5v11l10-5.5z");
}
function stopSpeaking() {
  if (tts && speaking) {
    try {
      tts.stop();
    } catch (e) {
      /* nothing to stop */
    }
  }
  speaking = false;
  paintSay();
}
async function say() {
  if (!tts) return;
  if (speaking) return stopSpeaking();
  const lines = summary(parseRoute()).filter(Boolean).map((text) => ({ text: text.slice(0, 1900) }));
  if (!lines.length) return;
  speaking = true;
  paintSay();
  try {
    await tts.speak(lines, { language: "fr" });
  } catch (e) {
    if (e && (e.code === "not_granted" || e.code === "unavailable")) {
      tts = null;
      $("#say").hidden = true;
      toast("La lecture à voix haute n'est pas disponible ici.");
    }
  }
  speaking = false;
  paintSay();
}

/* ------------------------------------------------------------------ start */
function rowsOf(snap) {
  return (snap.docs || []).map((d) => {
    const data = typeof d.data === "function" ? d.data() : d;
    return Object.assign({}, data, { id: d.id || data.id });
  });
}
function listen(name) {
  const apply = (list) => {
    if (KEYED.has(name)) {
      const o = {};
      for (const row of list) o[row.id] = row;
      S[name] = o;
    } else {
      S[name] = list;
    }
    loaded.add(name);
    draw();
    trayNow();
    badgeNow();
  };
  try {
    db.collection(name).onSnapshot(
      (snap) => apply(rowsOf(snap)),
      () => {}
    );
  } catch (e) {
    /* this collection stays empty */
  }
}
let started = false;
async function start() {
  status = "loading";
  render();
  const timer = setTimeout(() => {
    if (!loaded.has("projects")) {
      status = "slow";
      render();
    }
  }, 10000);
  try {
    db = window.claude && window.claude.use ? await window.claude.use("db") : null;
  } catch (e) {
    db = null;
  }
  if (!db) {
    clearTimeout(timer);
    status = "nodb";
    render();
    return;
  }
  if (!started) {
    started = true;
    COLLECTIONS.forEach(listen);
  }
  initVoice();
  initLive();
  initDesk();
  render();
}
/* The device's own voice, for when Claude's is not offered here. Same two verbs. */
function deviceVoice() {
  const synth = window.speechSynthesis;
  if (!synth || typeof window.SpeechSynthesisUtterance !== "function") return null;
  try {
    synth.getVoices(); // some browsers only load their list once asked
  } catch (e) {
    return null;
  }
  return {
    speak(lines) {
      return new Promise((resolve, reject) => {
        synth.cancel();
        const french = synth.getVoices().filter((v) => /^fr/i.test(v.lang));
        const voice = french.find((v) => /fr[-_]FR/i.test(v.lang) && v.localService) || french.find((v) => /fr[-_]FR/i.test(v.lang)) || french[0];
        let started = false;
        lines.forEach((l, n) => {
          const u = new window.SpeechSynthesisUtterance(l.text);
          u.lang = "fr-FR";
          if (voice) u.voice = voice;
          u.onstart = () => (started = true);
          u.onerror = (e) => (e.error === "interrupted" || e.error === "canceled" ? resolve() : reject({ code: "unavailable" }));
          if (n === lines.length - 1) u.onend = resolve;
          synth.speak(u);
        });
        setTimeout(() => {
          if (!started && !synth.speaking && !synth.pending) reject({ code: "unavailable" });
        }, 3000);
      });
    },
    stop() {
      synth.cancel();
    },
  };
}
async function initVoice() {
  if (tts) return;
  try {
    tts = await window.claude.use("tts");
    if (!tts) tts = deviceVoice();
    if (tts && tts.onState) {
      tts.onState(({ state }) => {
        speaking = state === "speaking" || state === "paused";
        paintSay();
      });
    }
  } catch (e) {
    tts = deviceVoice();
  }
  draw();
}

$("#view").addEventListener("click", (ev) => {
  const act = ev.target.closest("[data-act]");
  if (act) {
    const a = act.dataset.act;
    if (a === "answer") answer(act.dataset.id, Number(act.dataset.i));
    else if (a === "undo") undo(act.dataset.id);
    else if (a === "toggle") {
      const id = act.dataset.id;
      if (openCards.has(id)) openCards.delete(id);
      else openCards.add(id);
      render();
    }
    else if (a === "drop") drop(act.dataset.id);
    else if (a === "refresh") refreshNow();
    else if (a === "allow") allowHere();
    else if (a === "reader") readOnly();
    else if (a === "perms") managePerms();
    else if (a === "install") installApp(false);
    else if (a === "open-app") installApp(true);
    else if (a === "retry") start();
    else if (a === "more-journal") {
      journalMax += 40;
      render();
    }
    return;
  }
  const doc = ev.target.closest("a[data-doc]");
  if (doc) markSeen("d-" + doc.dataset.doc);
});
$("#back").addEventListener("click", (ev) => {
  if (stack.length > 1) {
    ev.preventDefault();
    history.back();
  }
});
$("#say").addEventListener("click", say);
$("#idea").addEventListener("submit", saveIdea);
$("#ideaSend").addEventListener("click", saveIdea);
$("#ideaText").addEventListener("keydown", (ev) => {
  if (ev.key === "Enter" && !ev.shiftKey && !ev.isComposing) saveIdea(ev);
});
$("#ideaText").addEventListener("input", (ev) => {
  const box = ev.target;
  box.style.height = "auto";
  box.style.height = Math.min(box.scrollHeight + 2, 220) + "px";
  $("#ideaSaved").hidden = true;
  paintIdea();
});
$("#ideaChips").addEventListener("click", (ev) => {
  const chip = ev.target.closest("[data-chip]");
  if (!chip) return;
  ideaProject = ideaProject === chip.dataset.chip ? null : chip.dataset.chip;
  paintIdea();
});
window.addEventListener("hashchange", onRoute);
window.addEventListener("scroll", () => scrollOf.set(location.hash || "#accueil", window.scrollY), { passive: true });
document.addEventListener("visibilitychange", () => {
  if (!document.hidden && loaded.has("projects")) render();
});

/* "Actif il y a 3 min" moves by itself, once a minute, while the page is on screen. */
setInterval(() => {
  if (!document.hidden && loaded.has("projects")) render();
}, 60000);

stack.push(location.hash || "#accueil");
start().then(onRoute);
