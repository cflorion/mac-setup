#!/usr/bin/env bash
#
# skhd-service.sh - (Re)install skhd's LaunchAgent and start it (make skhd).
#
# skhd copies the PATH of the shell that installs its service into the plist, and
# app-fullscreen lives in ~/.local/bin: the plist is written again each time.
# `skhd --install-service` refuses when the file is still there, and on Mat
# (2026-12-22) `skhd --uninstall-service` had left it without a word, which
# stopped make skhd. So the file is removed here, and a file that stays (the
# reason is printed) is used as it is.
#
set -euo pipefail

export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
agents="$HOME/Library/LaunchAgents"
# The label changes from koekeishiya to asmvik after skhd 0.3.9.
labels=(com.koekeishiya.skhd com.asmvik.skhd)

for label in "${labels[@]}"; do
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  /bin/rm -f "$agents/$label.plist" || true
done

skhd --install-service || echo "   Keeping the service file that is already there"

# launchd may still be closing the former service: starting it then fails.
for _ in 1 2 3 4 5; do
  if skhd --start-service; then exit 0; fi
  sleep 2
done
echo "   skhd's service did not start" >&2
exit 1
