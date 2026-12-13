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
