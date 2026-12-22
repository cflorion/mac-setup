#!/usr/bin/env python3
"""Pulse collector: the facts no agent has to write.

Reads GitHub Actions through `gh api` and this repo's own files (posts.txt,
launchd/, pulse/*.json), then writes one JSON file per Pulse document under
--out, plus manifest.json (document path -> file, write mode). No AI, no
secret, standard library only. The session that runs it sends the files to
the Pulse database (see pulse/README.md).
"""

from __future__ import annotations

import argparse
import base64
import json
import plistlib
import re
import statistics
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
MONTHS = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."]
DAYS = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
MACS = ("old", "retro", "gloss", "mat")
# runner-pool names: <role>-<group>-<slot>-<epoch>[-<mac>]
POOL_NAME = re.compile(r"^(desktop|laptop)-(.+)-(\d+)-(\d{9,})(?:-(%s))?$" % "|".join(MACS))


def log(*parts):
    print(*parts, file=sys.stderr, flush=True)


def gh(path: str, tries: int = 3):
    """GET a GitHub REST path with gh; None when GitHub refuses it."""
    for attempt in range(tries):
        proc = subprocess.run(["gh", "api", path], capture_output=True, text=True)
        if proc.returncode == 0:
            try:
                return json.loads(proc.stdout)
            except json.JSONDecodeError:
                return None
        if "404" in proc.stderr or "403" in proc.stderr:
            return None
        time.sleep(2 * (attempt + 1))
    log("gh api failed:", path, proc.stderr.strip()[:200])
    return None


def parse(ts: str | None) -> datetime | None:
    if not ts:
        return None
    return datetime.fromisoformat(ts.replace("Z", "+00:00"))


def iso(dt: datetime | None) -> str | None:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ") if dt else None


def fr_date(dt: datetime, tz: ZoneInfo) -> str:
    local = dt.astimezone(tz)
    return f"{local.day}{'er' if local.day == 1 else ''} {MONTHS[local.month - 1]}"


def slug(text: str) -> str:
    out = re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")
    return out[:48] or "x"


def median(values):
    return round(statistics.median(values), 1) if values else None


# ---------------------------------------------------------------- GitHub runs


def fetch_runs(repo: str, since: datetime, now: datetime) -> list[dict]:
    """Every workflow run created since `since`. Asked week by week because
    GitHub stops a listing at 1000 results."""
    runs, start = {}, since
    while start < now:
        end = min(start + timedelta(days=7), now + timedelta(days=1))
        window = f"{start:%Y-%m-%d}..{end:%Y-%m-%d}"
        page = 1
        while page <= 10:
            data = gh(f"repos/{repo}/actions/runs?per_page=100&page={page}&created={window}")
            batch = (data or {}).get("workflow_runs", [])
            for r in batch:
                runs[r["id"]] = r
            if len(batch) < 100:
                break
            page += 1
        start = end
    return sorted(runs.values(), key=lambda r: r["created_at"])


def run_record(r: dict) -> dict:
    started = parse(r.get("run_started_at") or r.get("created_at"))
    updated = parse(r.get("updated_at"))
    done = r.get("status") == "completed"
    minutes = None
    if done and started and updated and updated >= started:
        minutes = round((updated - started).total_seconds() / 60, 1)
    return {
        "id": r["id"],
        "name": r.get("name") or "?",
        "event": r.get("event"),
        "branch": r.get("head_branch"),
        "status": r.get("status"),
        "result": r.get("conclusion"),
        "at": started,
        "created": parse(r.get("created_at")),
        "end": updated if done else None,
        "min": minutes,
        "url": r.get("html_url"),
        "path": r.get("path"),
    }


def is_noise(rec: dict) -> bool:
    """Dependabot's own runs and runs that did nothing."""
    return rec["event"] == "dynamic" or " - Update #" in rec["name"] or rec["result"] == "skipped"


def workflow_kind(name: str, kinds: dict) -> str:
    if name in kinds:
        return kinds[name]
    low = name.lower()
    if re.search(r"deploy|publish|release|déploie", low):
        return "deploy"
    if re.search(r"test|valid|parity|journey|client|provider|smoke|drill|check|policy|politique|vérif", low):
        return "test"
    return "build"


def result_word(result: str | None, status: str | None) -> str:
    if status != "completed":
        return "running"
    return {"success": "ok", "failure": "fail", "timed_out": "fail", "cancelled": "cancel"}.get(result or "", "other")


def health_doc(project: dict, runs: list[dict], now: datetime, tz: ZoneInfo, days: int) -> dict:
    kinds = project.get("kinds", {})
    branch = project.get("branch", "main")
    by_name: dict[str, list[dict]] = {}
    for rec in runs:
        if not is_noise(rec):
            by_name.setdefault(rec["name"], []).append(rec)

    first_day = (now - timedelta(days=days - 1)).astimezone(tz).date()
    all_days = [first_day + timedelta(days=i) for i in range(days)]
    workflows, deploys = [], []
    for name, recs in by_name.items():
        kind = workflow_kind(name, kinds)
        finished = [r for r in recs if r["status"] == "completed" and r["result"] in ("success", "failure", "timed_out")]
        ok = [r for r in finished if r["result"] == "success"]
        timed = [r["min"] for r in (ok or finished) if r["min"] is not None]
        # State of the default branch: the last finished run there (scheduled
        # and manual runs count, pull requests do not).
        trunk = [r for r in finished if r["branch"] == branch and r["event"] != "pull_request"]
        failing_since, streak = None, 0
        for r in reversed(trunk):
            if r["result"] == "success":
                break
            failing_since, streak = r["at"], streak + 1
        last = recs[-1]
        last_ok = ok[-1]["at"] if ok else None
        series = []
        for day in all_days:
            of_day = [r for r in finished if r["at"].astimezone(tz).date() == day]
            good = [r["min"] for r in of_day if r["result"] == "success" and r["min"] is not None]
            anyt = [r["min"] for r in of_day if r["min"] is not None]
            series.append({
                "d": day.isoformat(),
                "n": len(of_day),
                "fail": sum(1 for r in of_day if r["result"] != "success"),
                "med": median(good or anyt),
            })
        workflows.append({
            "name": name,
            "file": last["path"],
            "kind": kind,
            "runs": len(finished),
            "ok": len(ok),
            "fail": len(finished) - len(ok),
            "okRate": round(100 * len(ok) / len(finished)) if finished else None,
            "medMin": median(timed),
            "maxMin": max(timed) if timed else None,
            "last": {
                "id": last["id"],
                "at": iso(last["at"]),
                "result": result_word(last["result"], last["status"]),
                "min": last["min"],
                "url": last["url"],
                "branch": last["branch"],
                "event": last["event"],
            },
            "lastOkAt": iso(last_ok),
            "failingSince": iso(failing_since),
            "failStreak": streak,
            "onTrunk": bool(trunk),
            "series": series,
        })
        if kind == "deploy":
            for r in finished[-8:]:
                deploys.append({"at": iso(r["at"]), "ok": r["result"] == "success", "name": name, "min": r["min"], "url": r["url"]})

    order = {"build": 0, "test": 1, "deploy": 2}
    workflows.sort(key=lambda w: (order.get(w["kind"], 3), -(w["runs"] or 0)))
    deploys.sort(key=lambda d: d["at"], reverse=True)

    per_day = []
    for day in all_days:
        of_day = [r for r in runs if not is_noise(r) and r["status"] == "completed" and r["at"].astimezone(tz).date() == day]
        per_day.append({
            "d": day.isoformat(),
            "runs": len(of_day),
            "fail": sum(1 for r in of_day if r["result"] in ("failure", "timed_out")),
            "min": round(sum(r["min"] or 0 for r in of_day)),
        })

    main_name = project.get("main_workflow")
    main = next((w for w in workflows if w["name"] == main_name), None)
    failing = [w for w in workflows if w["failingSince"]]
    running = [r for r in runs if r["status"] in ("in_progress", "queued") and not is_noise(r)]
    if not workflows:
        level, headline = "none", "Pas de vérification automatique"
    elif main and main["failingSince"]:
        level = "alert"
        headline = f"Le build principal échoue depuis le {fr_date(parse(main['failingSince']), tz)}"
    elif failing:
        level = "watch"
        n = len(failing)
        headline = f"{n} vérification{'s' if n > 1 else ''} sur {len(workflows)} en échec"
        if n == 1:
            headline = f"« {failing[0]['name']} » échoue depuis le {fr_date(parse(failing[0]['failingSince']), tz)}"
    else:
        level, headline = "ok", "Toutes les vérifications passent"

    return {
        "project": project["id"],
        "refreshedAt": iso(now),
        "windowDays": days,
        "level": level,
        "headline": headline,
        "main": main_name if main else None,
        "failing": [{"name": w["name"], "since": w["failingSince"], "streak": w["failStreak"], "url": w["last"]["url"], "run": w["last"]["id"]} for w in failing],
        "running": [{"name": r["name"], "since": iso(r["at"]), "url": r["url"]} for r in running[-5:]],
        "workflows": workflows,
        "days": per_day,
        "deploys": deploys[:10],
    }


# ------------------------------------------------------- scheduled workflows


def cron_field(field: str, low: int, high: int) -> set[int]:
    out: set[int] = set()
    for part in field.split(","):
        step = 1
        if "/" in part:
            part, step_text = part.split("/", 1)
            step = int(step_text)
        if part in ("*", ""):
            start, end = low, high
        elif "-" in part:
            a, b = part.split("-", 1)
            start, end = int(a), int(b)
        else:
            start = end = int(part)
            if step > 1:
                end = high
        out.update(range(start, end + 1, step))
    return out


def cron_matcher(expr: str):
    """Tells whether a UTC minute matches a 5-field cron (GitHub schedules are UTC); None when it cannot be read."""
    try:
        m, h, dom, mon, dow = expr.split()
        minutes, hours = cron_field(m, 0, 59), cron_field(h, 0, 23)
        doms, mons = cron_field(dom, 1, 31), cron_field(mon, 1, 12)
        dows = {d % 7 for d in cron_field(dow, 0, 7)}
    except (ValueError, TypeError):
        return None

    def match(t: datetime) -> bool:
        if t.minute not in minutes or t.hour not in hours or t.month not in mons:
            return False
        dom_ok, dow_ok = t.day in doms, (t.weekday() + 1) % 7 in dows
        return (dom == "*" and dow_ok) or (dow == "*" and dom_ok) or (dom != "*" and dow != "*" and (dom_ok or dow_ok))

    return match


def cron_walk(expr: str, start: datetime, step: int) -> datetime | None:
    match = cron_matcher(expr)
    t = start.astimezone(timezone.utc).replace(second=0, microsecond=0)
    for _ in range(60 * 24 * 32 if match else 0):
        if match(t):
            return t
        t += timedelta(minutes=step)
    return None


def cron_next(expr: str, after: datetime) -> datetime | None:
    """Next UTC time a 5-field cron matches, after that moment."""
    return cron_walk(expr, after + timedelta(minutes=1), 1)


def cron_prev(expr: str, at: datetime) -> datetime | None:
    """Last UTC time a 5-field cron matched, at that moment or before."""
    return cron_walk(expr, at, -1)


def cron_words(expr: str, tz: ZoneInfo, now: datetime) -> str | None:
    """Plain French for the simple shapes; None for the rest."""
    try:
        m, h, dom, mon, dow = expr.split()
    except ValueError:
        return None
    if dom != "*" or mon != "*":
        return None
    if m.isdigit() and h.isdigit():
        local = now.astimezone(timezone.utc).replace(hour=int(h), minute=int(m)).astimezone(tz)
        clock = f"{local.hour} h {local.minute:02d}"
        if dow == "*":
            return f"tous les jours à {clock}"
        if dow in ("1-5", "MON-FRI"):
            return f"du lundi au vendredi à {clock}"
        if dow.isdigit():
            return f"chaque {DAYS[(int(dow) - 1) % 7]} à {clock}"
        return None
    if m.isdigit() and dow == "*":
        if h == "*":
            return "toutes les heures"
        step = re.fullmatch(r"\*/(\d+)", h)
        if step:
            return f"toutes les {step.group(1)} h"
    if dow == "*" and h == "*":
        step = re.fullmatch(r"\*/(\d+)", m)
        if step:
            return f"toutes les {step.group(1)} min"
    return None


def workflow_crons(repo: str) -> dict[str, list[str]]:
    """Workflow name -> its cron lines, read from the workflow files."""
    out: dict[str, list[str]] = {}
    data = gh(f"repos/{repo}/actions/workflows?per_page=100") or {}
    for wf in data.get("workflows", []):
        if wf.get("state") != "active" or not str(wf.get("path", "")).startswith(".github/"):
            continue
        content = gh(f"repos/{repo}/contents/{wf['path']}")
        if not content or "content" not in content:
            continue
        text = base64.b64decode(content["content"]).decode("utf-8", "replace")
        crons = re.findall(r"^\s*-\s*cron:\s*['\"]?([^'\"#\n]+?)['\"]?\s*(?:#.*)?$", text, re.M)
        if crons:
            out[wf["name"]] = [c.strip() for c in crons]
    return out


LATE_MIN = 30  # GitHub starts a schedule a few minutes after its hour; past this, the page tells the real hour


def schedule_delay(exprs: list[str], recs: list[dict]) -> int:
    """Minutes GitHub usually waits before it starts this schedule: the median of its last five runs, 0 when on time."""
    lags = []
    for r in recs[-5:]:
        planned = [p for p in (cron_prev(e, r["created"]) for e in exprs) if p] if r.get("created") else []
        if planned:
            lags.append((r["created"] - max(planned)).total_seconds() / 60)
    late = round(statistics.median(lags)) if len(lags) >= 3 else 0
    return late if late >= LATE_MIN else 0


def scheduled_docs(project: dict, runs: list[dict], crons: dict, now: datetime, tz: ZoneInfo) -> dict[str, dict]:
    docs = {}
    names = {r["name"] for r in runs if r["event"] == "schedule"} | set(crons)
    for name in sorted(names):
        fired = [r for r in runs if r["name"] == name and r["event"] == "schedule"]
        recs = [r for r in fired if r["status"] == "completed"]
        exprs = crons.get(name, [])
        nexts = [n for n in (cron_next(e, now) for e in exprs) if n]
        words = cron_words(exprs[0], tz, now) if len(exprs) == 1 else None
        gaps = [(b["at"] - a["at"]).total_seconds() / 60 for a, b in zip(recs, recs[1:])]
        every = round(statistics.median(gaps)) if gaps else None
        late = schedule_delay(exprs, recs)
        planned = [p for p in (cron_prev(e, now) for e in exprs) if p]
        estimate = False
        if nexts and late and planned:
            # GitHub starts this one hours late: its cron hour would announce a run at an hour it never happens.
            # The run of the last planned hour is still to come unless GitHub has created it since.
            waiting = not any(r.get("created") and r["created"] >= max(planned) for r in fired)
            next_at, estimate = (max(planned) if waiting else min(nexts)) + timedelta(minutes=late), True
        elif nexts:
            next_at = min(nexts)
        elif recs and every:
            next_at, estimate = recs[-1]["at"] + timedelta(minutes=every), True
        else:
            next_at = None
        if not words and every:
            words = f"toutes les {round(every / 60)} h environ" if every >= 90 else f"toutes les {every} min environ"
        if not recs and not exprs:
            continue
        doc = {
            "project": project["id"],
            "source": "github",
            "name": name,
            "where": "GitHub",
            "schedule": words or "planifiée",
            "cron": exprs or None,
            "nextAt": iso(next_at),
            "nextIsEstimate": estimate,
            "lateMin": late or None,
            "state": "on",
            "history": [{"at": iso(r["at"]), "ok": r["result"] == "success", "min": r["min"], "url": r["url"]} for r in recs[-10:]],
            "runs30": len(recs),
            "fail30": sum(1 for r in recs if r["result"] != "success"),
            "refreshedAt": iso(now),
        }
        doc["last"] = doc["history"][-1] if doc["history"] else None
        docs[f"jobs/gh-{project['id']}-{slug(name)}"] = doc
    return docs


# ------------------------------------------------------------ runners / Macs


def fetch_jobs(repo: str, run_id: int) -> list[dict]:
    data = gh(f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100") or {}
    return data.get("jobs", [])


def failed_steps(repo: str, run_id: int) -> list[str]:
    """Where a run broke: "job › step" for each failed job."""
    out = []
    for job in fetch_jobs(repo, run_id):
        if job.get("conclusion") not in ("failure", "timed_out"):
            continue
        steps = [s.get("name") for s in job.get("steps") or [] if s.get("conclusion") in ("failure", "timed_out")]
        out.append(f"{job.get('name')} › {steps[0]}" if steps else str(job.get("name")))
    return out[:4]


def mac_of(runner: str, hints: list[dict]) -> str:
    m = POOL_NAME.match(runner or "")
    if m and m.group(5):
        return "retro" if m.group(5) == "old" else m.group(5)
    for hint in hints:
        if re.search(hint["match"], runner or ""):
            return hint["mac"]
    return "inconnu"


def union_minutes(spans: list[tuple[datetime, datetime]]) -> tuple[float, int]:
    """Minutes with at least one job running, and the most jobs at once."""
    events = sorted([(s, 1) for s, _ in spans] + [(e, -1) for _, e in spans], key=lambda x: (x[0], x[1]))
    busy, depth, peak, opened = 0.0, 0, 0, None
    for t, delta in events:
        if depth == 0 and delta == 1:
            opened = t
        depth += delta
        peak = max(peak, depth)
        if depth == 0 and opened is not None:
            busy += (t - opened).total_seconds() / 60
            opened = None
    return busy, peak


def machines_doc(job_rows: list[dict], now: datetime, tz: ZoneInfo, days: int) -> dict:
    first_day = (now - timedelta(days=days - 1)).astimezone(tz).date()
    out_days = []
    hours = [0.0] * 24
    for i in range(days):
        day = first_day + timedelta(days=i)
        start = datetime(day.year, day.month, day.day, tzinfo=tz)
        end = min(start + timedelta(days=1), now)
        spans, by_mac, by_project, waits = [], {}, {}, []
        for j in job_rows:
            s, e = max(j["start"], start), min(j["end"], end)
            if e <= s:
                continue
            spans.append((s, e))
            by_mac.setdefault(j["mac"], []).append((s, e))
            by_project[j["project"]] = by_project.get(j["project"], 0) + (e - s).total_seconds() / 60
            if start <= j["start"] < end and j["wait"] is not None:
                waits.append(j["wait"])
            cursor = s
            while cursor < e:
                nxt = min(e, (cursor + timedelta(hours=1)).replace(minute=0, second=0, microsecond=0))
                hours[cursor.astimezone(tz).hour] += (nxt - cursor).total_seconds() / 60
                cursor = nxt
        union, peak = union_minutes(spans)
        macs = {}
        for mac, mac_spans in by_mac.items():
            u, p = union_minutes(mac_spans)
            macs[mac] = {"busyMin": round(sum((e - s).total_seconds() / 60 for s, e in mac_spans)), "unionMin": round(u), "maxPar": p}
        waits.sort()
        out_days.append({
            "d": day.isoformat(),
            "jobs": sum(1 for j in job_rows if start <= j["start"] < end),
            "busyMin": round(sum((e - s).total_seconds() / 60 for s, e in spans)),
            "unionMin": round(union),
            "maxPar": peak,
            "waitMedS": round(statistics.median(waits)) if waits else None,
            "waitP90S": round(waits[int(0.9 * (len(waits) - 1))]) if waits else None,
            "byMac": macs,
            "byProject": {k: round(v) for k, v in by_project.items()},
        })
    all_waits = sorted(j["wait"] for j in job_rows if j["wait"] is not None)
    by_project_total: dict[str, int] = {}
    for d in out_days:
        for k, v in d["byProject"].items():
            by_project_total[k] = by_project_total.get(k, 0) + v
    known = sorted({j["mac"] for j in job_rows})
    longest = sorted(job_rows, key=lambda j: j["end"] - j["start"], reverse=True)[:5]
    return {
        "refreshedAt": iso(now),
        "windowDays": days,
        "days": out_days,
        "hours": [round(h / days, 1) for h in hours],
        "jobs": len(job_rows),
        "busyMin": sum(d["busyMin"] for d in out_days),
        "unionMin": sum(d["unionMin"] for d in out_days),
        "maxPar": max((d["maxPar"] for d in out_days), default=0),
        "waitMedS": round(statistics.median(all_waits)) if all_waits else None,
        "waitP90S": round(all_waits[int(0.9 * (len(all_waits) - 1))]) if all_waits else None,
        "byProject": by_project_total,
        "macsSeen": known,
        "longest": [{"project": j["project"], "name": j["name"], "min": round((j["end"] - j["start"]).total_seconds() / 60), "at": iso(j["start"]), "mac": j["mac"]} for j in longest],
    }


# ---------------------------------------------------------- this repo's facts


def posts() -> dict[str, str]:
    out = {}
    path = REPO / "posts.txt"
    if path.exists():
        for line in path.read_text().splitlines():
            parts = line.split("#")[0].split()
            if len(parts) >= 2:
                out[parts[0]] = "retro" if parts[1] == "old" else parts[1]
    return out


def plist_schedule(path: Path) -> tuple[str, int | None]:
    """French words for a LaunchAgent's schedule, and its period in minutes."""
    try:
        data = plistlib.loads(path.read_bytes())
    except Exception:
        return "?", None
    cal = data.get("StartCalendarInterval")
    if isinstance(cal, list) and cal:
        cal = cal[0] if len(cal) == 1 else None
    if isinstance(cal, dict):
        clock = f"{cal.get('Hour', 0)} h {cal.get('Minute', 0):02d}"
        if "Weekday" in cal:
            return f"chaque {DAYS[(int(cal['Weekday']) - 1) % 7]} à {clock}", 7 * 24 * 60
        if "Hour" in cal:
            return f"tous les jours à {clock}", 24 * 60
        return f"toutes les heures à la minute {cal.get('Minute', 0)}", 60
    if data.get("StartInterval"):
        sec = int(data["StartInterval"])
        if sec % 3600 == 0:
            n = sec // 3600
            return ("toutes les heures" if n == 1 else f"toutes les {n} h"), sec // 60
        return f"toutes les {sec // 60} min", sec // 60
    if data.get("KeepAlive"):
        return "en permanence", None
    if data.get("RunAtLoad"):
        return "à l'ouverture de session", None
    return "à la demande", None


def mac_job_docs(now: datetime) -> dict[str, dict]:
    """The background jobs this repo installs on the Macs (pulse/mac-jobs.json
    gives each one a plain name and says which Mac runs it)."""
    spec_path = HERE / "mac-jobs.json"
    if not spec_path.exists():
        return {}
    holders = posts()
    docs = {}
    for spec in json.loads(spec_path.read_text()):
        label = spec["label"]
        schedule, every = spec.get("schedule"), None
        plist = REPO / "launchd" / f"{label}.plist"
        if not schedule and plist.exists():
            schedule, every = plist_schedule(plist)
        where = spec.get("where", "chaque Mac")
        if spec.get("post"):
            where = holders.get(spec["post"], "?").capitalize()
        doc = {
            "project": spec.get("project", "mac-setup"),
            "source": "mac",
            "label": label,
            "name": spec["name"],
            "where": where,
            "schedule": schedule or "défini dans le projet",
            "everyMin": every,
            "state": "on",
            "refreshedAt": iso(now),
        }
        if spec.get("what"):  # left out, the sentence already in the database stays
            doc["what"] = spec["what"]
        docs[f"jobs/mac-{slug(label)}"] = doc
    return docs


def macs_doc(now: datetime) -> dict:
    holders = posts()
    spec_path = HERE / "macs.json"
    macs = json.loads(spec_path.read_text()) if spec_path.exists() else []
    for mac in macs:
        mac["posts"] = sorted(post for post, holder in holders.items() if holder == mac["id"])
    return {"refreshedAt": iso(now), "macs": macs}


# --------------------------------------------------------------------- main


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", required=True, help="folder to write the documents to")
    ap.add_argument("--config", default=str(HERE / "projects.json"))
    ap.add_argument("--days", type=int, default=30, help="days of runs to read")
    ap.add_argument("--jobs-days", type=int, default=7, help="days of jobs to read (one request per run)")
    ap.add_argument("--commits-days", type=int, default=3, help="days of commits kept for the news")
    ap.add_argument("--only", help="one project id")
    args = ap.parse_args()

    config = json.loads(Path(args.config).read_text())
    tz = ZoneInfo(config.get("timezone", "Europe/Paris"))
    hints = config.get("runner_hints", [])
    now = datetime.now(timezone.utc)
    out = Path(args.out)
    (out / "_raw").mkdir(parents=True, exist_ok=True)
    docs: dict[str, tuple[str, dict]] = {}  # path -> (write mode, data)
    job_rows: list[dict] = []
    summary = []

    for project in config["projects"]:
        if args.only and project["id"] != args.only:
            continue
        repo = project.get("repo")
        if not repo:
            continue
        log(f"{project['id']}: runs of {repo}")
        raw = fetch_runs(repo, now - timedelta(days=args.days), now)
        runs = [run_record(r) for r in raw]
        health = health_doc(project, runs, now, tz, args.days)
        for entry in health["failing"]:
            entry["where"] = failed_steps(repo, entry.pop("run"))
        docs[f"health/{project['id']}"] = ("set", health)
        crons = workflow_crons(repo) if any(r["event"] == "schedule" for r in runs) else {}
        for path, doc in scheduled_docs(project, runs, crons, now, tz).items():
            docs[path] = ("merge", doc)

        since_jobs = now - timedelta(days=args.jobs_days)
        wanted = [r for r in runs if not is_noise(r) and r["at"] >= since_jobs and r["status"] == "completed"]
        log(f"{project['id']}: jobs of {len(wanted)} runs")
        with ThreadPoolExecutor(max_workers=8) as pool:
            for rec, jobs in zip(wanted, pool.map(lambda r: fetch_jobs(repo, r["id"]), wanted)):
                for job in jobs:
                    start, end = parse(job.get("started_at")), parse(job.get("completed_at"))
                    labels = job.get("labels") or []
                    runner = job.get("runner_name") or ""
                    if not start or not end or end <= start or not runner:
                        continue
                    if "self-hosted" not in labels and not POOL_NAME.match(runner):
                        continue
                    created = parse(job.get("created_at"))
                    job_rows.append({
                        "project": project["id"],
                        "name": f"{rec['name']} / {job.get('name')}",
                        "start": start,
                        "end": end,
                        "wait": max(0, (start - created).total_seconds()) if created else None,
                        "runner": runner,
                        "mac": mac_of(runner, hints),
                    })

        commits = gh(f"repos/{repo}/commits?per_page=100&sha={project.get('branch', 'main')}&since={iso(now - timedelta(days=args.commits_days))}") or []
        (out / "_raw" / f"commits-{project['id']}.json").write_text(json.dumps([
            {"sha": c["sha"][:7], "at": c["commit"]["committer"]["date"], "title": c["commit"]["message"].split("\n")[0]}
            for c in commits if isinstance(c, dict) and "commit" in c
        ], ensure_ascii=False, indent=1))
        summary.append(f"{project['id']}: {health['level']} · {health['headline']} · {len(commits)} commits récents")

    if not args.only:
        docs["machines/usage"] = ("set", machines_doc(job_rows, now, tz, args.jobs_days))
        docs["machines/macs"] = ("set", macs_doc(now))
        for path, doc in mac_job_docs(now).items():
            docs[path] = ("merge", doc)
    (out / "_raw" / "runners.json").write_text(json.dumps(sorted({j["runner"] for j in job_rows}), indent=1))

    manifest = []
    for path, (mode, data) in sorted(docs.items()):
        file = out / (path.replace("/", "__") + ".json")
        data = dict(data, id=path.split("/", 1)[1])  # the page reads the id from the document itself
        file.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
        manifest.append({"path": path, "op": mode, "file_path": str(file.resolve())})
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1))
    log(f"{len(manifest)} documents in {out}")
    print("\n".join(summary))
    return 0


if __name__ == "__main__":
    sys.exit(main())
