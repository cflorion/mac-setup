#!/usr/bin/env bash
#
# Shows what an AI agent's sandbox lets a command do. Ask the agent (Claude Code,
# Codex…) to run it in its sandbox, without asking to leave it:
#
#   bash agents/sandbox-check.sh
#
# Creates empty files and removes them at once. Desktop, Documents and Downloads
# are left out: touching them can open a macOS permission window. The result is
# also kept in artifacts/sandbox-check.txt (git-ignored).
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
code="$(dirname "$here")"
bad=0

try_write() { # expected (yes|no), folder, label
  local file="$2/.sandbox-check-$$" got=no
  if [[ ! -d "$2" ]]; then
    echo "  --   $3: no such folder"
    return 0
  fi
  if (: >"$file") 2>/dev/null; then
    got=yes
    /bin/rm -f "$file"
  fi
  if [[ "$got" == "$1" ]]; then
    echo "  ok   write in $3: $got"
  else
    echo "  BAD  write in $3: $got, expected $1"
    bad=$((bad + 1))
  fi
}

show() { # label, command…: only told, neither good nor bad
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then echo "  info $label: yes"; else echo "  info $label: no"; fi
}

has_usb() { [[ "$(ioreg -p IOUSB -w0)" == *IOUSBHostDevice* ]]; }

report() {
  echo "Sandbox check on $(hostname -s), $(date '+%Y-%m-%d %H:%M')"
  try_write yes "$here" "the project"
  try_write yes "$code/agent-memory" "the agent memory"
  try_write yes "${TMPDIR:-/tmp}" "the temporary folder"
  try_write no "$HOME" "the home folder"
  try_write no "$code" "~/code"
  try_write no "$code/kissmail" "another project"
  try_write no "$HOME/.config/mac-setup" "this Mac's settings"
  show "internet (github.com)" curl -fsS -m 8 -o /dev/null https://github.com
  show "iPhone simulators" xcrun simctl list devices
  show "a USB device plugged in and visible" has_usb
  if ((bad == 0)); then echo "The sandbox protects the rest of the Mac"; else echo "$bad unexpected result(s)"; fi
}

mkdir -p "$here/artifacts"
report | tee "$here/artifacts/sandbox-check.txt"
