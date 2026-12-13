#!/usr/bin/python3
"""One page for every background automation on this Mac.

Reads every LaunchAgent in ~/Library/LaunchAgents (plus, listed only, the
system-wide /Library ones), asks launchd for each one's state, keeps a small
history of what changed since the previous snapshot, and writes a static HTML
page. Run every 10 minutes by the LaunchAgent io.github.cflorion.automations
(`make automations`); `automations` in a terminal refreshes and opens it.

launchd keeps no history of its own (its run counter resets at reboot), so the
history is built here: each snapshot compares the run counter, last exit code,
PID and log file dates with the previous snapshot and records the difference.

Code and docs in English; the page itself is in French (it is shown on the Mac).
Uses only the macOS system Python (no packages).
"""
import datetime as dt
import html
import json
import os
import plistlib
import re
import socket
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
UID = os.getuid()
STATE_DIR = HOME / ".local/state/automations"
STATE_FILE = STATE_DIR / "state.json"
HISTORY_FILE = STATE_DIR / "history.jsonl"
PAGE = STATE_DIR / "index.html"
HISTORY_KEEP = 5000          # lines kept in history.jsonl
LOG_TAIL = 25                # lines of each log shown on the page
SELF_LABEL = "io.github.cflorion.automations"

# Agents installed by an app or a package manager, not written for this Mac.
VENDOR_PREFIXES = ("com.google.", "homebrew.mxcl.", "sh.brew.", "com.koekeishiya.",
                   "com.apple.", "us.zoom.", "com.microsoft.", "com.logi")

JOURS = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
        "septembre", "octobre", "novembre", "décembre"]


# ---------------------------------------------------------------- reading --

def load_plist(path):
    try:
        with open(path, "rb") as f:
            return plistlib.load(f)
    except Exception:
        return None


def launchctl_state(label):
    """State launchd reports for a job of the user's GUI domain."""
    try:
        out = subprocess.run(["launchctl", "print", f"gui/{UID}/{label}"],
                             capture_output=True, text=True, timeout=10).stdout
    except Exception:
        out = ""
    if not out:
        return {"loaded": False}
    st = {"loaded": True, "running": False, "pid": None, "runs": None,
          "exit": None, "signal": None}
    # Only the job's own top-level keys (one tab deep), not nested endpoints.
    for line in out.splitlines():
        if not line.startswith("\t") or line.startswith("\t\t"):
            continue
        k, _, v = line.strip().partition(" = ")
        if k == "state":
            st["running"] = v == "running"
        elif k == "pid":
            st["pid"] = int(v) if v.isdigit() else None
        elif k == "runs":
            st["runs"] = int(v) if v.isdigit() else None
        elif k == "last exit code":
            m = re.match(r"-?\d+", v)
            st["exit"] = int(m.group()) if m else None
        elif k == "last terminating signal":
            st["signal"] = v
    return st


def mtime(path):
    try:
        return Path(path).stat().st_mtime
    except Exception:
        return None


def tail(path, n=LOG_TAIL):
    try:
        with open(path, "rb") as f:
            f.seek(0, 2)
            size = f.tell()
            f.seek(max(0, size - 64 * 1024))
            lines = f.read().decode("utf-8", "replace").splitlines()
        return lines[-n:]
    except Exception:
        return None


# --------------------------------------------------------------- schedule --

def calendar_entries(sci):
    return sci if isinstance(sci, list) else [sci]


def matches(e, t):
    wd = (t.weekday() + 1) % 7  # launchd: 0 (or 7) = Sunday
    if "Month" in e and e["Month"] != t.month:
        return False
    if "Day" in e and e["Day"] != t.day:
        return False
    if "Weekday" in e and e["Weekday"] % 7 != wd:
        return False
    if "Hour" in e and e["Hour"] != t.hour:
        return False
    if "Minute" in e and e["Minute"] != t.minute:
        return False
    return True


def next_calendar(sci, now):
    """Next minute matching any StartCalendarInterval entry (within ~13 months)."""
    best = None
    for e in calendar_entries(sci):
        t = now.replace(second=0, microsecond=0) + dt.timedelta(minutes=1)
        for _ in range(400):  # days
            day_ok = (("Month" not in e or e["Month"] == t.month) and
                      ("Day" not in e or e["Day"] == t.day) and
                      ("Weekday" not in e or e["Weekday"] % 7 == (t.weekday() + 1) % 7))
            if day_ok:
                hours = [e["Hour"]] if "Hour" in e else range(24)
                mins = [e["Minute"]] if "Minute" in e else range(60)
                found = None
                for h in hours:
                    for m in mins:
                        c = t.replace(hour=h, minute=m)
                        if c >= t:
                            found = c
                            break
                    if found:
                        break
                if found:
                    if best is None or found < best:
                        best = found
                    break
            t = (t + dt.timedelta(days=1)).replace(hour=0, minute=0)
    return best


def describe_calendar(sci):
    parts = []
    for e in calendar_entries(sci):
        hm = ""
        if "Hour" in e:
            hm = f"à {e['Hour']:02d}:{e.get('Minute', 0):02d}"
        elif "Minute" in e:
            hm = f"chaque heure à :{e['Minute']:02d}"
        else:
            hm = "chaque minute"
        if "Weekday" in e:
            day = f"le {JOURS[(e['Weekday'] - 1) % 7]}"
        elif "Day" in e:
            day = f"le {e['Day']} du mois" + (f" de {MOIS[e['Month'] - 1]}" if "Month" in e else "")
        else:
            day = "tous les jours" if "Hour" in e else ""
        parts.append(" ".join(p for p in (day, hm) if p))
    return " ; ".join(parts)


def every(seconds):
    if seconds % 86400 == 0:
        n = seconds // 86400
        return "tous les jours" if n == 1 else f"tous les {n} jours"
    if seconds % 3600 == 0:
        n = seconds // 3600
        return "toutes les heures" if n == 1 else f"toutes les {n} h"
    if seconds % 60 == 0:
        return f"toutes les {seconds // 60} min"
    return f"toutes les {seconds} s"


# ---------------------------------------------------------------- jobs --

def is_vendor(label):
    return label.startswith(VENDOR_PREFIXES)


def collect_jobs():
    jobs = []
    for path in sorted((HOME / "Library/LaunchAgents").glob("*.plist")):
        p = load_plist(path)
        if not p or not p.get("Label"):
            continue
        label = p["Label"]
        args = p.get("ProgramArguments") or ([p["Program"]] if p.get("Program") else [])
        logs = []
        for key in ("StandardOutPath", "StandardErrorPath"):
            v = p.get(key)
            if v and v not in logs:
                logs.append(v)
        keep = p.get("KeepAlive")
        sci = p.get("StartCalendarInterval")
        interval = p.get("StartInterval")
        watch = p.get("WatchPaths") or p.get("QueueDirectories")
        if sci:
            kind = "calendar"
            when = describe_calendar(sci)
        elif interval:
            kind = "interval"
            when = every(interval)
        elif keep:
            kind = "service"
            when = "en permanence (relancé s’il s’arrête)"
        elif watch:
            kind = "watch"
            when = "quand un fichier surveillé change"
        elif p.get("RunAtLoad"):
            kind = "login"
            when = "à l’ouverture de session"
        else:
            kind = "manual"
            when = "à la demande"
        extra = []
        if watch and kind != "watch":
            extra.append("et quand un fichier surveillé change")
        if p.get("RunAtLoad") and kind in ("calendar", "interval"):
            extra.append("et à l’ouverture de session")
        if extra:
            when += " " + ", ".join(extra)
        jobs.append({
            "label": label, "plist": str(path), "args": args, "logs": logs,
            "kind": kind, "when": when, "sci": sci, "interval": interval,
            "vendor": is_vendor(label), "disabled": bool(p.get("Disabled")),
        })
    return jobs


def system_jobs():
    out = []
    for d in ("/Library/LaunchAgents", "/Library/LaunchDaemons"):
        for path in sorted(Path(d).glob("*.plist")):
            p = load_plist(path) or {}
            out.append({"label": p.get("Label") or path.stem, "where": d})
    return out


# -------------------------------------------------------------- snapshot --

def snapshot(jobs, now):
    prev = {}
    try:
        prev = json.loads(STATE_FILE.read_text())
    except Exception:
        pass
    events = []
    state = {}
    ts = now.isoformat(timespec="seconds")
    for j in jobs:
        st = launchctl_state(j["label"])
        st["log_mtime"] = max([m for m in (mtime(l) for l in j["logs"]) if m] or [0]) or None
        old = prev.get(j["label"], {})
        # carried forward between snapshots
        st["last_run"] = old.get("last_run")
        st["last_run_exit"] = old.get("last_run_exit")
        st["first_seen"] = old.get("first_seen", ts)

        def ev(kind, **kw):
            events.append({"t": ts, "label": j["label"], "event": kind, **kw})

        if old:
            if st["loaded"] and not old.get("loaded"):
                ev("chargé")
            if not st["loaded"] and old.get("loaded"):
                ev("déchargé")
            runs, oruns = st.get("runs"), old.get("runs")
            if runs is not None and oruns is not None and runs != oruns:
                n = runs - oruns if runs > oruns else runs  # counter reset at reboot/reload
                code = st.get("exit")
                if st.get("running") and j["kind"] == "service":
                    ev("relancé", count=n, pid=st.get("pid"), exit=code, signal=st.get("signal"))
                else:
                    ev("exécuté", count=n, exit=code, signal=st.get("signal"),
                       running=st.get("running"))
                st["last_run"] = ts
                st["last_run_exit"] = code
            elif st.get("pid") and old.get("pid") and st["pid"] != old["pid"]:
                ev("relancé", pid=st["pid"], exit=st.get("exit"))
                st["last_run"] = ts
            if (st.get("log_mtime") and old.get("log_mtime")
                    and st["log_mtime"] > old["log_mtime"] and j["kind"] != "service"
                    and not (runs is not None and oruns is not None and runs != oruns)):
                # wrote to its log without a new launch (a long run, or a reload)
                ev("a écrit dans son journal")
        else:
            ev("découvert", runs=st.get("runs"), exit=st.get("exit"))
        if st.get("running") and j["kind"] not in ("service", "login") and not st.get("last_run"):
            st["last_run"] = ts
        state[j["label"]] = st
    gone = set(prev) - {j["label"] for j in jobs}
    for label in sorted(gone):
        events.append({"t": ts, "label": label, "event": "supprimé"})

    STATE_DIR.mkdir(parents=True, exist_ok=True)
    tmp = STATE_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1, ensure_ascii=False))
    tmp.replace(STATE_FILE)
    if events:
        lines = []
        if HISTORY_FILE.exists():
            lines = HISTORY_FILE.read_text().splitlines()
        lines += [json.dumps(e, ensure_ascii=False) for e in events]
        HISTORY_FILE.write_text("\n".join(lines[-HISTORY_KEEP:]) + "\n")
    return state


def read_history():
    out = []
    try:
        for line in HISTORY_FILE.read_text().splitlines():
            try:
                out.append(json.loads(line))
            except Exception:
                pass
    except Exception:
        pass
    return out


# ------------------------------------------------------------------ page --

def fmt_time(t, now):
    if t is None:
        return "—"
    if isinstance(t, (int, float)):
        t = dt.datetime.fromtimestamp(t)
    elif isinstance(t, str):
        t = dt.datetime.fromisoformat(t)
    d = (t.date() - now.date()).days
    hm = t.strftime("%H:%M")
    if d == 0:
        return f"aujourd’hui {hm}"
    if d == -1:
        return f"hier {hm}"
    if d == 1:
        return f"demain {hm}"
    return f"{JOURS[t.weekday()]} {t.day} {MOIS[t.month - 1]} {hm}"


def status(j, st):
    """(css class, French text)"""
    if j["disabled"]:
        return "off", "désactivé"
    if not st.get("loaded"):
        return "off", "non chargé"
    if j["kind"] == "service":
        if st.get("running"):
            return "ok", f"en marche (pid {st['pid']})"
        return "bad", "arrêté"
    if st.get("running"):
        return ("ok", "en marche") if j["kind"] in ("login", "watch") else ("run", "en cours")
    if st.get("signal") and st.get("exit") is None:
        return "bad", f"tué ({st['signal']})"
    code = st.get("exit")
    if code is None:
        return "wait", "pas encore lancé"
    if code == 0:
        return "ok", "OK"
    return "bad", f"échec (code {code})"


def next_run(j, st, now):
    if j["disabled"] or not st.get("loaded"):
        return "—"
    if j["kind"] == "calendar":
        n = next_calendar(j["sci"], now)
        return fmt_time(n, now) if n else "—"
    if j["kind"] == "interval":
        last = st.get("last_run")
        base = dt.datetime.fromisoformat(last) if last else (
            dt.datetime.fromtimestamp(st["log_mtime"]) if st.get("log_mtime") else None)
        if base:
            n = base + dt.timedelta(seconds=j["interval"])
            if n > now:
                return "vers " + fmt_time(n, now)
        sec = j["interval"]
        span = (f"{sec // 3600} h" if sec % 3600 == 0 else
                f"{sec // 60} min" if sec % 60 == 0 else f"{sec} s")
        return "d’ici " + span
    if j["kind"] == "service":
        return "en continu"
    return "—"


def last_run(j, st, now):
    if j["kind"] == "service" or (j["kind"] == "login" and st.get("running")):
        return "—"
    candidates = [c for c in (st.get("last_run"),) if c]
    t = candidates[0] if candidates else None
    if not t and st.get("log_mtime"):
        return fmt_time(st["log_mtime"], now) + " <span class=muted>(journal)</span>"
    if not t:
        return "—"
    return fmt_time(t, now)


def describe_event(e):
    k = e["event"]
    if k == "exécuté":
        n = e.get("count") or 1
        s = "exécuté" if n == 1 else f"exécuté {n} fois"
        if e.get("running"):
            s += ", en cours"
        elif e.get("signal") and e.get("exit") is None:
            s += f", tué ({e['signal']})"
        elif e.get("exit") not in (None, 0):
            s += f", <b>échec (code {e['exit']})</b>"
        elif e.get("exit") == 0:
            s += ", OK"
        return s
    if k == "relancé":
        s = "relancé"
        if e.get("count") and e["count"] > 1:
            s += f" {e['count']} fois"
        if e.get("signal"):
            s += f" (arrêt précédent : {e['signal']})"
        elif e.get("exit") not in (None, 0):
            s += f" (arrêt précédent : code {e['exit']})"
        return s
    return k


def esc(s):
    return html.escape(str(s))


def short_cmd(args):
    s = " ".join(args)
    return s.replace(str(HOME), "~")


CSS = """
body{font:16px/1.45 -apple-system,system-ui,sans-serif;color:#000;background:#fff;margin:24px auto;max-width:1100px;padding:0 16px}
h1{font-size:24px;margin:0 0 4px}h2{font-size:19px;margin:32px 0 8px;border-bottom:2px solid #000;padding-bottom:4px}
.muted{color:#444}table{border-collapse:collapse;width:100%}
th,td{text-align:left;vertical-align:top;padding:6px 8px;border-bottom:1px solid #999}
th{font-weight:600;border-bottom:2px solid #000}
.st{font-weight:600;white-space:nowrap}.bad{background:#000;color:#fff;padding:1px 6px}
.ok::before{content:"✓ "}.run::before{content:"▶ "}.off,.wait{color:#444}
code,pre{font:13px/1.4 ui-monospace,Menlo,monospace}pre{white-space:pre-wrap;border:1px solid #999;padding:8px;margin:6px 0;max-height:420px;overflow:auto}
details{margin:6px 0 14px}summary{cursor:pointer;font-weight:600}
a{color:#000}.job{border-top:1px solid #999;padding-top:10px;margin-top:10px}
"""


def render(jobs, state, history, now):
    host = socket.gethostname().split(".")[0]
    try:
        host = subprocess.run(["scutil", "--get", "ComputerName"], capture_output=True,
                              text=True, timeout=5).stdout.strip() or host
    except Exception:
        pass
    mine = [j for j in jobs if not j["vendor"] and j["label"] != SELF_LABEL]
    vendor = [j for j in jobs if j["vendor"]]
    failing = [j for j in mine if status(j, state[j["label"]])[0] == "bad"]

    def table(rows):
        h = ["<table><tr><th>Automatisation</th><th>Quand</th><th>Dernier passage</th>"
             "<th>Prochain</th><th>État</th></tr>"]
        for j in rows:
            st = state[j["label"]]
            cls, txt = status(j, st)
            h.append(f"<tr><td><a href='#{esc(j['label'])}'>{esc(j['label'])}</a></td>"
                     f"<td>{esc(j['when'])}</td><td>{last_run(j, st, now)}</td>"
                     f"<td>{esc(next_run(j, st, now))}</td>"
                     f"<td class=st><span class='{cls}'>{esc(txt)}</span></td></tr>")
        h.append("</table>")
        return "\n".join(h)

    by_label = {}
    for e in history:
        by_label.setdefault(e["label"], []).append(e)

    def details(j):
        st = state[j["label"]]
        h = [f"<div class=job id='{esc(j['label'])}'><b>{esc(j['label'])}</b>",
             f"<div class=muted>{esc(j['when'])} · lancé {st.get('runs') if st.get('runs') is not None else '?'} fois "
             f"depuis le dernier redémarrage ou rechargement</div>",
             f"<div><code>{esc(short_cmd(j['args']))}</code></div>"]
        evs = [e for e in by_label.get(j["label"], []) if e["event"] != "découvert"][-12:]
        if evs:
            h.append("<details><summary>Historique</summary><ul>")
            for e in reversed(evs):
                h.append(f"<li>{esc(fmt_time(e['t'], now))} — {describe_event(e)}</li>")
            h.append("</ul></details>")
        for lp in j["logs"]:
            lines = tail(lp)
            note = " (dans /tmp : effacé au redémarrage)" if lp.startswith(("/tmp", "/private/tmp")) else ""
            m = mtime(lp)
            label = f"Journal {esc(lp.replace(str(HOME), '~'))}{note}"
            if lines is None:
                h.append(f"<div class=muted>{label} : absent</div>")
                continue
            h.append(f"<details><summary>{label} — modifié {esc(fmt_time(m, now))}</summary>"
                     f"<pre>{esc(chr(10).join(lines)) or '(vide)'}</pre></details>")
        if not j["logs"]:
            h.append("<div class=muted>Pas de journal configuré.</div>")
        h.append("</div>")
        return "\n".join(h)

    recent = [e for e in history if e["event"] != "découvert"
              and not e["label"] == SELF_LABEL][-150:]
    out = [f"<!DOCTYPE html><html lang=fr><head><meta charset=utf-8>",
           f"<title>Automatisations — {esc(host)}</title><style>{CSS}</style></head><body>",
           f"<h1>Automatisations de {esc(host)}</h1>",
           f"<div class=muted>Mis à jour {esc(fmt_time(now, now))} · actualisé toutes les 10 min "
           f"(commande <code>automations</code> pour forcer)</div>"]
    if failing:
        out.append("<h2>À regarder</h2><ul>")
        for j in failing:
            out.append(f"<li><a href='#{esc(j['label'])}'>{esc(j['label'])}</a> : "
                       f"<span class=bad>{esc(status(j, state[j['label']])[1])}</span></li>")
        out.append("</ul>")
    out.append("<h2>Mes automatisations</h2>")
    out.append(table(mine))
    out.append("<h2>Historique récent</h2>")
    if recent:
        out.append("<table><tr><th>Quand</th><th>Automatisation</th><th>Événement</th></tr>")
        for e in reversed(recent):
            out.append(f"<tr><td>{esc(fmt_time(e['t'], now))}</td><td>{esc(e['label'])}</td>"
                       f"<td>{describe_event(e)}</td></tr>")
        out.append("</table>")
    else:
        out.append("<p class=muted>Rien encore : l’historique se remplit à chaque relevé.</p>")
    out.append("<h2>Détails et journaux</h2>")
    out += [details(j) for j in mine]
    if vendor:
        out.append("<h2>Installées par des apps ou Homebrew</h2>")
        out.append(table(vendor))
    sysj = system_jobs()
    if sysj:
        out.append("<h2>Au niveau du système</h2><p class=muted>Installées par des apps "
                   "pour tous les comptes ; leur état demande les droits administrateur.</p><ul>")
        out += [f"<li>{esc(s['label'])} <span class=muted>({esc(s['where'])})</span></li>" for s in sysj]
        out.append("</ul>")
    try:
        cron = subprocess.run(["crontab", "-l"], capture_output=True, text=True, timeout=5).stdout
    except Exception:
        cron = ""
    cron_lines = [l for l in cron.splitlines() if l.strip() and not l.lstrip().startswith("#")]
    if cron_lines:
        out.append("<h2>Crontab</h2><pre>" + esc("\n".join(cron_lines)) + "</pre>")
    out.append("</body></html>")
    tmp = PAGE.with_suffix(".tmp")
    tmp.write_text("\n".join(out))
    tmp.replace(PAGE)


def main():
    now = dt.datetime.now()
    jobs = collect_jobs()
    state = snapshot(jobs, now)
    render(jobs, state, read_history(), now)
    if "--open" in sys.argv:
        subprocess.run(["open", str(PAGE)])
    else:
        print(PAGE)


if __name__ == "__main__":
    main()
