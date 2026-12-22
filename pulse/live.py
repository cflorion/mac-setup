#!/usr/bin/python3
"""What runs on this Mac right now, as one line of JSON on standard output.

Pulse installed as an app on a Mac (pulse/README.md, "Pulse on a Mac") runs this
every 30 seconds and writes the answer to its database as `live/<mac>`, so the
phone shows it within the minute. No AI, standard library only, system python
(3.9), nothing installed. It reads, and changes nothing:

  - runner-pool's own state files: the job each busy slot runs, the capacity;
  - the last snapshot of the automations page: the state of the background jobs;
  - GitHub through `gh api`, once a minute at most: the builds running or
    waiting in the projects of pulse/projects.json, and the Mac each runs on.
    Each page is asked for with the mark GitHub gave it last time (ETag): while
    nothing moved, GitHub answers "not modified", sends nothing and counts
    nothing against the hourly limit.

It never lists processes (a runner's registration key sits in its arguments) and
never prints a path, a token, a log or an error text: only the fields of
`collect()`. A build of a repository outside projects.json is counted, not named.

    /usr/bin/python3 pulse/live.py            one line, for the page
    /usr/bin/python3 pulse/live.py --pretty   the same, readable
    /usr/bin/python3 pulse/live.py --no-github
"""

import hashlib
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
HOME = Path.home()
POOL = HOME / ".local/state/runner-pool"
CACHE = HOME / ".local/state/pulse-live/github.json"

MACS = ("old", "retro", "gloss", "mat")
# runner-pool names: <role>-<group>-<slot>-<epoch>[-<mac>] (runners/runner-pool.sh)
POOL_NAME = re.compile(r"^(?:desktop|laptop)-.+-\d+-\d{9,}-(%s)$" % "|".join(MACS))
RUN_URL = re.compile(r"^https://github\.com/([\w.-]+/[\w.-]+)/actions/runs/(\d+)")

GITHUB_EVERY = 55        # seconds between two readings of GitHub
GITHUB_RETRY = 300       # after a failed one
GITHUB_BUDGET = 14       # seconds one reading may take in all
GITHUB_KEEP = 300        # a failed reading keeps the last good one this long
POOL_ALIVE = 120         # runner-pool rewrites its state every few seconds
LOCAL_GRACE = 90         # a job this young may not be in the last GitHub reading yet
WAITING = ("queued", "waiting", "pending", "requested")


def now_utc():
    return datetime.now(timezone.utc)


def iso(dt):
    return dt.strftime("%Y-%m-%dT%H:%M:%SZ") if dt else None


def parse(ts):
    try:
        return datetime.fromisoformat(str(ts).replace("Z", "+00:00"))
    except (TypeError, ValueError):
        return None


def read_json(path):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError):
        return None


def mac_id(name):
    name = (name or "").strip().lower()
    name = {"old": "retro", "glossy": "gloss"}.get(name, name)
    return name if name in MACS else ""


def this_mac():
    """The name `make name` saved, else the one in the host name (mac-gloss)."""
    try:
        saved = mac_id((HOME / ".config/mac-setup/name").read_text())
    except OSError:
        saved = ""
    if saved:
        return saved
    m = re.match(r"^mac-([a-z]+)", socket.gethostname().lower())
    return mac_id(m.group(1)) if m else ""


def projects():
    """repo (lower case) -> project id."""
    config = read_json(HERE / "projects.json") or {}
    return {p["repo"].lower(): p["id"] for p in config.get("projects", []) if p.get("repo")}


# ---------------------------------------------------------------- this Mac


def runners(now):
    """Capacity of runner-pool on this Mac, and the job of each busy slot."""
    groups = [g for g in (read_json(f) for f in sorted((POOL / "runnerbar").glob("*.json"))) if isinstance(g, dict)]
    if not groups:
        return None, []
    stamps = [t for t in (parse((g.get("updated_at"))) for g in groups) if t]
    alive = bool(stamps) and (now - max(stamps)).total_seconds() < POOL_ALIVE
    states = {(g.get("service") or {}).get("status") for g in groups}
    try:
        mode = (POOL / "mode").read_text().strip()
    except OSError:
        mode = ""
    doc = {
        "total": sum(int((g.get("capacity") or {}).get("total") or 0) for g in groups),
        "busy": sum(int((g.get("capacity") or {}).get("busy") or 0) for g in groups),
        "state": "stopped" if not alive else "paused" if states == {"paused"} else "degraded" if "degraded" in states else "running",
    }
    if mode in ("on", "off"):
        doc["mode"] = mode
    jobs = [j for j in (read_json(f) for f in sorted((POOL / "jobs").glob("*.json"))) if isinstance(j, dict)]
    return doc, jobs


def background_jobs():
    """The user's LaunchAgents as the automations page last saw them (it is
    rewritten every ten minutes by its own LaunchAgent): how many, which fail."""
    sys.path.insert(0, str(REPO / "automations"))
    try:
        import automations as auto

        state = json.loads(auto.STATE_FILE.read_text())
        at = datetime.fromtimestamp(auto.STATE_FILE.stat().st_mtime, timezone.utc)
        specs = read_json(HERE / "mac-jobs.json") or []
        names = {s["label"]: s["name"] for s in specs if s.get("label") and s.get("name")}
        count, bad = 0, []
        for job in auto.collect_jobs():
            if job["vendor"]:
                continue
            count += 1
            css, text = auto.status(job, state.get(job["label"]) or {"loaded": False})
            if css == "bad":
                bad.append({"name": names.get(job["label"], job["label"])[:80], "text": re.sub(r" \(pid \d+\)", "", text)[:60]})
        return {"at": iso(at), "count": count, "bad": bad[:8]}
    except Exception:
        return None


# ------------------------------------------------------------------ GitHub


def gh_bin():
    found = shutil.which("gh")
    if found:
        return found
    for path in ("/opt/homebrew/bin/gh", "/usr/local/bin/gh"):
        if os.access(path, os.X_OK):
            return path
    return None


def gh_get(binary, path, timeout, pages, used, slim):
    """One REST page, slimmed to what this script reads. Unchanged since the
    last reading (HTTP 304), it comes from `pages`; None when GitHub refuses."""
    known = pages.get(path) or {}
    args = [binary, "api", "-i", path]
    if known.get("etag"):
        args += ["-H", "If-None-Match: " + known["etag"]]
    env = dict(os.environ, GH_PROMPT_DISABLED="1", GH_NO_UPDATE_NOTIFIER="1", NO_COLOR="1")
    try:
        proc = subprocess.run(args, capture_output=True, text=True, timeout=max(1, timeout), env=env)
        head, _, body = proc.stdout.replace("\r\n", "\n").partition("\n\n")
        status = (head.split("\n", 1)[0].split(" ") + ["", ""])[1]
        if status == "304" and "data" in known:
            used[path] = known
            return known["data"]
        if status != "200":
            return None
        data = slim(json.loads(body))
        etag = re.search(r"(?im)^etag:[ \t]*(.+)$", head)
        used[path] = {"etag": etag.group(1).strip() if etag else "", "data": data}
        return data
    except (OSError, ValueError, AttributeError, subprocess.TimeoutExpired):
        return None


def slim_runs(data):
    return [{"id": r.get("id"), "name": r.get("name"), "status": r.get("status"),
             "run_started_at": r.get("run_started_at"), "created_at": r.get("created_at")}
            for r in data.get("workflow_runs") or [] if r.get("status") != "completed"]


def slim_jobs(data):
    return [{"status": j.get("status"), "runner_name": j.get("runner_name"), "runner_group_name": j.get("runner_group_name"),
             "self_hosted": "self-hosted" in (j.get("labels") or [])}
            for j in data.get("jobs") or []]


def mac_of(job):
    name = job.get("runner_name") or ""
    m = POOL_NAME.match(name)
    if m:
        return mac_id(m.group(1))
    if (job.get("runner_group_name") or "") == "GitHub Actions" or name.startswith("GitHub Actions"):
        return "github"
    return "inconnu"


def read_github(binary, repos, pages):
    """The runs GitHub has not finished, in each project's repository, and the
    pages they were read from. None when one answer is missing: half a list
    would hide a build."""
    deadline = time.monotonic() + GITHUB_BUDGET
    left = lambda: deadline - time.monotonic()
    builds, used = [], {}
    for repo, pid in repos.items():
        runs = gh_get(binary, "repos/%s/actions/runs?per_page=50" % repo, min(6, left()), pages, used, slim_runs) if left() > 0 else None
        if runs is None:
            return None
        for run in runs:
            jobs = gh_get(binary, "repos/%s/actions/runs/%s/jobs?per_page=100" % (repo, run["id"]), min(6, left()), pages, used, slim_jobs) if left() > 0 else None
            if jobs is None:
                return None
            running = [j for j in jobs if j.get("status") == "in_progress"]
            waiting = [j for j in jobs if j.get("status") in WAITING]
            state = "running" if running or run.get("status") == "in_progress" else "waiting"
            build = {
                "id": "%s-%s" % (pid, run["id"]),
                "project": pid,
                "workflow": str(run.get("name") or "?")[:80],
                "state": state,
                "since": run.get("run_started_at") if state == "running" else run.get("created_at"),
                "macs": sorted({mac_of(j) for j in running}),
                "running": len(running),
                "waiting": len(waiting),
            }
            if any(j.get("self_hosted") for j in waiting):
                build["waitsFor"] = "mac"
            builds.append(build)
    return builds, used


def github(now, repos, allowed):
    """The last reading of GitHub, renewed when it is a minute old."""
    cache = read_json(CACHE) or {}
    at, tried = parse(cache.get("at")), parse(cache.get("tried"))
    builds = cache.get("builds") if isinstance(cache.get("builds"), list) else []
    age = (now - at).total_seconds() if at else None
    wait = GITHUB_EVERY if cache.get("ok") else GITHUB_RETRY
    if allowed and (not tried or (now - tried).total_seconds() >= wait or (now - tried).total_seconds() < 0):
        binary = gh_bin()
        pages = cache.get("pages") if isinstance(cache.get("pages"), dict) else {}
        fresh = read_github(binary, repos, pages) if binary else None
        if fresh is not None:
            cache = {"at": iso(now), "tried": iso(now), "ok": True, "builds": fresh[0], "pages": fresh[1]}
        else:
            keep = builds if age is not None and age < GITHUB_KEEP else []
            cache = {"at": cache.get("at"), "tried": iso(now), "ok": False, "builds": keep, "pages": pages}
        try:
            CACHE.parent.mkdir(parents=True, exist_ok=True)
            tmp = CACHE.with_suffix(".new")
            tmp.write_text(json.dumps(cache))
            tmp.replace(CACHE)
        except OSError:
            pass
    elif not cache.get("ok") and age is not None and age >= GITHUB_KEEP:
        cache["builds"] = []
    return {"at": cache.get("at"), "ok": bool(cache.get("ok"))}, list(cache.get("builds") or [])


# ---------------------------------------------------------------- together


def merge(mac, local_jobs, gh_state, builds, repos, now):
    """GitHub knows every Mac but is a minute late; this Mac's own files are
    exact. A job running here that GitHub has not shown yet becomes a build."""
    by_id = {b["id"]: b for b in builds}
    read_at = parse(gh_state["at"])
    fresh = gh_state["ok"] and read_at is not None and (now - read_at).total_seconds() < 2 * GITHUB_EVERY
    others = 0
    for job in local_jobs:
        m = RUN_URL.match(str(job.get("url") or ""))
        started = parse(job.get("started_at"))
        if not m or not started:
            continue
        pid = repos.get(m.group(1).lower())
        if not pid:
            others += 1
            continue
        key = "%s-%s" % (pid, m.group(2))
        build = by_id.get(key)
        if build:
            if mac not in build["macs"]:
                build["macs"] = sorted(build["macs"] + [mac])
            build["state"] = "running"
            build["running"] = max(build["running"], 1)
            continue
        if fresh and (now - started).total_seconds() > LOCAL_GRACE:
            continue  # GitHub says this run is over: the slot's file was left behind
        workflow = str(job.get("workflow") or "").split(" · ", 1)[-1] or "?"
        by_id[key] = {"id": key, "project": pid, "workflow": workflow[:80], "state": "running",
                      "since": iso(started), "macs": [mac], "running": 1, "waiting": 0}
    ordered = sorted(by_id.values(), key=lambda b: (b["state"] != "running", str(b.get("since") or "")))
    return ordered[:12], others


def collect(allow_github=True):
    now = now_utc()
    repos = projects()
    mac = this_mac()
    errors = []
    if not mac:
        errors.append("name")
    pool, local_jobs = runners(now)
    if pool is None:
        errors.append("runners")
    jobs = background_jobs()
    if jobs is None:
        errors.append("jobs")
    gh_state, builds = github(now, repos, allow_github)
    if not gh_state["ok"]:
        errors.append("github")
    builds, others = merge(mac, local_jobs, gh_state, builds, repos, now)
    doc = {"v": 1, "mac": mac, "runners": pool, "builds": builds, "others": others,
           "jobs": jobs, "github": gh_state, "errors": errors}
    # What the page compares to know whether anything changed: no clock in it.
    steady = dict(doc, jobs=dict(jobs, at=None) if jobs else None, github={"ok": gh_state["ok"]})
    doc["sig"] = hashlib.sha1(json.dumps(steady, sort_keys=True).encode()).hexdigest()[:16]
    doc["at"] = iso(now)
    return doc


def main():
    doc = collect(allow_github="--no-github" not in sys.argv)
    if "--pretty" in sys.argv:
        print(json.dumps(doc, ensure_ascii=False, indent=2))
    else:
        print(json.dumps(doc, ensure_ascii=False, separators=(",", ":")))
    return 0 if doc["mac"] else 2


if __name__ == "__main__":
    sys.exit(main())
