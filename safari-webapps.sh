#!/usr/bin/env bash
set -euo pipefail

# Create Safari web apps (Safari > File > Add to Dock) that are missing from
# ~/Applications. Apple offers no command line for this, so the script drives
# Safari's menu through System Events: the app running it (terminal, Claude…)
# needs Accessibility access. Already present apps are left alone, so re-runs
# and `make sync` are cheap. Each web app keeps its own cookies: sign in once
# inside it, and accept notifications inside it (not in Safari).

# Name|URL — the name becomes ~/Applications/<Name>.app
WEBAPPS=(
  "Google Chat|https://chat.google.com/"
)

manual_step() { "$(dirname "$0")/manual-step.sh" "$@"; }
created=()

create_webapp() {
  local name="$1" url="$2"
  if [ -d "$HOME/Applications/$name.app" ]; then
    echo "  $name: already there."
    return 0
  fi
  echo "  $name: creating from $url..."
  open -a Safari "$url"
  sleep 6 # let the page load so Safari offers a proper icon
  osascript - "$name" >/dev/null <<'APPLESCRIPT'
on run argv
  set appName to item 1 of argv
  tell application "System Events"
    if (name of (first process whose frontmost is true)) is "loginwindow" then error "screen is locked"
  end tell
  tell application "Safari" to activate
  delay 1
  tell application "System Events" to tell process "Safari"
    perform action "AXRaise" of window 1
    delay 0.5
    -- File menu is the 3rd menu bar item (Apple, Safari, File) in every language.
    set addItem to missing value
    repeat with mi in menu items of menu 1 of menu bar item 3 of menu bar 1
      try
        if name of mi contains "Dock" then set addItem to mi
      end try
    end repeat
    if addItem is missing value then error "no Add to Dock item in Safari's File menu"
    if not (enabled of addItem) then error "Add to Dock is disabled (no page in front)"
    click addItem
    -- The dialog is a sheet on one of Safari's windows: a group holding the
    -- icon button, the name field and the URL field, plus Cancel / Add.
    set theSheet to missing value
    repeat 20 times
      repeat with w in windows
        if (count of sheets of w) > 0 then set theSheet to sheet 1 of w
      end repeat
      if theSheet is not missing value then exit repeat
      delay 0.25
    end repeat
    if theSheet is missing value then error "the Add to Dock sheet did not open"
    set value of text field 1 of group 1 of theSheet to appName
    delay 0.3
    set addButton to missing value
    repeat with b in buttons of theSheet
      if name of b is in {"Ajouter", "Add"} then set addButton to b
    end repeat
    if addButton is missing value then error "no Add button in the sheet"
    click addButton
  end tell
end run
APPLESCRIPT
  for _ in $(seq 1 20); do
    [ -d "$HOME/Applications/$name.app" ] && { echo "  $name: created."; created+=("$name"); return 0; }
    sleep 0.5
  done
  echo "  $name: not created."
  manual_step "Safari web app $name: open $url in Safari, then File > Add to Dock"
}

echo "==> Safari web apps..."
for entry in "${WEBAPPS[@]}"; do
  create_webapp "${entry%%|*}" "${entry#*|}" ||
    manual_step "Safari web app ${entry%%|*}: allow this terminal in $("$(dirname "$0")/app-control.sh" pane), then re-run make safari-webapps, or open ${entry#*|} in Safari > File > Add to Dock"
done
if (( ${#created[@]} )); then
  manual_step "Sign in once inside ${created[*]} (web app) and accept its notifications there, not in Safari"
fi
