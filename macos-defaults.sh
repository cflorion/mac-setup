#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Manual steps join the run's list (manual-step.sh). Run on its own
# (`make macos`), this script keeps its own list and shows it at the end.
if [[ -z "${MAC_SETUP_MANUAL_STEPS:-}" ]]; then
  MAC_SETUP_MANUAL_STEPS="$(mktemp)"
  export MAC_SETUP_MANUAL_STEPS
  trap '"$SCRIPT_DIR/manual-step.sh" --show' EXIT
fi
manual_step() { "$SCRIPT_DIR/manual-step.sh" "$@"; }

source "$SCRIPT_DIR/macos/finder.sh"
source "$SCRIPT_DIR/macos/dock.sh"
source "$SCRIPT_DIR/macos/keyboard.sh"
source "$SCRIPT_DIR/macos/trackpad.sh"
source "$SCRIPT_DIR/macos/mission-control.sh"
source "$SCRIPT_DIR/macos/desktop.sh"
source "$SCRIPT_DIR/macos/control-center.sh"
source "$SCRIPT_DIR/macos/pointer.sh"
source "$SCRIPT_DIR/macos/safari.sh"
source "$SCRIPT_DIR/macos/crash-reporter.sh"
source "$SCRIPT_DIR/macos/icloud.sh"
source "$SCRIPT_DIR/macos/dns.sh"

echo "==> Restarting system services"
killall Finder || true
killall SystemUIServer || true
killall Dock || true

# -----------------------------------------------------------------------------
# TODO
# -----------------------------------------------------------------------------

# Security
# - Allow apps from identified developers / external sources

# Apps to install
# - SwitchResX (display resolution)
# - DisplayBuddy
# - Adobe Acrobat Reader
