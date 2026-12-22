#!/usr/bin/env python3
"""Turn collected documents into the writes for the Pulse database.

  python3 pulse/plan.py --out DIR [--extra DIR] [--digest] [--news-done]
                         --listing jobs=FILE --listing health=FILE ...

DIR/manifest.json comes from collect.py. --extra is a folder of documents
written by hand or by an agent, one file per document, named
<collection>__<id>.json; they are merged into what the database holds.
A listing is what the database's list tool saves to a file: one JSON object
per line (id, data, version); write COLLECTION=none for a collection that is
still empty.

The database refuses a write to an existing document without its version, so
this script pairs every document with the version found in the listings and
writes DIR/plan-1.json, plan-2.json... Each file is the `files` argument of
one write call (50 documents at most). With --digest it also prints what the
database already says, so that nothing is written twice.

Two things are done here so that no agent has to: a scheduled task's new run
is added to its history (the ten latest are kept), and meta/refresh remembers,
per project, the newest commit already turned into release notes. That mark
moves only with --news-done.
"""
from __future__ import annotations

import argparse
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

BATCH = 50
HISTORY = 10


def read_listing(path: Path) -> dict[str, dict]:
    rows = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and "id" in row:
            rows[row["id"]] = row
    return rows


def read_commits(out: Path) -> dict[str, list[dict]]:
    """Recent commits per project, as collect.py left them (newest first)."""
    commits = {}
    for file in sorted((out / "_raw").glob("commits-*.json")):
        try:
            rows = json.loads(file.read_text())
        except ValueError:
            continue
        commits[file.stem[len("commits-"):]] = [r for r in rows if isinstance(r, dict) and r.get("at")]
    return commits


def news_marks(listings: dict[str, dict[str, dict]]) -> dict[str, str]:
    data = (listings.get("meta", {}).get("refresh") or {}).get("data") or {}
    marks = data.get("newsUntil")
    return dict(marks) if isinstance(marks, dict) else {}


def digest(listings: dict[str, dict[str, dict]], commits: dict[str, list[dict]]) -> str:
    """What is already written, in a few lines per project."""
    items = [row.get("data") or {} for row in listings.get("items", {}).values()]
    marks = news_marks(listings)
    projects = sorted({i.get("project", "?") for i in items} | set(commits))
    out = []
    for pid in projects:
        mine = [i for i in items if i.get("project") == pid]
        out.append(f"## {pid}")
        fresh = [c for c in commits.get(pid, []) if c["at"] > marks.get(pid, "")]
        out.append(f"commits not yet turned into release notes ({len(fresh)}):")
        out += [f"  - {c['at']} {c.get('title', '')}" for c in fresh] or ["  (none: write no release note for this project)"]
        news = sorted((i for i in mine if i.get("kind") in ("news", "deploy")), key=lambda i: i.get("at", ""), reverse=True)[:15]
        out.append("news already written:")
        out += [f"  - {i.get('at', '')[:10]} {i.get('title', '')}" for i in news] or ["  (none)"]
        for kind, label in (("incident", "open incidents"), ("todo", "cards waiting for an answer")):
            rows = [i for i in mine if i.get("kind") == kind and i.get("state") == "open"]
            if rows:
                out.append(f"{label}:")
                out += [f"  - [{i.get('id')}] {i.get('title', '')}" for i in rows]
        waiting = [i for i in mine if i.get("state") == "answered" and not i.get("ackAt")]
        if waiting:
            out.append("answers no agent has read yet:")
            out += [f"  - [{i.get('id')}] {i.get('title', '')} -> {i.get('answer', '')}" for i in waiting]
        ideas = [i for i in mine if i.get("kind") == "idea" and i.get("state") == "open"]
        if ideas:
            out.append("ideas:")
            out += [f"  - [{i.get('id')}] {i.get('title', '')}" for i in ideas]
    docs = [i for i in items if i.get("kind") == "doc"]
    out.append(f"## documents listed: {len(docs)}")
    out.append("  " + " ".join(sorted(i.get("id", "")[4:] for i in docs)))
    jobs = [row.get("data") or {} for row in listings.get("jobs", {}).values()]
    cloud = [j for j in jobs if j.get("source") == "cloud"]
    out.append("## scheduled tasks already known:")
    out += [f"  - [{j.get('id')}] {j.get('name')} (task {j.get('triggerId', '?')}, last {((j.get('last') or {}).get('at') or 'never')})" for j in cloud] or ["  (none)"]
    return "\n".join(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", required=True, help="folder collect.py wrote to; the plans go there too")
    ap.add_argument("--extra", action="append", default=[], help="folder of <collection>__<id>.json documents to merge")
    ap.add_argument("--listing", action="append", default=[], metavar="COLLECTION=FILE")
    ap.add_argument("--digest", action="store_true", help="print what the database already says")
    ap.add_argument("--news-done", action="store_true", help="the release notes were written: move each project's mark to its newest commit")
    args = ap.parse_args()

    listings: dict[str, dict[str, dict]] = {}
    for spec in args.listing:
        name, _, file = spec.partition("=")
        if not file:
            ap.error(f"--listing wants COLLECTION=FILE, got {spec!r}")
        # "none" stands for a collection the database does not hold yet.
        listings.setdefault(name, {}).update({} if file == "none" else read_listing(Path(file)))

    out = Path(args.out)
    commits = read_commits(out)
    if args.digest:
        print(digest(listings, commits))

    writes = []
    manifest = out / "manifest.json"
    if manifest.exists():
        writes += json.loads(manifest.read_text())
    for folder in args.extra:
        for file in sorted(Path(folder).glob("*__*.json")):
            collection, _, doc_id = file.stem.partition("__")
            data = json.loads(file.read_text())
            if not isinstance(data, dict):
                print(f"skipped {file.name}: not a JSON object", file=sys.stderr)
                continue
            before = json.dumps(data, sort_keys=True)
            data["id"] = doc_id
            if collection == "jobs" and isinstance(data.get("last"), dict) and data["last"].get("at"):
                # A new run joins the history; the same run seen again replaces its entry.
                known = (listings.get("jobs", {}).get(doc_id) or {}).get("data") or {}
                history = [h for h in known.get("history") or [] if isinstance(h, dict) and h.get("at") != data["last"]["at"]]
                data["history"] = sorted(history + [data["last"]], key=lambda h: h.get("at", ""))[-HISTORY:]
            if json.dumps(data, sort_keys=True) != before:
                file.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")))
            writes.append({"path": f"{collection}/{doc_id}", "op": "merge", "file_path": str(file.resolve())})

    if args.news_done and commits:
        marks = news_marks(listings)
        for pid, rows in commits.items():
            marks[pid] = max([marks.get(pid, "")] + [r["at"] for r in rows])
        meta = out / "meta__refresh.json"
        meta.write_text(json.dumps({"id": "refresh", "newsUntil": marks,
                                    "at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")}, ensure_ascii=False))
        writes.append({"path": "meta/refresh", "op": "set", "file_path": str(meta.resolve())})

    missing = sorted({w["path"].split("/")[0] for w in writes} - set(listings))
    if missing:
        print(f"no listing for {', '.join(missing)}: list these collections first, or their writes will be refused", file=sys.stderr)
        return 2

    files, new, changed = [], 0, 0
    for w in writes:
        collection, doc_id = w["path"].split("/", 1)
        entry = {"op": w["op"], "path": w["path"], "file_path": w["file_path"]}
        known = listings[collection].get(doc_id)
        if known:
            entry["ifVersion"] = known["version"]
            changed += 1
        else:
            new += 1
        files.append(entry)

    for old in out.glob("plan-*.json"):
        old.unlink()
    names = []
    for n in range(0, len(files), BATCH):
        name = out / f"plan-{n // BATCH + 1}.json"
        name.write_text(json.dumps(files[n:n + BATCH], ensure_ascii=False))
        names.append(str(name))
    print(f"{len(files)} writes ({new} new, {changed} updates) in {len(names)} call(s):")
    print("\n".join(names))
    return 0


if __name__ == "__main__":
    sys.exit(main())
