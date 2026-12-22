#!/usr/bin/env bash
#
# app-control.sh - The macOS permission that lets a program control other apps
# (what AXIsProcessTrusted checks), whose place in System Settings keeps moving:
#
#   macOS 26 and before   Accessibility
#   macOS 27.0 to 27.2    Device Control and Data Access
#   macOS 27.3 and later  System & App Protection Override; Accessibility only
#                         lists assistive tools and has no + button any more,
#                         and macOS no longer asks by itself
#                         (https://support.apple.com/149699)
#
#   ./app-control.sh pane         print where to click, for a manual step
#   ./app-control.sh skhd         return at once when skhd runs; else, in a
#                                 terminal, guide the person and wait until it
#                                 does; during make install, only remind
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

version="$(sw_vers -productVersion).0"
major="${version%%.*}"
rest="${version#*.}"
minor="${rest%%.*}"
override=no
if [[ "$major" -gt 27 || ( "$major" -eq 27 && "$minor" -ge 3 ) ]]; then override=yes; fi

pane() {
  local name
  if [[ "$override" == yes ]]; then
    name="System & App Protection Override (Ignorer les protections du système et des apps)"
  elif [[ "$major" -eq 27 ]]; then
    name="Device Control and Data Access"
  else
    name="Accessibility"
  fi
  echo "System Settings > Privacy & Security > $name"
}

# skhd exits at once without the permission, and launchd starts it again every
# 10 s: it has the permission when the same process is still there 3 s later.
skhd_runs() {
  local pid
  pid=$(pgrep -x skhd | head -1)
  [[ -n "$pid" ]] || return 1
  sleep 3
  kill -0 "$pid" 2>/dev/null
}

allow_skhd() {
  local path end
  if skhd_runs; then
    echo "   skhd runs"
    return 0
  fi
  if [[ -n "${MAC_SETUP_MANUAL_STEPS:-}" || ! -t 0 ]]; then
    "$here/manual-step.sh" "Hyper shortcuts do nothing until skhd may control other apps. Run: cd ~/code/mac-setup && make skhd" \
      "It opens the settings, says where to click and waits until it works"
    return 0
  fi

  path=$(readlink -f "$(command -v skhd)")
  printf '%s' "$path" | pbcopy
  open "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension" || true
  echo ""
  echo "  skhd needs your permission to control other apps."
  echo "  1. $(pane)"
  echo "     If skhd is already in the list, select it and take it out with -"
  echo "  2. Click +. Take skhd if it is offered; else choose an app, press Cmd+Shift+G,"
  echo "     paste (the path is already copied) and confirm:"
  echo "     $path"
  if [[ "$override" == yes ]]; then
    echo "  3. Click the gray button Override System Protections (Ignorer les protections"
    echo "     du système), not Choose Apps: skhd acts in every app"
    echo "  4. Click OK beside each item, then the last button, and type your password"
  else
    echo "  3. Turn skhd on in the list"
  fi
  echo ""
  echo "  Waiting for skhd to start (10 min at most, Ctrl+C to stop)..."
  end=$((SECONDS + 600))
  while [[ "$SECONDS" -lt "$end" ]]; do
    if skhd_runs; then
      echo "  ✓ skhd runs: try Hyper+W, WezTerm opens"
      return 0
    fi
    sleep 2
  done
  echo "  skhd still does not run. Its log: /tmp/skhd_$USER.err.log"
  return 1
}

case "${1:-}" in
  pane) pane ;;
  skhd) allow_skhd ;;
  *)
    echo "usage: $0 pane | skhd" >&2
    exit 1
    ;;
esac
