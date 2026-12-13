#!/usr/bin/env bash
#
# screen-off-after-sharing.sh - Turn Old's display off as soon as the last
# screen sharing session (Screens, VNC: TCP port 5900) ends, instead of leaving
# it lit until displaysleep. Only the display: the Mac itself never sleeps
# (pmset sleep 0, set by always-on.sh).
#
# Runs as the LaunchDaemon io.github.cflorion.screen-off-after-sharing, so it
# also works at the login window. Installed by always-on.sh.
#
set -euo pipefail

interval="${SCREEN_OFF_INTERVAL:-10}"

sessions() {
  /usr/sbin/netstat -an -p tcp | /usr/bin/awk '$6 == "ESTABLISHED" && $4 ~ /[.:]5900$/ { n++ } END { print n + 0 }'
}

was_shared=0
while true; do
  if (( $(sessions) > 0 )); then
    was_shared=1
  elif (( was_shared )); then
    # Wait a little: Screens may reconnect right away (network switch).
    sleep 5
    if (( $(sessions) == 0 )); then
      echo "$(date '+%F %T') screen sharing ended: display off"
      /usr/bin/pmset displaysleepnow
      was_shared=0
    fi
  fi
  sleep "$interval"
done
