#!/usr/bin/env python3
"""Tells Florion when GitHub builds stop running on the Macs (2026-12-26).

The ioniontv runners were down for two weeks: every job went to GitHub's own
machines in silence, until GitHub warned that the included minutes were used up.

Every 10 minutes (LaunchAgent io.github.cflorion.runners-watch) this looks at
the runner services of this Mac, and once an hour at how many minutes GitHub's
own machines spent on the account's private repositories, whatever the reason.
The same hourly look finds jobs that have waited for a Mac for over two hours.
A problem seen twice in a row is sent to the workflow runners-alert.yml of the
private repository cflorion/runnerbar (mac-setup is public): it opens an issue
that mentions Florion, so GitHub notifies by email and in its phone app, and
closes it when all is well again. The next look checks that the issue exists;
if not, it sends again and shows a notification on this Mac. The Mac that holds the "builds" post also
writes the time in that repository's variable RUNNERS_BEAT: the same workflow
warns when that Mac goes silent. `watch.py --show` prints the details.
System Python, no package. No AI.
"""
import datetime as dt
import json
import math
import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOME = Path.home()
REPO = "cflorion/runnerbar"
STATE = Path(os.environ.get("RUNNERS_WATCH_STATE",
                            HOME / ".local/state/runners-watch/state.json"))
IONIONTV_VIEW = Path(os.environ.get("IONIONTV_VIEW", HOME / ".chezion/vue-runners.json"))
IONIONTV_LABEL = "com.chezion.mac-runners"
SEEN_BEFORE_ALERT = 2          # two looks, 10 minutes apart
PAUSE_LIMIT = 24 * 3600        # a pause forgotten for a day is a problem
DAY_LIMIT = int(os.environ.get("RUNNERS_DAY_LIMIT", "100"))
MONTH_LIMIT = int(os.environ.get("RUNNERS_MONTH_LIMIT", "1000"))
CREDIT_EVERY = 55 * 60
CONFIRM_AFTER = 5 * 60       # GitHub had time to open the issue
RESEND_EVERY = 6 * 3600      # an alert that got lost once is not sent every 10 minutes
WAIT_LIMIT = 2 * 3600        # a job waiting for a Mac longer than that is stuck


def run(*args, timeout=60):
    done = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if done.returncode:
        raise RuntimeError(f"{args[0]} {args[1] if len(args) > 1 else ''}: "
                           f"{(done.stderr or done.stdout).strip()[:200]}")
    return done.stdout


def api(path):
    return json.loads(run("gh", "api", path))


def stamp(text):
    return dt.datetime.fromisoformat(text.replace("Z", "+00:00")).timestamp()


def mac_name():
    path = HOME / ".config/mac-setup/name"
    return path.read_text().strip() if path.exists() else ""


def holds(post):
    return subprocess.run([str(HERE.parent / "posts.sh"), "holds", post],
                          capture_output=True).returncode == 0


def loaded(label):
    return subprocess.run(["launchctl", "print", f"gui/{os.getuid()}/{label}"],
                          capture_output=True).returncode == 0


# --- What can be wrong on this Mac: {key: (title, public text, private detail)}

def ioniontv_problem(now, view, is_loaded):
    """Why the ioniontv service takes no job, or None."""
    if view is None:
        return "le service n'a encore rien écrit" if is_loaded else "le service est arrêté"
    status = view.get("service", {}).get("status")
    age = now - stamp(view["updated_at"])
    if status == "paused":
        return "le service est en pause depuis plus d'un jour" if age > PAUSE_LIMIT else None
    if not is_loaded or status == "stopped":
        return "le service est arrêté"
    if age > 600:
        return "le service ne répond plus"
    if view.get("capacity", {}).get("total", 0) == 0:
        return "le service tourne mais n'arrive à ouvrir aucune place"
    return None


def pool_problem(now, lines):
    """Why runner-pool takes no job, or None. `lines`: runner-pool.sh health."""
    broken = []
    for line in lines:
        words = line.split()
        if words[:2] == ["service", "stopped"]:
            return "le service est arrêté"
        if words[:2] == ["service", "paused"]:
            return ("le service est en pause depuis plus d'un jour"
                    if now - float(words[2]) > PAUSE_LIMIT else None)
        broken.append(words[0])
    if broken:
        return f"{len(broken)} groupe(s) de projets ne prennent plus de tâches"
    return None


def service_problems(now, mac):
    found = {}
    where = mac.capitalize()
    if holds("ioniontv-runners"):
        try:
            view = json.loads(IONIONTV_VIEW.read_text())
        except (OSError, ValueError):
            view = None
        why = ioniontv_problem(now, view, loaded(IONIONTV_LABEL))
        if why:
            found["ioniontv"] = (
                f"Les runners d'ioniontv sont en panne sur {where}",
                f"Sur {where}, {why}. Les tâches d'ioniontv passent donc sur les "
                "machines de GitHub et consomment tes minutes.",
                "journaux : ~/Library/Logs/chezion-mac-runners/")
    lines = run(str(HERE / "runner-pool.sh"), "health").splitlines()
    why = pool_problem(now, [line for line in lines if line.strip()])
    if why:
        found["runner-pool"] = (
            f"Les runners des projets sont en panne sur {where}",
            f"Sur {where}, {why}. Leurs tâches attendent, ou passent sur l'autre Mac.",
            "; ".join(lines) + " ; journaux : ~/Library/Logs/runner-pool/")
    return found


# --- The minutes GitHub's own machines spent, as GitHub counts them

def job_minutes(job):
    """Linux-equivalent minutes of one job; 0 on our own Macs."""
    if job.get("runner_group_name") != "GitHub Actions" or job.get("conclusion") == "skipped":
        return 0
    if not job.get("started_at") or not job.get("completed_at"):
        return 0
    minutes = max(1, math.ceil((stamp(job["completed_at"]) - stamp(job["started_at"])) / 60))
    labels = " ".join(job.get("labels", []))
    return minutes * (10 if "macos" in labels else 2 if "windows" in labels else 1)


def refresh_minutes(now, runs):
    """Completed runs since the start of the month (and the last 24 h)."""
    today = dt.datetime.fromtimestamp(now, dt.timezone.utc)
    month = today.replace(day=1, hour=0, minute=0, second=0, microsecond=0).timestamp()
    since = min(month, now - 2 * 86400)
    since_text = dt.datetime.fromtimestamp(since, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    for key in [k for k, r in runs.items() if r["at"] < since]:
        del runs[key]
    for repo in api("user/repos?affiliation=owner&visibility=private&sort=pushed&per_page=100"):
        if now - stamp(repo["pushed_at"]) > 60 * 86400:
            break
        slug, page = repo["full_name"], 1
        while True:
            batch = api(f"repos/{slug}/actions/runs?created=%3E%3D{since_text}"
                        f"&status=completed&per_page=100&page={page}")["workflow_runs"]
            for one in batch:
                key = f"{one['id']}.{one['run_attempt']}"
                if key in runs:
                    continue
                jobs, jobs_page = [], 1
                while one["conclusion"] != "skipped":
                    more = api(f"repos/{slug}/actions/runs/{one['id']}/attempts/"
                               f"{one['run_attempt']}/jobs?per_page=100&page={jobs_page}")["jobs"]
                    jobs += more
                    if len(more) < 100:
                        break
                    jobs_page += 1
                runs[key] = {"repo": slug, "name": one["name"], "at": stamp(one["run_started_at"]),
                             "min": sum(map(job_minutes, jobs))}
            if len(batch) < 100:
                break
            page += 1
    return month


def credit_problems(now, month, runs):
    def total(start):
        by_task = {}
        for one in runs.values():
            if one["at"] >= start and one["min"]:
                task = one["repo"].split("/")[1] + (f", {one['name']}" if one.get("name") else "")
                by_task[task] = by_task.get(task, 0) + one["min"]
        return by_task

    def describe(by_task):
        tasks = sorted(by_task.items(), key=lambda item: -item[1])
        lines = [f"- {task} : {minutes} min" for task, minutes in tasks[:5]]
        if tasks[5:]:
            lines.append(f"- le reste : {sum(minutes for _, minutes in tasks[5:])} min")
        return "\n".join(lines)

    found = {}
    day, whole = total(now - 86400), total(month)
    if sum(day.values()) >= DAY_LIMIT:
        found["credit-day"] = (
            "GitHub fait beaucoup de travail à la place de tes Macs",
            f"{sum(day.values())} minutes en 24 heures sur les machines de GitHub. "
            "Soit une tâche y va toujours et a beaucoup tourné, soit un Mac n'a pas pris "
            f"les siennes :\n\n{describe(day)}",
            f"24 h : {day}")
    if sum(whole.values()) >= MONTH_LIMIT:
        found["credit-month"] = (
            "La moitié de tes minutes GitHub du mois est consommée",
            f"Environ {sum(whole.values())} minutes sur 2 000 depuis le 1er du mois :"
            f"\n\n{describe(whole)}",
            f"mois : {whole}")
    return found


# --- Jobs that wait for a Mac nobody turned on

def waiting_jobs(now, jobs):
    """Jobs asked of our own Macs and still waiting after WAIT_LIMIT."""
    return [job for job in jobs
            if job["status"] == "queued" and "self-hosted" in job.get("labels", [])
            and now - stamp(job["created_at"]) > WAIT_LIMIT]


def waiting_problems(now, conf_text):
    scopes = {line.split()[1] for line in conf_text.splitlines()
              if len(line.split()) > 1 and not line.lstrip().startswith("#")}
    repos = {scope[5:] for scope in scopes if scope.startswith("repo:")} | {"cflorion/ioniontv"}
    for org in (scope[4:] for scope in scopes if scope.startswith("org:")):
        repos |= {repo["full_name"] for repo in api(f"orgs/{org}/repos?sort=pushed&per_page=30")
                  if now - stamp(repo["pushed_at"]) < 60 * 86400}
    stuck = []
    for slug in sorted(repos):
        for status in ("queued", "in_progress"):
            for one in api(f"repos/{slug}/actions/runs?status={status}&per_page=50")["workflow_runs"]:
                jobs = api(f"repos/{slug}/actions/runs/{one['id']}/jobs?per_page=100")["jobs"]
                for job in waiting_jobs(now, jobs):
                    stuck.append(f"{slug.split('/')[1]}, {one['name']} : {job['name']}")
    if not stuck:
        return {}
    return {"waiting": (
        "Des tâches attendent un Mac depuis plus de 2 heures",
        "Aucun Mac allumé ne prend ces tâches :\n\n" + "\n".join(f"- {one}" for one in stuck[:10]),
        "; ".join(stuck))}


# --- Sending: once when a problem lasts, once when it is over

def send(action, key, mac, title="", body=""):
    payload = {"event_type": "runners-alert", "client_payload": {
        "action": action, "key": f"{key}-{mac}", "title": title, "body": body}}
    done = subprocess.run(["gh", "api", f"repos/{REPO}/dispatches", "--input", "-"],
                          input=json.dumps(payload), capture_output=True, text=True, timeout=60)
    if done.returncode:
        raise RuntimeError(f"alert not sent: {done.stderr.strip()[:200]}")


def bot_issues():
    return api(f"repos/{REPO}/issues?state=all&creator=github-actions%5Bbot%5D&per_page=100")


def notify_here(text):
    subprocess.run(["osascript", "-e", "on run argv", "-e",
                    'display notification (item 1 of argv) with title "Runners GitHub"',
                    "-e", "end run", text], capture_output=True, timeout=30)


def confirm(open_problems, now, mac, issues=bot_issues, notify=notify_here):
    """Checks that each alert sent did become an issue; if not, it goes again.

    GitHub accepts the request even when its machines then refuse to run the
    workflow, for example once the account's minutes are used up and blocked.
    """
    pending = {key: entry for key, entry in open_problems.items()
               if entry["sent"] and now - entry.get("sent_at", now) >=
               (RESEND_EVERY if entry.get("lost") else CONFIRM_AFTER)}
    if not pending:
        return
    known = issues()
    for key, entry in pending.items():
        marker = f"<!-- runners-alert:{key}-{mac} -->"
        if any(marker in (one.get("body") or "") and
               (one["state"] == "open" or stamp(one["created_at"]) >= entry["sent_at"] - 60)
               for one in known):
            del entry["sent_at"]  # arrived: nothing left to check
        else:
            entry.update(sent=False, lost=True)
            notify(entry["title"])


def settle(open_problems, found, mac, sender=send, scope=None):
    """Compares what is wrong now with what was; sends what changed."""
    for key, (title, body, detail) in found.items():
        entry = open_problems.setdefault(key, {"seen": 0, "sent": False})
        entry.update(seen=entry["seen"] + 1, title=title, body=body, detail=detail)
        if entry["seen"] >= SEEN_BEFORE_ALERT and not entry["sent"]:
            sender("open", key, mac, title, body)
            entry.update(sent=True, sent_at=time.time())
    for key in [k for k in open_problems if k not in found and (scope is None or k in scope)]:
        if open_problems[key]["sent"]:
            sender("close", key, mac)
        del open_problems[key]


def save(state):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    fresh = STATE.with_suffix(".new")
    fresh.write_text(json.dumps(state, indent=1))
    fresh.replace(STATE)


def main():
    try:
        state = json.loads(STATE.read_text())
    except (OSError, ValueError):
        state = {}
    problems = state.setdefault("problems", {})
    if "--show" in sys.argv:
        for one in problems.values():
            print(f"- {one['title']}\n  {one['body']}\n  {one['detail']}")
        if not problems:
            print("Rien à signaler.")
        print(f"Dernier passage : {time.ctime(state['at']) if 'at' in state else 'jamais'}")
        return 0

    now, mac = time.time(), mac_name()
    if "--test" in sys.argv:
        send("open", "test", mac, "Essai de l'alerte des runners",
             "Ceci est un essai : rien n'est en panne. Cette alerte se ferme toute seule.")
        return 0
    if "--test-end" in sys.argv:
        send("close", "test", mac)
        return 0

    failures = []

    def attempt(step):
        try:
            step()
        except Exception as error:  # one failing check never hides the others
            failures.append(str(error))

    attempt(lambda: confirm(problems, now, mac))
    attempt(lambda: settle(problems, service_problems(now, mac), mac,
                           scope=("ioniontv", "runner-pool")))
    if holds("builds"):
        if now - state.get("credit_at", 0) >= CREDIT_EVERY:
            def credit():
                first = "credit_at" not in state
                runs = state.setdefault("runs", {})
                month = refresh_minutes(now, runs)
                state["credit_at"] = now
                found = credit_problems(now, month, runs)
                for key in found:
                    # An hourly total needs no second look. On the very first
                    # count, what is already spent is history, not news.
                    problems.setdefault(key, {"seen": SEEN_BEFORE_ALERT - 1, "sent": first})
                settle(problems, found, mac, scope=("credit-day", "credit-month"))
            attempt(credit)

            def waiting():
                conf = HOME / ".config/mac-setup/runners.conf"
                found = waiting_problems(now, conf.read_text() if conf.exists() else "")
                for key in found:
                    problems.setdefault(key, {"seen": SEEN_BEFORE_ALERT - 1, "sent": False})
                settle(problems, found, mac, scope=("waiting",))
            attempt(waiting)
        # Last, and only when the checks could run: a watcher that cannot see
        # anything any more must look silent, not healthy.
        if not failures:
            attempt(lambda: run("gh", "variable", "set", "RUNNERS_BEAT", "--repo", REPO,
                                "--body", str(int(now))))
    state["at"] = now
    save(state)
    for failure in failures:
        print(f"{dt.datetime.now():%Y-%m-%d %H:%M} {failure}", file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
