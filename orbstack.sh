#!/usr/bin/env bash
#
# orbstack.sh - OrbStack (Linux builds, containers) comes back after a restart.
#
#   orbstack.sh hidden   the engine alone: no window, no Dock icon, no menu bar
#                        icon, not among the open apps. A LaunchAgent runs
#                        `orb start` at login instead of the app. Opening
#                        OrbStack by hand still works.
#   orbstack.sh app      OrbStack's own start at login, with its icon
#
# Checked on 2.3.1 (2026-12-28): `orb start` launches the engine, plus a hidden
# copy of the app only when the menu bar icon is on. When the app itself starts
# with that icon off, it stays among the open apps. Without the app, OrbStack no
# longer updates itself: open it once, or `brew upgrade --greedy orbstack`.
#
set -euo pipefail

mode="${1:-app}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
label="io.github.cflorion.orbstack"
plist="$HOME/Library/LaunchAgents/$label.plist"
orb="/Applications/OrbStack.app/Contents/MacOS/bin/orb"
domain="gui/$(id -u)"

echo "==> OrbStack ($mode)..."
if [[ ! -x "$orb" ]]; then
  echo "  OrbStack is not installed, skipped"
  exit 0
fi

start_at_login() {
  [[ "$("$orb" config get app.start_at_login 2>/dev/null)" == "$1" ]] && return 0
  "$orb" config set app.start_at_login "$1" >/dev/null 2>&1 ||
    "$here/manual-step.sh" "Open OrbStack once, then run: make orbstack (it sets how OrbStack starts at login)"
}

if [[ "$mode" != hidden ]]; then
  if [[ -f "$plist" ]]; then
    launchctl bootout "$domain/$label" 2>/dev/null || true
    /bin/rm -f "$plist"
    defaults write dev.kdrag0n.MacVirt global_showMenubarExtra -bool true
  fi
  start_at_login true
  exit 0
fi

start_at_login false
defaults write dev.kdrag0n.MacVirt global_showMenubarExtra -bool false

mkdir -p "$HOME/Library/LaunchAgents"
wanted="$(sed "s|__HOME__|$HOME|g" "$here/launchd/$label.plist")"
if [[ "$(cat "$plist" 2>/dev/null || true)" != "$wanted" ]] ||
  ! launchctl print "$domain/$label" >/dev/null 2>&1; then
  launchctl bootout "$domain/$label" 2>/dev/null || true
  printf '%s\n' "$wanted" >"$plist"
  # Starts the engine too; does nothing when it already runs.
  launchctl bootstrap "$domain" "$plist"
fi
