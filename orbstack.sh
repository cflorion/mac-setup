#!/usr/bin/env bash
#
# orbstack.sh - OrbStack (Linux builds, containers) always runs, out of sight, on
# every Mac (Florion, 2026-12-28): the engine alone, no window, no Dock icon, no
# menu bar icon, not among the open apps. A LaunchAgent runs `orb start` at login
# instead of the app. Opening OrbStack by hand still works.
#
# Checked on 2.3.1 (2026-12-28): `orb start` launches the engine, plus a hidden
# copy of the app only when the menu bar icon is on. When the app itself starts
# with that icon off, it stays among the open apps. Without the app, OrbStack no
# longer updates itself: open it once, or `brew upgrade --greedy orbstack`.
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
label="io.github.cflorion.orbstack"
plist="$HOME/Library/LaunchAgents/$label.plist"
bin="/Applications/OrbStack.app/Contents/MacOS"
orb="$bin/bin/orb"
domain="gui/$(id -u)"

echo "==> OrbStack (always on, out of sight)..."
if [[ ! -x "$orb" ]]; then
  echo "  OrbStack is not installed, skipped"
  exit 0
fi

if [[ "$("$orb" config get app.start_at_login 2>/dev/null)" != false ]] &&
  ! "$orb" config set app.start_at_login false >/dev/null 2>&1; then
  "$here/manual-step.sh" "Open OrbStack once, then run: make orbstack (it then starts by itself, out of sight)"
  exit 0
fi
defaults write dev.kdrag0n.MacVirt global_showMenubarExtra -bool false

wanted="$(sed "s|__HOME__|$HOME|g" "$here/launchd/$label.plist")"
if [[ "$(cat "$plist" 2>/dev/null || true)" != "$wanted" ]] ||
  ! launchctl print "$domain/$label" >/dev/null 2>&1; then
  # First time here: the app is probably open, and closing it needs a restart of
  # the engine, never under a running container or Linux machine.
  if pgrep -x OrbStack >/dev/null; then
    if containers="$("$bin/xbin/docker" --context orbstack ps -q 2>/dev/null)" &&
      machines="$("$orb" list -r -q 2>/dev/null)" && [[ -z "$containers$machines" ]]; then
      "$orb" stop
      pkill -x OrbStack || true
      sleep 2
    else
      echo "  OrbStack is in use: its app goes away at the next login"
    fi
  fi
  mkdir -p "$HOME/Library/LaunchAgents"
  launchctl bootout "$domain/$label" 2>/dev/null || true
  printf '%s\n' "$wanted" >"$plist"
  launchctl bootstrap "$domain" "$plist"
fi

# Always on: also after someone stopped it (nothing happens when it runs).
[[ "$("$orb" status 2>/dev/null)" == Running ]] || "$orb" start >/dev/null
