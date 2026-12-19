#!/usr/bin/env bash
#
# agent-memory-sync.sh - Commit and push what agents wrote in ~/code/agent-memory,
# and bring in what the other Macs wrote. Run every 15 minutes by the
# LaunchAgent io.github.cflorion.agent-memory-sync, and by make leave.
# Notes are separate files, so two Macs rarely touch the same line; when they
# do (a MEMORY.md index), the rebase stops, the script aborts it, keeps the
# local commit and logs it, and the next run tries again after a pull.
#
set -euo pipefail

memory="$HOME/code/agent-memory"
[[ -d "$memory/.git" ]] || exit 0
cd "$memory"

host="$(scutil --get LocalHostName 2>/dev/null || hostname -s)"
if [[ -n "$(git status --porcelain)" ]]; then
  git add -A
  git commit -q -m "memory: $host, $(date '+%Y-%m-%d %H:%M')"
fi

git fetch -q origin main 2>/dev/null || exit 0   # offline: try next time
if ! git rebase -q origin/main 2>/dev/null; then
  git rebase --abort 2>/dev/null || true
  echo "$(date '+%F %T') rebase conflict with origin/main: left for a person (git -C ~/code/agent-memory status)" >&2
  exit 1
fi
if [[ -n "$(git rev-list origin/main..HEAD)" ]]; then
  git push -q origin HEAD:main
fi
