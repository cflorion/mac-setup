#!/usr/bin/env bash
#
# always-on.sh - Keep the home Macs reachable after a restart, before anyone
# logs in, so they can be restarted from afar (Screens, VNC, SSH).
#
# Every Mac:
#   - Tailscale runs as the command-line tailscaled system daemon (formula
#     `tailscale`, see the Brewfile) instead of the app, which only starts
#     after login. The app is removed.
#
# Both home Macs, the M1 Max (old, later retro) and gloss:
#   - The Mac starts again by itself after a power cut.
#   - The Mac never sleeps (sleep 0, disksleep 0; gloss: only on its charger).
#
# The M1 Max only:
#   - FileVault is turned off: with it on, a restart stops at the disk unlock
#     screen, before macOS and the network start.
#   - Its display sleeps after 2 min idle, and right away when a screen sharing
#     session (Screens) ends, through the LaunchDaemon in always-on/.
#   - The screen never locks: no session password when the display or the
#     screen saver comes back (sysadminctl -screenLock off).
#   - The session opens by itself after a restart (auto-login, possible
#     only with FileVault off).
#
# On gloss and mat FileVault, the screen lock and the login password stay on
# (Florion, 2026-12-21); it only reminds when FileVault is off. Since macOS 26 a Mac with
# Remote Login on can be unlocked over SSH after a restart, with the account's
# password only (man apple_ssh_and_filevault). Tailscale is not up yet at that
# point, so go through the M1 Max: ssh iongloss@mac-gloss.local from there
# (tested 2026-12-21). That opens the disk, SSH and Tailscale, not the session:
# LaunchAgents such as the build service wait for a login, made from afar with
# Screen Sharing (VNC), which only System Settings can turn on.
#
# Needs sudo. Run it at home, not over
# Tailscale: switching from the app to the daemon drops the connection.
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
name=$("$here/machine-name.sh" get)
case "$name" in
  old | retro) locked=no ;;
  *) locked=yes ;;
esac
if [[ "$locked" == yes ]] && fdesetup status | grep -q "FileVault is Off"; then
  "$here/manual-step.sh" "FileVault is off on this Mac: System Settings > Privacy & Security > FileVault > Turn On" \
    "and keep the recovery key in the Passwords app"
fi
if [[ -z "$name" ]]; then
  "$here/manual-step.sh" "Name this Mac: make name NAME=retro|gloss|mat, then: make always-on"
  exit 0
fi

# MAC_SETUP_TEST_BIN: stand-ins of the test VM (tests/vm).
export PATH="${MAC_SETUP_TEST_BIN:+$MAC_SETUP_TEST_BIN:}/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"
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
# The daemon runs a copy in /usr/local/bin that brew does not update. Not over
# ssh: the restart could cut the session halfway and leave no daemon.
elif [[ -x /usr/local/bin/tailscaled ]] &&
  [[ "$(/usr/local/bin/tailscaled --version | head -1)" != "$(tailscaled --version | head -1)" ]]; then
  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    "$here/manual-step.sh" "Tailscale's service is older than the installed version: run make always-on on the Mac itself"
  else
    echo "   Updating the service to $(tailscaled --version | head -1)"
    sudo "$(command -v tailscaled)" install-system-daemon
    sleep 3
  fi
fi
if tailscale status >/dev/null 2>&1; then
  echo "   Signed in: $(tailscale status --peers=false | awk 'NR==1 {print $2}')"
else
  echo "   Sign in to Tailscale: open the link printed below"
  # --operator lets this user run `tailscale set` without sudo. --reset
  # because the daemon may keep settings from an earlier setup
  # (e.g. --accept-routes), and `tailscale up` refuses to run without them.
  sudo tailscale up --reset --hostname="mac-$name" --operator="$USER" --accept-routes --timeout=5m ||
    "$here/manual-step.sh" "Tailscale: sudo tailscale up --reset --hostname=mac-$name --operator=$USER --accept-routes" \
      "then delete the former entry of this Mac in https://login.tailscale.com/admin/machines"
fi

if [[ "$name" == mat ]]; then
  echo "   Not a home Mac: its sleep and power settings stay as they are"
  exit 0
fi

if [[ "$locked" == no ]]; then
echo "==> FileVault"
if fdesetup status | grep -q "FileVault is On"; then
  echo "   Turning FileVault off (asks for your Mac password; decryption runs in the background)"
  sudo fdesetup disable
else
  echo "   $(fdesetup status | head -1)"
fi
fi

echo "==> Start again after a power cut"
if [[ "$(pmset -g | awk '/autorestart/ {print $2}')" != 1 ]]; then
  sudo pmset -a autorestart 1
fi
echo "   autorestart on"

if [[ "$locked" == yes ]]; then
  echo "==> Never sleep on the charger"
  # The display keeps its own delay: here each wake asks for the password.
  have=$(pmset -g custom | awk '/^AC Power/ {ac = 1; next} /^[^ ]/ {ac = 0} ac && ($1 == "sleep" || $1 == "disksleep") {print $1, $2}' | sort | xargs)
  [[ "$have" == "disksleep 0 sleep 0" ]] || sudo pmset -c sleep 0 disksleep 0
  echo "   sleep 0 disksleep 0"
  echo "==> Screen Sharing, to open the session from afar after a restart"
  if nc -z -G 2 localhost 5900 >/dev/null 2>&1; then
    echo "   on"
  else
    "$here/manual-step.sh" "Screen Sharing is off: System Settings > General > Sharing > Screen Sharing" \
      "without it nobody can open this Mac's session from afar, and builds wait for it"
  fi
  exit 0
fi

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
# `sysadminctl -autologin set` hangs after the password on recent macOS, so
# this writes what it would: /etc/kcpassword (the password XOR-ed with
# Apple's fixed key, padded to 12 bytes) and loginwindow's autoLoginUser.
user=$(id -un)
if [[ "$(defaults read /Library/Preferences/com.apple.loginwindow autoLoginUser 2>/dev/null)" == "$user" ]] &&
  sudo test -s /etc/kcpassword; then
  echo "   auto-login: $user"
elif ! fdesetup status | grep -q "FileVault is Off"; then
  "$here/manual-step.sh" "Auto-login (Old): re-run make always-on once FileVault is fully off"
elif [[ ! -t 0 ]]; then
  "$here/manual-step.sh" "Auto-login (Old): run make always-on in a terminal" \
    "or System Settings > Users & Groups > Automatically log in as: $user"
else
  read -rsp "   Turning auto-login on for $user. Mac session password: " pw
  echo
  if ! dscl . -authonly "$user" "$pw" >/dev/null 2>&1; then
    unset pw
    "$here/manual-step.sh" "Auto-login (Old): wrong password, re-run make always-on"
  else
    PW="$pw" perl -e '
      my @k = (0x7D,0x89,0x52,0x23,0xD2,0xBC,0xDD,0xEA,0xA3,0xB9,0x1F);
      my $p = $ENV{PW}; my $r = length($p) % 12;
      $p .= "\0" x (12 - $r) if $r;
      my $i = 0; print join "", map { chr(ord($_) ^ $k[$i++ % 11]) } split //, $p;
    ' | sudo tee /etc/kcpassword >/dev/null
    unset pw
    sudo chown root:wheel /etc/kcpassword
    sudo chmod 600 /etc/kcpassword
    sudo defaults write /Library/Preferences/com.apple.loginwindow autoLoginUser "$user"
    echo "   auto-login: $user"
  fi
fi
