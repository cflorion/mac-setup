#!/usr/bin/env bash
#
# posts.sh - Which Mac holds the jobs that only one Mac may run (posts.txt).
#
#   posts.sh list           print every job and its Mac
#   posts.sh holder JOB     print the Mac that holds JOB
#   posts.sh holds JOB      succeed when this Mac holds JOB
#   posts.sh move JOB MAC   stop JOB here, then hand it to MAC (commit, push);
#                           make sync on that Mac installs it
#
# A job is stopped before the other Mac may start it, so a move runs on the Mac
# that holds it. FORCE=1 takes it from a Mac that is dead or erased.
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
file="${POSTS_FILE:-$here/posts.txt}"
me="$(cat "${MAC_NAME_FILE:-$HOME/.config/mac-setup/name}" 2>/dev/null || true)"

list() { awk '!/^[[:space:]]*(#|$)/ { print $1, $2 }' "$file"; }
holder() { list | awk -v job="$1" '$1 == job { print $2 }'; }

move() {
  local job=$1 to=$2 from tmp
  from="$(holder "$job")"
  [[ -n "$from" ]] || { echo "Unknown job: $job (see: make posts)" >&2; exit 1; }
  case "$to" in old | retro | gloss | mat) ;; *) echo "TO must be old, retro, gloss or mat" >&2; exit 1 ;; esac
  [[ "$from" != "$to" ]] || { echo "mac-$to already holds $job"; return 0; }
  if [[ "$from" != "$me" && "${FORCE:-0}" != 1 ]]; then
    echo "mac-$from holds $job: run this there, or FORCE=1 if that Mac is gone" >&2
    exit 1
  fi
  git -C "$here" pull -q --ff-only
  tmp="$(mktemp)"
  awk -v job="$job" -v to="$to" '$1 == job { sub(/[^[:space:]]+[[:space:]]*$/, to) } { print }' "$file" >"$tmp"
  cat "$tmp" >"$file"
  /bin/rm -f "$tmp"
  # Stops the job here, now that this Mac no longer holds it.
  make -C "$here" --no-print-directory projects somneo-sleep-sync
  git -C "$here" commit -q -m "chore(posts): $job moves from mac-$from to mac-$to" -- posts.txt
  git -C "$here" push -q origin HEAD:main
  echo "==> mac-$to now holds $job. On mac-$to: make sync"
}

case "${1:-}" in
  list) list | while read -r job mac; do printf '  %-18s mac-%s\n' "$job" "$mac"; done ;;
  holder) holder "${2:?job}" ;;
  holds) [[ -n "$me" && "$(holder "${2:?job}")" == "$me" ]] ;;
  move) move "${2:?job}" "${3:?mac}" ;;
  *) echo "usage: $0 list | holder JOB | holds JOB | move JOB MAC" >&2; exit 2 ;;
esac
