#!/usr/bin/env bash
# mac-cleanup — weekly housekeeping so build leftovers never pile up.
#
# Everything it removes is regenerated on demand (build caches, simulators,
# Docker images, local build outputs): losing it only makes the next build
# slower. A build that matters lives on the delivery portal or TestFlight,
# never on the Mac. Rule: unused for DAYS days (default 30) → removed.
#
#   report   list what would go, with sizes (default; deletes nothing)
#   apply    remove it
#   run      what launchd runs weekly: apply if auto mode is on, else report
#   auto on|off   turn weekly removal on or off (off: weekly report only)
#
# What it looks at:
#   - git-ignored artifacts/ and build/ folders of the repos in ~/code
#     (each child folder judged on its own)
#   - ~/Library/Caches/KissMailCI, ~/.gradle caches and wrapper dists,
#     Xcode DerivedData and iOS DeviceSupport (child by child)
#   - simulator devices untouched for DAYS days, unusable simulators and
#     runtimes not used for DAYS days
#   - Docker (OrbStack): images, stopped containers and build cache older
#     than DAYS days
#   - Trash items moved there more than DAYS days ago
#   - AI agents (agents/agents-home.sh): ~/.agents/scratch items untouched for
#     SCRATCH_DAYS days (default 7), Codex worktrees untouched for DAYS days
#     (each a full checkout with its build outputs), Codex sessions, Claude Code debug logs and
#     MCP log caches older than DAYS days
#   - Named in the report, never removed: what appeared since the last weekly
#     run in ~, ~/code and ~/.agents, and what agents keep in ~/.agents outside
#     scratch when it is big (1 GB) or untouched for DAYS days
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

readonly days=${MAC_CLEANUP_DAYS:-30}
readonly scratch_days=${MAC_CLEANUP_SCRATCH_DAYS:-7}
readonly auto_file="$HOME/.config/mac-setup/cleanup-auto"
readonly log_dir="$HOME/Library/Logs/mac-cleanup"
readonly report_file="$log_dir/last-report.txt"
readonly code_dir="$HOME/code"
readonly seen_file="$HOME/.local/state/mac-setup/home-seen.txt"

mode=report
total_kb=0
lines=()
strays=()
new_count=0

kb_of() {
  du -sk "$1" 2>/dev/null | awk '{print $1}'
}

human() {
  awk -v k="$1" 'BEGIN {
    if (k >= 1048576) printf "%.1f Go", k / 1048576
    else if (k >= 1024) printf "%.0f Mo", k / 1024
    else printf "%d Ko", k }'
}

# True when nothing inside PATH was modified in the last DAYS (or $2) days.
stale() {
  [[ -z "$(find "$1" -mtime "-${2:-$days}" -print -quit 2>/dev/null)" ]]
}

note() {
  local kb=$1 label=$2
  total_kb=$((total_kb + kb))
  lines+=("$(printf '%10s  %s' "$(human "$kb")" "$label")")
}

remove_path() {
  local path=$1 kb
  kb=$(kb_of "$path")
  note "${kb:-0}" "${path/#$HOME/~}"
  [[ "$mode" == apply ]] && /bin/rm -rf -- "$path"
  return 0
}

# Children of DIR that are stale (unused for DAYS, or $2, days).
sweep_children() {
  local dir=$1 max_days=${2:-$days} child
  [[ -d "$dir" ]] || return 0
  for child in "$dir"/* "$dir"/.[!.]*; do
    [[ -e "$child" ]] || continue
    [[ "$(basename "$child")" == CACHEDIR.TAG ]] && continue
    # State that cannot be rebuilt, kept next to build outputs by some repos
    # (boox-linux's tablet SSH key and os-switch enrolment, lost once on
    # 2026-12): never swept. A repo can protect any other folder with a
    # .keep-from-cleanup file inside it.
    case "$(basename "$child")" in keys|persistent|os-switch) continue ;; esac
    [[ -e "$child/.keep-from-cleanup" ]] && continue
    stale "$child" "$max_days" && remove_path "$child"
  done
  return 0
}

# Files under DIR older than DAYS days, reported as one line (logs, sessions).
sweep_old_files() {
  local dir=$1 file kb=0 count=0
  [[ -d "$dir" ]] || return 0
  while IFS= read -r -d '' file; do
    kb=$((kb + $(kb_of "$file")))
    count=$((count + 1))
    [[ "$mode" == apply ]] && /bin/rm -f -- "$file"
  done < <(find "$dir" -type f -mtime "+$days" -print0 2>/dev/null)
  ((count)) || return 0
  note "$kb" "${dir/#$HOME/~} ($count old files)"
  [[ "$mode" == apply ]] && find "$dir" -mindepth 1 -type d -empty -delete 2>/dev/null
  return 0
}

# True when a checkout under PATH holds uncommitted changes or a HEAD commit
# that no remote has: that work exists nowhere else.
unsaved_work() {
  local git_path repo
  while IFS= read -r -d '' git_path; do
    repo=$(dirname "$git_path")
    [[ -n "$(git -C "$repo" status --porcelain 2>/dev/null | head -1)" ]] && return 0
    [[ -n "$(git -C "$repo" log -1 --format=%h HEAD --not --remotes 2>/dev/null)" ]] && return 0
  done < <(find "$1" -maxdepth 3 -name .git -print0 2>/dev/null)
  return 1
}

# Agent worktrees: one folder per task, each a checkout with its build outputs.
# Stale ones go unless they hold unsaved work; git prunes the repo's stale
# worktree entries by itself later.
sweep_worktrees() {
  local dir=$1 child
  [[ -d "$dir" ]] || return 0
  for child in "$dir"/*; do
    [[ -d "$child" ]] || continue
    stale "$child" || continue
    if unsaved_work "$child"; then
      lines+=("$(printf '%10s  %s' 'kept' "${child/#$HOME/~} (uncommitted or unpushed work)")")
    else
      remove_path "$child"
    fi
  done
  return 0
}

sweep_agents() {
  sweep_children "$HOME/.agents/scratch" "$scratch_days"
  sweep_worktrees "$HOME/.agents/codex/worktrees"
  sweep_old_files "$HOME/.agents/codex/sessions"
  sweep_old_files "$HOME/.agents/codex/archived_sessions"
  sweep_old_files "$HOME/.agents/claude/debug"
  sweep_old_files "$HOME/Library/Caches/claude-cli-nodejs"
}

sweep_repos() {
  local repo name
  for repo in "$code_dir"/*/; do
    [[ -d "$repo/.git" || -f "$repo/.git" ]] || continue
    for name in artifacts build; do
      [[ -d "$repo$name" ]] || continue
      # Only outputs git ignores: never a tracked folder.
      git -C "$repo" check-ignore -q "$name" 2>/dev/null || continue
      sweep_children "$repo$name"
    done
  done
}

# Xcode keeps one folder per device model and iOS version. Keep the newest
# version present (the one devices run now), drop stale older ones.
sweep_device_support() {
  local dir="$HOME/Library/Developer/Xcode/iOS DeviceSupport" child newest
  [[ -d "$dir" ]] || return 0
  newest=$(find "$dir" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; |
    sed -E 's/^.* ([0-9]+(\.[0-9]+)*) .*$/\1/' | sort -V | tail -1)
  for child in "$dir"/*; do
    [[ -d "$child" ]] || continue
    [[ "$(basename "$child")" == *" $newest "* ]] && continue
    stale "$child" && remove_path "$child"
  done
  return 0
}

sweep_simulators() {
  command -v xcrun >/dev/null || return 0
  local devices="$HOME/Library/Developer/CoreSimulator/Devices" udid state
  if [[ -d "$devices" ]]; then
    while read -r udid state; do
      [[ -d "$devices/$udid" && "$state" != Booted ]] || continue
      stale "$devices/$udid" || continue
      note "$(kb_of "$devices/$udid")" "simulator $udid"
      [[ "$mode" == apply ]] && xcrun simctl delete "$udid" 2>/dev/null
    done < <(xcrun simctl list devices -j 2>/dev/null |
      jq -r '.devices[][] | "\(.udid) \(.state)"')
  fi
  if [[ "$mode" == apply ]]; then
    xcrun simctl delete unavailable 2>/dev/null || true
    xcrun simctl runtime delete --notUsedSinceDays "$days" 2>/dev/null || true
  else
    local old
    old=$(xcrun simctl runtime delete --notUsedSinceDays "$days" --dry-run 2>/dev/null |
      grep -c -i 'would delete' || true)
    ((old > 0)) && lines+=("$(printf '%10s  %s' '?' "$old simulator runtime(s) unused for $days days")")
  fi
  return 0
}

sweep_docker() {
  command -v docker >/dev/null && docker info >/dev/null 2>&1 || return 0
  local until="$((days * 24))h" reclaim
  if [[ "$mode" == apply ]]; then
    docker container prune -f --filter "until=$until" >/dev/null 2>&1 || true
    docker image prune -af --filter "until=$until" >/dev/null 2>&1 || true
    docker builder prune -af --filter "until=$until" >/dev/null 2>&1 || true
  fi
  reclaim=$(docker system df --format '{{.Type}}: {{.Reclaimable}}' 2>/dev/null | paste -sd ',' - | sed 's/,/, /g')
  lines+=("$(printf '%10s  %s' 'Docker' "unused images/cache older than $days days (now reclaimable: $reclaim)")")
}

sweep_trash() {
  local item
  [[ -d "$HOME/.Trash" ]] || return 0
  # A move to the Trash updates ctime: ctime older than DAYS = trashed long ago.
  while IFS= read -r -d '' item; do
    remove_path "$item"
  done < <(find "$HOME/.Trash" -mindepth 1 -maxdepth 1 -ctime "+$days" -print0 2>/dev/null)
}

sweep_all() {
  sweep_repos
  sweep_children "$HOME/Library/Caches/KissMailCI"
  sweep_children "$HOME/.gradle/caches"
  sweep_children "$HOME/.gradle/wrapper/dists"
  sweep_children "$HOME/Library/Developer/Xcode/DerivedData"
  sweep_device_support
  sweep_simulators
  sweep_docker
  sweep_trash
  sweep_agents
}

# Top-level names in the places agents must not fill, one path per line.
home_items() {
  local dir
  for dir in "$HOME" "$code_dir" "$HOME/.agents"; do
    [[ -d "$dir" ]] && find "$dir" -mindepth 1 -maxdepth 1 ! -name .DS_Store 2>/dev/null
  done | sort
}

# What appeared since the last weekly run, then what agents keep outside
# scratch. The first run only takes the inventory.
find_strays() {
  local item kb
  if [[ -f "$seen_file" ]]; then
    while IFS= read -r item; do
      [[ -n "$item" ]] || continue
      kb=$(kb_of "$item")
      new_count=$((new_count + 1))
      strays+=("$(printf '%10s  new: %s' "$(human "${kb:-0}")" "${item/#$HOME/~}")")
    done < <(home_items | comm -13 "$seen_file" -)
  fi
  for item in "$HOME"/.agents/*; do
    case "${item##*/}" in claude | codex | gemini | scratch | skills | '*') continue ;; esac
    kb=$(kb_of "$item")
    if ((${kb:-0} >= 1048576)); then
      strays+=("$(printf '%10s  big: %s' "$(human "$kb")" "${item/#$HOME/~}")")
    elif stale "$item"; then
      strays+=("$(printf '%10s  unused for %s days: %s' "$(human "${kb:-0}")" "$days" "${item/#$HOME/~}")")
    fi
  done
  return 0
}

# Only the weekly run moves the inventory forward, so a report by hand does not
# hide what is new.
remember_items() {
  mkdir -p "$(dirname "$seen_file")"
  home_items >"$seen_file.new" && mv -f "$seen_file.new" "$seen_file"
}

print_report() {
  mkdir -p "$log_dir"
  {
    if [[ "$mode" == apply ]]; then
      printf 'mac-cleanup %s: removed, unused for %s days\n\n' "$(date '+%Y-%m-%d %H:%M')" "$days"
    else
      printf 'mac-cleanup %s: would remove (nothing deleted), unused for %s days\n\n' \
        "$(date '+%Y-%m-%d %H:%M')" "$days"
    fi
    if ((${#lines[@]})); then printf '%s\n' "${lines[@]}"; fi
    printf '\nTotal: %s (plus Docker)\n' "$(human "$total_kb")"
    if ((${#strays[@]})); then
      printf '\nOutside the sandbox, for you to judge (nothing removed):\n'
      printf '%s\n' "${strays[@]}"
      printf '\n'
    fi
    df -h /System/Volumes/Data | awk 'NR == 2 { printf "Disk: %s free of %s (%s used)\n", $4, $2, $5 }'
  } | tee "$report_file"
}

notify() {
  osascript -e "display notification \"$1\" with title \"Ménage du Mac\"" 2>/dev/null || true
}

case "${1:-report}" in
  report)
    sweep_all
    find_strays
    print_report
    ;;
  apply)
    mode=apply
    sweep_all
    find_strays
    print_report
    ;;
  run)
    if [[ -f "$auto_file" ]]; then
      mode=apply
      sweep_all
      find_strays
      print_report >/dev/null
      notify "$(human "$total_kb") libérés (rapport : ~/Library/Logs/mac-cleanup)"
    else
      sweep_all
      find_strays
      print_report >/dev/null
      notify "$(human "$total_kb") à libérer : voir ~/Library/Logs/mac-cleanup/last-report.txt"
    fi
    ((new_count == 0)) || notify "$new_count nouveauté(s) hors du bac à sable : voir le rapport"
    remember_items
    ;;
  auto)
    case "${2:-}" in
      on) mkdir -p "$(dirname "$auto_file")" && touch "$auto_file" && echo 'Weekly cleanup removes files.' ;;
      off) /bin/rm -f "$auto_file" && echo 'Weekly cleanup only reports.' ;;
      *) echo 'usage: auto on|off' >&2; exit 64 ;;
    esac
    ;;
  *)
    echo "Usage: $0 report|apply|run|auto on|off" >&2
    exit 64
    ;;
esac
