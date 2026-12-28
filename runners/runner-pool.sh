#!/usr/bin/env bash
# runner-pool — one service for every GitHub Actions runner on this Mac.
#
# Each line of ~/.config/mac-setup/runners.conf (local, never committed: the
# repo is public) declares a group of slots:
#
#   ID  SCOPE                      SLOTS  LABELS
#   kissapps-mac  org:acme         1      acme-mac
#   widgets       repo:me/widgets  2      widgets-mac,xcode
#
# Two optional columns: POST (only the Mac that holds it in posts.txt serves
# the group, "-" for none) and NEEDS (docker, android, mac-vm: a Mac without them
# keeps out of the group instead of failing its jobs).
#
# SCOPE is org:NAME (one runner serves every repository of the organisation)
# or repo:OWNER/NAME (personal repositories cannot share runners). Every slot
# registers a just-in-time runner, takes exactly one job, then registers a new
# one: a runner never sits idle long enough for GitHub to delete it, and
# nothing has to be re-configured when a repository moves.
#
# Each runner also gets the labels self-hosted, macOS, ARM64, mac-ROLE
# (mac-desktop / mac-laptop) and mac-NAME (mac-old / mac-retro / mac-gloss / mac-mat,
# when `make name` was run). Jobs run natively on the Mac, as this user.
#
#   install     write the LaunchAgent, register the groups in RunnerBar, start
#   uninstall   stop, remove idle registrations, remove the LaunchAgent
#   status      what is on, what runs
#   health      one line per problem ("ID reason"), nothing when all is well
#   on | off    take jobs on this Mac or not (off lets running jobs finish)
#   control     RunnerBar adapter: control pause|resume
#   run         what launchd runs
#   hook        job started/completed hook, called by the runner
#
# Two home Macs: the one that holds the "builds" post (posts.txt) goes first.
# The other keeps no idle runner registered while the first has one waiting
# for the same labels, so GitHub only sends it jobs when the first is busy or off.
#
# Default mode: on for the desktop, off for the laptop (role file of
# `make role`). The laptop is turned on from RunnerBar or `make runners-on`.
set -euo pipefail

# OrbStack's own folder last: its docker command is in neither Homebrew's nor
# /usr/local/bin on every Mac (gone from Gloss after OrbStack 2.3.2, 2026-12-28).
readonly base_path="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:/Applications/OrbStack.app/Contents/MacOS/xbin"
export PATH="$base_path"

readonly label=io.github.cflorion.runner-pool
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly here
readonly self="$here/runner-pool.sh"
readonly config_dir="$HOME/.config/mac-setup"
readonly conf="$config_dir/runners.conf"
readonly role_file="$config_dir/role"
readonly name_file="$config_dir/name"
readonly data="$HOME/.local/share/runner-pool"
readonly template="$data/template"
readonly slots_dir="$data/slots"
readonly state="$HOME/.local/state/runner-pool"
readonly mode_file="$state/mode"
readonly plist="$HOME/Library/LaunchAgents/${label}.plist"
readonly log_dir="$HOME/Library/Logs/runner-pool"
readonly runnerbar_repo="$HOME/code/runnerbar"
readonly beat_seconds=5

fail() {
  printf 'runner-pool: %s\n' "$1" >&2
  exit 1
}

log() {
  printf '%s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

role() {
  local value
  value=$(cat "$role_file" 2>/dev/null || true)
  [[ "$value" == desktop ]] && printf 'desktop' || printf 'laptop'
}

mode() {
  local value
  value=$(cat "$mode_file" 2>/dev/null || true)
  case "$value" in
    on | off) printf '%s' "$value" ;;
    *) [[ "$(role)" == desktop ]] && printf 'on' || printf 'off' ;;
  esac
}

set_mode() {
  mkdir -p "$state"
  printf '%s\n' "$1" >"$mode_file"
}

# Groups from the config: "ID SCOPE SLOTS LABELS [POST]" per line, comments
# skipped. A group with a POST exists only on the Mac that holds it (posts.txt).
groups() {
  [[ -f "$conf" ]] || return 0
  awk -v me="$(cat "$name_file" 2>/dev/null || true)" '
    /^[[:space:]]*(#|$)/ { next }
    FILENAME != ARGV[2] { holder[$1] = $2; next }
    $5 == "" || $5 == "-" || holder[$5] == me { print $1, $2, $3, ($4 == "" ? "-" : $4) }
  ' "${POSTS_FILE:-$here/../posts.txt}" "$conf"
}

# Prints what this Mac lacks to run a group's jobs (6th column of its line),
# nothing when it has everything.
lacks() {
  local need needs
  needs=$(awk -v id="$1" '$1 == id { print $6 }' "$conf" 2>/dev/null || true)
  for need in ${needs//,/ }; do
    case "$need" in
      docker) command -v docker >/dev/null || printf 'Docker (OrbStack)' ;;
      android)
        [[ -x /opt/homebrew/opt/openjdk@17/bin/java ]] || { printf 'Java 17'; return 0; }
        [[ -d "$HOME/Library/Android/sdk/platforms" ||
          -d "$HOME/.local/share/kissmail/android/sdk/platforms" ]] || printf 'Android SDK' ;;
      mac-vm)
        [[ -e "$HOME/.local/share/kissmail/mac-journeys/tart/vms/kissmail-journeys" ||
          -e "$HOME/.agents/kissmail-mac-journeys/tart/vms/kissmail-journeys" ]] ||
          printf 'machine virtuelle macOS' ;;
      *) printf '%s' "$need" ;;
    esac
  done
}

# Docker must answer before a runner that needs it registers. Started only
# here, when this Mac is about to take jobs: a laptop does not run it for nothing.
docker_ready() {
  [[ ",$(awk -v id="$1" '$1 == id { print $6 }' "$conf")," == *,docker,* ]] || return 0
  docker info >/dev/null 2>&1 && return 0
  command -v orb >/dev/null && orb start >/dev/null 2>&1
  docker info >/dev/null 2>&1
}

# What RunnerBar says about a group without a job; nothing when all is normal.
note() {
  local error=$1 first
  case "$error" in
    '') printf 'Démarrage…' ;;
    standby)
      first=$("$here/../posts.sh" holder builds 2>/dev/null || true)
      printf 'En renfort, quand mac-%s est occupé' "${first:-?}" ;;
    'missing: '*) printf 'Il manque : %s' "${error#missing: }" ;;
    *) printf 'GitHub refuse ce Mac (make runners-status)' ;;
  esac
}

api_base() {
  case "$1" in
    org:*) printf 'orgs/%s/actions/runners' "${1#org:}" ;;
    repo:*) printf 'repos/%s/actions/runners' "${1#repo:}" ;;
    *) return 1 ;;
  esac
}

actions_url() {
  case "$1" in
    org:*) printf 'https://github.com/organizations/%s/settings/actions/runners' "${1#org:}" ;;
    repo:*) printf 'https://github.com/%s/actions' "${1#repo:}" ;;
  esac
}

# Runner names are ROLE-ID-N-TIMESTAMP[-MAC]; a slot is ROLE-ID-N. The Mac at
# the end is what tells, in a job's record on GitHub, which Mac ran it: both
# home Macs can have the same role (read by pulse/collect.py).
slot_of() {
  local name=$1
  case "$name" in *-old | *-retro | *-gloss | *-mat) name=${name%-*} ;; esac
  printf '%s' "${name%-*}"
}

# Succeeds when the Mac that takes builds first has an idle runner for these
# labels. When GitHub does not answer, this Mac takes jobs.
stand_by() {
  local scope=$1 labels=$2 first base count
  first=$("$here/../posts.sh" holder builds 2>/dev/null || true)
  [[ -n "$first" && "$first" != "$(cat "$name_file" 2>/dev/null || true)" ]] || return 1
  base=$(api_base "$scope") || return 1
  [[ "$labels" == - ]] && labels=""
  count=$(gh api "$base?per_page=100" 2>/dev/null | jq --arg want "mac-$first${labels:+,$labels}" \
    '[.runners[] | select(.status == "online" and (.busy | not))
      | [.labels[].name] as $has | select(($want | split(",")) - $has == [])] | length' 2>/dev/null) || return 1
  [[ "$count" =~ ^[0-9]+$ ]] && ((count > 0))
}

# The official runner, unpacked once; each slot is an APFS clone of it.
ensure_template() {
  [[ -x "$template/run.sh" ]] && return 0
  local archive
  archive=$(mktemp -d)
  log "downloading the GitHub Actions runner (actions/runner, osx-arm64)"
  # Each step checked by hand: this runs in a retry loop, where set -e is off.
  gh release download --repo actions/runner --pattern 'actions-runner-osx-arm64-*.tar.gz' \
    --dir "$archive" || return 1
  rm -rf "$template.new"
  mkdir -p "$template.new"
  tar -xzf "$archive"/actions-runner-osx-arm64-*.tar.gz -C "$template.new" || return 1
  rm -rf "$archive"
  [[ -x "$template.new/run.sh" ]] || return 1
  printf 'LANG=en_US.UTF-8\nLC_ALL=en_US.UTF-8\n' >"$template.new/.env"
  mv "$template.new" "$template"
}

slot_dir() {
  local dir="$slots_dir/$1"
  if [[ ! -x "$dir/run.sh" ]]; then
    mkdir -p "$slots_dir"
    cp -cR "$template" "$dir" 2>/dev/null || cp -R "$template" "$dir"
  fi
  # The PATH of the jobs, written each time: older slots get a change too.
  printf '%s\n' "$HOME/.cargo/bin:$base_path" >"$dir/.path"
  printf '%s' "$dir"
}

delete_runner() {
  local scope=$1 id=$2 base
  base=$(api_base "$scope") || return 1
  gh api -X DELETE "$base/$id" >/dev/null 2>&1
}

# One slot: register a just-in-time runner, let it take one job, repeat.
slot_loop() {
  local id=$1 scope=$2 n=$3 labels=$4
  local slot base dir response runner_id jit name
  slot="$(role)-${id}-${n}"
  base=$(api_base "$scope") || {
    log "$id: unknown scope $scope (org:NAME or repo:OWNER/NAME)"
    return 0
  }
  dir=$(slot_dir "$slot")

  local args=(-f "labels[]=self-hosted" -f "labels[]=macOS" -f "labels[]=ARM64"
    -f "labels[]=mac-$(role)")
  local machine
  machine=$(cat "$name_file" 2>/dev/null || true)
  case "$machine" in old | retro | gloss | mat) args+=(-f "labels[]=mac-$machine") ;; esac
  local extra
  if [[ "$labels" != - ]]; then
    IFS=, read -r -a extra <<<"$labels"
    for l in "${extra[@]}"; do args+=(-f "labels[]=$l"); done
  fi

  local lacking
  while true; do
    if [[ "$(mode)" != on ]]; then
      rm -f "$state/slots/$slot.error"
      sleep 10
      continue
    fi
    lacking=$(lacks "$id")
    if [[ -n "$lacking" ]]; then
      printf 'missing: %s' "$lacking" >"$state/slots/$slot.error"
      sleep 60
      continue
    fi
    if stand_by "$scope" "$labels"; then
      echo standby >"$state/slots/$slot.error"
      sleep 20
      continue
    fi
    if ! docker_ready "$id"; then
      printf 'missing: Docker (OrbStack)' >"$state/slots/$slot.error"
      sleep 30
      continue
    fi
    name="${slot}-$(date +%s)"
    case "$machine" in old | retro | gloss | mat) name+="-$machine" ;; esac
    if ! response=$(gh api -X POST "$base/generate-jitconfig" -f "name=$name" \
      -F runner_group_id=1 -f work_folder=_work "${args[@]}" 2>&1); then
      log "$slot: GitHub refused the registration: ${response//$'\n'/ }"
      printf '%s\n' "$response" | head -c 300 >"$state/slots/$slot.error"
      sleep 60
      continue
    fi
    rm -f "$state/slots/$slot.error"
    runner_id=$(jq -r '.runner.id' <<<"$response")
    jit=$(jq -r '.encoded_jit_config' <<<"$response")
    printf '%s %s\n' "$runner_id" "$scope" >"$state/slots/$slot.runner"

    (
      cd "$dir"
      export ACTIONS_RUNNER_HOOK_JOB_STARTED="$here/hook-job-started.sh"
      export ACTIONS_RUNNER_HOOK_JOB_COMPLETED="$here/hook-job-completed.sh"
      exec ./run.sh --jitconfig "$jit"
    ) >>"$log_dir/$slot.log" 2>&1 &
    printf '%s\n' "$!" >"$state/slots/$slot.pid"
    wait "$!" || log "$slot: runner exited with $?"
    rm -f "$state/slots/$slot.runner" "$state/slots/$slot.pid" "$state/jobs/$slot.json"
    sleep 2
  done
}

# Called by the runner (via the two hook wrappers) with GITHUB_* set.
hook() {
  local event=$1 slot
  slot=$(slot_of "${RUNNER_NAME:?}")
  mkdir -p "$state/jobs"
  if [[ "$event" == started ]]; then
    local url="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}"
    jq -n -c --arg name "${GITHUB_JOB:-job}" \
      --arg workflow "${GITHUB_REPOSITORY#*/} · ${GITHUB_WORKFLOW:-}" \
      --arg url "$url" --arg started "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      '{name: $name, workflow: $workflow, url: $url, started_at: $started}' \
      >"$state/jobs/$slot.json.new"
    mv -f "$state/jobs/$slot.json.new" "$state/jobs/$slot.json"
  else
    rm -f "$state/jobs/$slot.json"
  fi
}

# One RunnerBar state file per group, rewritten every few seconds.
write_states() {
  local id scope slots labels online busy status jobs slot n file error message
  while read -r id scope slots labels; do
    online=0
    busy=0
    jobs='[]'
    error=''
    for ((n = 1; n <= slots; n++)); do
      slot="$(role)-${id}-${n}"
      [[ -f "$state/slots/$slot.runner" ]] && online=$((online + 1))
      [[ -f "$state/slots/$slot.error" ]] && error=$(cat "$state/slots/$slot.error" 2>/dev/null || true)
      if [[ -f "$state/jobs/$slot.json" ]]; then
        busy=$((busy + 1))
        jobs=$(jq -c --slurpfile job "$state/jobs/$slot.json" '. + $job' <<<"$jobs")
      fi
    done
    message=''
    if [[ "$(mode)" != on ]]; then
      status=paused
      message='En pause'
    elif [[ ! -x "$template/run.sh" ]]; then
      # First switch to on: the runner is still being downloaded.
      status=running
      message='Premier démarrage, téléchargement en cours…'
      if [[ -n "${download_failed:-}" ]]; then
        status=degraded
        message='Téléchargement impossible, nouvel essai…'
      fi
    elif ((online > 0)); then
      status=running
    else
      # Standing by for the first Mac is normal, not a fault; so is starting.
      [[ -z "$error" || "$error" == standby ]] && status=running || status=degraded
      message=$(note "$error")
    fi
    file="$state/runnerbar/$id.json"
    jq -n -c --arg status "$status" --arg updated "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      --argjson total "$slots" --argjson busy "$busy" --argjson jobs "$jobs" \
      --arg message "$message" --arg name "${scope#*:}" --arg url "$(actions_url "$scope")" \
      '{schema_version: 1, updated_at: $updated, service: ({status: $status} + if $message == "" then {} else {message: $message} end),
        capacity: {total: $total, busy: ([$busy, $total] | min)},
        repository: {name: $name, actions_url: $url}, jobs: $jobs}' >"$file.$$.new"
    mv -f "$file.$$.new" "$file"
  done < <(groups)
}

# Off: idle runners are unregistered at once; busy ones finish their job.
release_idle() {
  local file slot runner_id scope pid
  for file in "$state"/slots/*.runner; do
    [[ -f "$file" ]] || continue
    slot=$(basename "$file" .runner)
    [[ -f "$state/jobs/$slot.json" ]] && continue
    read -r runner_id scope <"$file"
    delete_runner "$scope" "$runner_id" || true
    pid=$(cat "$state/slots/$slot.pid" 2>/dev/null || true)
    [[ -n "$pid" ]] && pkill -TERM -P "$pid" 2>/dev/null || true
    [[ -n "$pid" ]] && kill -TERM "$pid" 2>/dev/null || true
  done
}

# The first Mac is free again: give up the idle runners it can serve. GitHub
# refuses to delete a runner that just took a job, which is then left alone.
yield_idle() {
  local id scope slots labels n slot runner_id pid
  while read -r id scope slots labels; do
    for ((n = 1; n <= slots; n++)); do
      slot="$(role)-${id}-${n}"
      [[ -f "$state/slots/$slot.runner" && ! -f "$state/jobs/$slot.json" ]] || continue
      stand_by "$scope" "$labels" || continue
      read -r runner_id _ <"$state/slots/$slot.runner"
      delete_runner "$scope" "$runner_id" || continue
      log "$slot: the first Mac is free, standing by"
      pid=$(cat "$state/slots/$slot.pid" 2>/dev/null || true)
      [[ -n "$pid" ]] || continue
      pkill -TERM -P "$pid" 2>/dev/null || true
      kill -TERM "$pid" 2>/dev/null || true
    done
  done < <(groups)
}

run() {
  command -v gh >/dev/null || fail 'gh is missing'
  command -v jq >/dev/null || fail 'jq is missing'
  mkdir -p "$state/slots" "$state/jobs" "$state/runnerbar" "$log_dir"
  rm -f "$state"/slots/* "$state"/jobs/*

  # Nothing to download while off (a fresh laptop may not have gh signed in
  # yet): wait for the first switch to on, and retry quietly on failure.
  local download_failed=''
  while true; do
    write_states
    if [[ "$(mode)" == on ]]; then
      ensure_template && break
      download_failed=1
    fi
    sleep 5
  done

  trap 'release_idle; keep_awake 0; kill $(jobs -p) 2>/dev/null; exit 0' TERM INT
  local id scope slots labels n
  while read -r id scope slots labels; do
    [[ "$slots" =~ ^[0-9]+$ ]] || continue
    for ((n = 1; n <= slots; n++)); do
      slot_loop "$id" "$scope" "$n" "$labels" &
    done
    log "$id: $slots slot(s) on $scope"
  done < <(groups)

  local last_mode beats=0
  last_mode=$(mode)
  while true; do
    if [[ "$(mode)" != "$last_mode" ]]; then
      last_mode=$(mode)
      log "mode: $last_mode"
      [[ "$last_mode" == off ]] && release_idle
    fi
    beats=$((beats + 1))
    if [[ "$last_mode" == on ]] && ((beats % 6 == 0)); then yield_idle; fi
    write_states
    keep_awake "$(find "$state/jobs" -name '*.json' | wc -l | tr -d ' ')"
    sleep "$beat_seconds" &
    wait "$!"
  done
}

# While a job runs, the Mac must not go to idle sleep (caffeinate -i). Held
# by the service, not by the job: the runner kills processes a job leaves.
keep_awake() {
  local busy=$1 pid_file="$state/caffeinate.pid" pid
  pid=$(cat "$pid_file" 2>/dev/null || true)
  if ((busy > 0)); then
    [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && return 0
    caffeinate -i &
    printf '%s\n' "$!" >"$pid_file"
  elif [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    rm -f "$pid_file"
  fi
}

register_runnerbar() {
  local id scope slots labels register="$runnerbar_repo/scripts/runnerbar.sh"
  [[ -x "$register" ]] || {
    printf 'RunnerBar not found in %s: run make runnerbar\n' "$runnerbar_repo"
    return 0
  }
  # Drop groups that left the config, then (re)declare the current ones.
  local source
  for source in "$HOME"/.runnerbar/sources.d/runner-pool-*.json; do
    [[ -f "$source" ]] && rm -f "$source"
  done
  while read -r id scope slots labels; do
    "$register" register "runner-pool-$id" "$id" "$state/runnerbar/$id.json" "$here/runnerbar-control.sh"
  done < <(groups)
}

install() {
  [[ -f "$conf" ]] || {
    mkdir -p "$config_dir"
    cp "$here/runners.conf.example" "$conf"
    printf 'Created %s from the example: list your organisations and repositories there.\n' "$conf"
  }
  mkdir -p "$(dirname "$plist")" "$log_dir" "$state/runnerbar"
  sed -e "s|__HOME__|$HOME|g" -e "s|__SCRIPT__|$self|g" \
    "$here/../launchd/${label}.plist" >"$plist"
  plutil -lint "$plist" >/dev/null
  launchctl bootout "gui/$(id -u)/${label}" 2>/dev/null || true
  for _ in {1..50}; do
    launchctl print "gui/$(id -u)/${label}" >/dev/null 2>&1 || break
    sleep 0.1
  done
  launchctl bootstrap "gui/$(id -u)" "$plist"
  register_runnerbar
  printf 'runner-pool started (%s, mode %s).\n' "$(role)" "$(mode)"
  [[ "$(mode)" == on ]] || printf 'Turn it on with: make runners-on (or from RunnerBar)\n'
}

uninstall() {
  launchctl bootout "gui/$(id -u)/${label}" 2>/dev/null || true
  release_idle
  rm -f "$plist" "$HOME"/.runnerbar/sources.d/runner-pool-*.json
  printf 'runner-pool removed (runners in %s kept).\n' "$data"
}

status() {
  printf 'Mac: %s, mode %s, service %s\n' "$(role)" "$(mode)" \
    "$(launchctl print "gui/$(id -u)/${label}" >/dev/null 2>&1 && echo loaded || echo 'not loaded')"
  local id scope slots labels n slot
  while read -r id scope slots labels; do
    printf '%s (%s, labels %s):\n' "$id" "$scope" "$labels"
    for ((n = 1; n <= slots; n++)); do
      slot="$(role)-${id}-${n}"
      if [[ -f "$state/jobs/$slot.json" ]]; then
        printf '  %s: busy, %s\n' "$slot" "$(jq -r '.workflow + " / " + .name' "$state/jobs/$slot.json")"
      elif [[ -f "$state/slots/$slot.runner" ]]; then
        printf '  %s: waiting for a job\n' "$slot"
      elif [[ "$(cat "$state/slots/$slot.error" 2>/dev/null)" == standby ]]; then
        printf '  %s: standing by, the first Mac is free\n' "$slot"
      elif [[ -f "$state/slots/$slot.error" ]]; then
        printf '  %s: error, %s\n' "$slot" "$(head -c 160 "$state/slots/$slot.error")"
      else
        printf '  %s: not registered\n' "$slot"
      fi
    done
  done < <(groups)
}

# Read by runners/watch.py. A Mac that stands by, or a group whose slots all
# work, is healthy; "paused" says since when nobody takes this Mac's jobs.
health() {
  local id scope slots labels n slot free file
  [[ -n "$(groups)" ]] || return 0
  if ! launchctl print "gui/$(id -u)/${label}" >/dev/null 2>&1; then
    printf 'service stopped\n'
    return 0
  fi
  if [[ "$(mode)" != on ]]; then
    [[ -f "$mode_file" ]] && printf 'service paused %s\n' "$(stat -f %m "$mode_file" 2>/dev/null || stat -c %Y "$mode_file")"
    return 0
  fi
  while read -r id scope slots labels; do
    file="$state/runnerbar/$id.json"
    if [[ ! -f "$file" || -n "$(find "$file" -mmin +5 2>/dev/null)" ]]; then
      printf '%s stuck\n' "$id"
      continue
    fi
    free=0
    for ((n = 1; n <= slots; n++)); do
      slot="$(role)-${id}-${n}"
      if [[ -f "$state/slots/$slot.runner" ||
        "$(cat "$state/slots/$slot.error" 2>/dev/null)" == standby ]]; then
        free=$((free + 1))
      fi
    done
    ((free > 0)) || printf '%s unregistered\n' "$id"
  done < <(groups)
}

control() {
  case "${1:-}" in
    pause)
      set_mode off
      printf 'Ce Mac ne prend plus de jobs. Les jobs en cours se terminent.\n'
      ;;
    resume)
      set_mode on
      printf 'Ce Mac reprend les jobs.\n'
      ;;
    *) fail 'usage: control pause|resume' ;;
  esac
  # The menu shows it at once, without waiting for the service's next look.
  write_states || true
}

case "${1:-}" in
  install) install ;;
  uninstall) uninstall ;;
  status) status ;;
  health) health ;;
  on) set_mode on; printf 'runner-pool: on\n' ;;
  off) set_mode off; printf 'runner-pool: off (running jobs finish)\n' ;;
  control) shift; control "$@" ;;
  run) run ;;
  hook) hook "${2:-}" ;;
  *)
    printf 'Usage: %s install|uninstall|status|health|on|off|control|run\n' "$0" >&2
    exit 64
    ;;
esac
