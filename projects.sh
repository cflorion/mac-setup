#!/usr/bin/env bash
#
# projects.sh - Clone Florion's active projects into ~/code and install the
# background jobs each project owns, by this Mac's role. Run by `make projects`
# (part of make install and make update).
#
# A job's code and its installer live in the project's own repository: this
# list only says which Mac runs which installer. An installer runs when its
# LaunchAgent is missing (a new Mac, or a job removed by hand); the project
# updates a running job itself. FORCE=1 runs every installer of this role.
# Machine-specific secrets an installer needs (keys, tokens) come from the
# secrets backup first: an installer that fails is reported as a manual step.
#
set -euo pipefail

repo="$(cd "$(dirname "$0")" && pwd)"
manual() { "$repo/manual-step.sh" "$@"; }
role="$(cat "$HOME/.config/mac-setup/role" 2>/dev/null || echo laptop)"
code="$HOME/code"

# Active projects, cloned on every Mac: GitHub repository [folder in ~/code].
CLONES=(
  "cflorion/flot"
  "cflorion/ioniontv"
  "cflorion/popina-payment-terminal"
  "cflorion/epaper-frame"
  "cflorion/popina-tips"
  "cflorion/ionCode ioncode"
  "kissapps-studio/kissmail"
  "kissapps-studio/boox-linux"
  "kissapps-studio/kissapps-site"
  "popina/pragma-pos-flutter"
)

# Background jobs: role | folder in ~/code | LaunchAgent label | installer (run in the folder).
# desktop = the home Mac, where the payment terminals and the BOOX tablets are plugged in.
JOBS=(
  "desktop|popina-payment-terminal|com.popina.tpe-remote|tools/tpe-remote/install.sh"
  "desktop|popina-payment-terminal|com.popina.fault-drill|tools/fault-drill.sh night-on"
  "desktop|boox-linux|io.github.cflorion.boox-clip|/usr/bin/python3 tools/mac-clipboard/boox-clip.py install"
  "desktop|boox-linux|studio.kissapps.os-switch.palma|/usr/bin/python3 scripts/install-os-switch-mac.py"
  # ioniontv's GitHub Actions service knows a single Mac: the desktop only.
  "desktop|ioniontv|com.chezion.mac-runners|scripts/mac-runners.sh install"
)

if gh auth status >/dev/null 2>&1; then
  for entry in "${CLONES[@]}"; do
    read -r slug dir <<<"$entry"
    dir="${dir:-${slug##*/}}"
    [[ -e "$code/$dir/.git" ]] && continue
    if gh repo clone "$slug" "$code/$dir" -- --quiet 2>/dev/null; then
      echo "  Cloned $slug into ~/code/$dir"
    else
      manual "Could not clone $slug" "Check access, then run: make projects"
    fi
  done
else
  manual "Projects not cloned (GitHub not signed in)" "Run: gh auth login, then: make projects"
fi

# Secrets that live inside a project folder (keys in boox-linux/artifacts…)
# could only be restored once the project was cloned.
bash "$repo/secrets/vault.sh" pull >/dev/null 2>&1 || true

for job in "${JOBS[@]}"; do
  IFS='|' read -r want dir label cmd <<<"$job"
  [[ "$want" == "$role" ]] || continue
  [[ -d "$code/$dir" ]] || continue
  if [[ -f "$HOME/Library/LaunchAgents/$label.plist" && "${FORCE:-0}" != 1 ]]; then
    continue
  fi
  echo "  $dir: installing $label"
  if ! ( cd "$code/$dir" && eval "$cmd" ) >>"$HOME/Library/Logs/mac-setup-projects.log" 2>&1; then
    manual "$label (from $dir) did not install" \
      "See ~/Library/Logs/mac-setup-projects.log, then run: make projects"
  fi
done
