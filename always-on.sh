#!/usr/bin/env bash
#
# always-on.sh - Keep Old (the home Mac) reachable after a restart, before
# anyone logs in, so it can be restarted from afar (Screens, VNC, SSH).
#
#   - Tailscale runs as the command-line tailscaled system daemon (formula
#     `tailscale`, see the Brewfile) instead of the app, which only starts
#     after login. The app is removed.
#   - FileVault is turned off: with it on, a restart stops at the disk unlock
#     screen, before macOS and the network start.
#   - The Mac starts again by itself after a power cut.
#   - The Mac never sleeps (sleep 0, disksleep 0), only its display does:
#     after 2 min idle, and right away when a screen sharing session (Screens)
#     ends, through the LaunchDaemon in always-on/.
#   - The screen never locks: no session password when the display or the
#     screen saver comes back (sysadminctl -screenLock off).
#   - The session opens by itself after a restart (auto-login, possible
#     only with FileVault off).
#
# Does nothing on the other Macs. Needs sudo. Run it at home, not over
# Tailscale: switching from the app to the daemon drops the connection.
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
name=$("$here/machine-name.sh" get)
if [[ "$name" != old ]]; then
  echo "   Not Old (${name:-no name}): nothing to do"
  exit 0
fi

export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
daemon=/Library/LaunchDaemons/com.tailscale.tailscaled.plist

echo "==> Tailscale as a system daemon"
command -v tailscaled >/dev/null || brew install tailscale
if [[ -d /Applications/Tailscale.app ]]; then
  echo "   Removing the Tailscale app (it starts only after login)"
  osascript -e 'quit app "Tailscale"' 2>/dev/null || true
  brew uninstall --cask tailscale-app 2>/dev/null || sudo rm -rf /Applications/Tailscale.app
fi
if [[ ! -f "$daemon" ]]; then
  sudo "$(command -v tailscaled)" install-system-daemon
  sleep 3
fi
if tailscale status >/dev/null 2>&1; then
  echo "   Signed in: $(tailscale status --peers=false | awk 'NR==1 {print $2}')"
else
  echo "   Sign in to Tailscale: open the link printed below"
  # --operator lets this user run `tailscale set` without sudo. --reset
  # because the daemon may keep settings from an earlier setup
  # (e.g. --accept-routes), and `tailscale up` refuses to run without them.
  sudo tailscale up --reset --hostname=mac-old --operator="$USER" --accept-routes --timeout=5m ||
    "$here/manual-step.sh" "Tailscale (Old): sudo tailscale up --reset --hostname=mac-old --operator=$USER --accept-routes" \
      "then delete the former entry of this Mac in https://login.tailscale.com/admin/machines"
fi

echo "==> FileVault"
if fdesetup status | grep -q "FileVault is On"; then
  echo "   Turning FileVault off (asks for your Mac password; decryption runs in the background)"
  sudo fdesetup disable
else
  echo "   $(fdesetup status | head -1)"
fi

echo "==> Start again after a power cut"
if [[ "$(pmset -g | awk '/autorestart/ {print $2}')" != 1 ]]; then
  sudo pmset -a autorestart 1
fi
echo "   autorestart on"

echo "==> Never sleep, only the display"
want="sleep 0 disksleep 0 displaysleep 2"
have=$(pmset -g | awk '$1 == "sleep" || $1 == "disksleep" || $1 == "displaysleep" {print $1, $2}' | sort | xargs)
if [[ "$have" != "disksleep 0 displaysleep 2 sleep 0" ]]; then
  sudo pmset -a $want
fi
echo "   $want"

echo "==> Display off when screen sharing ends"
label=io.github.cflorion.screen-off-after-sharing
dir="/Library/Application Support/mac-setup"
plist=/Library/LaunchDaemons/$label.plist
# Copied out of the repo: a root daemon must not run a file the user can edit.
if ! cmp -s "$here/always-on/screen-off-after-sharing.sh" "$dir/screen-off-after-sharing.sh" ||
  ! cmp -s "$here/launchd/$label.plist" "$plist"; then
  sudo mkdir -p "$dir"
  sudo install -m 755 -o root -g wheel "$here/always-on/screen-off-after-sharing.sh" "$dir/"
  sudo install -m 644 -o root -g wheel "$here/launchd/$label.plist" "$plist"
  sudo launchctl bootout system/$label 2>/dev/null || true
  sudo launchctl bootstrap system "$plist"
fi
echo "   $label running"

echo "==> No password when the display wakes"
# macOS ignores the old com.apple.screensaver askForPassword keys: only
# sysadminctl changes this, run as the user (not sudo), with their password.
if sysadminctl -screenLock status 2>&1 | grep -q "screenLock is off"; then
  echo "   screen lock off"
elif [[ -t 0 ]]; then
  echo "   Turning the screen lock off (type your Mac session password)"
  sysadminctl -screenLock off -password - ||
    "$here/manual-step.sh" "Screen lock (Old): sysadminctl -screenLock off -password -"
else
  "$here/manual-step.sh" "Screen lock (Old): sysadminctl -screenLock off -password -" \
    "or System Settings > Lock Screen > Require password after screen saver begins or display is turned off: Never"
fi

echo "==> Open the session by itself after a restart"
user=$(id -un)
if [[ "$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null)" == "$user" ]]; then
  echo "   auto-login: $user"
elif fdesetup status | grep -q "FileVault is Off" && [[ -t 0 ]]; then
  echo "   Turning auto-login on for $user (type your Mac session password)"
  sudo sysadminctl -autologin set -userName "$user" -password - ||
    "$here/manual-step.sh" "Auto-login (Old): sudo sysadminctl -autologin set -userName $user -password -"
else
  # FileVault still decrypting, or no terminal to type the password.
  "$here/manual-step.sh" "Auto-login (Old), once FileVault is fully off: sudo sysadminctl -autologin set -userName $user -password -" \
    "or System Settings > Users & Groups > Automatically log in as: $user"
fi
