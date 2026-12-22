echo "==> Configuring Safari (empty page)"
# New windows, new tabs and the homepage (Cmd+Shift+H) all show an empty page
# instead of the Start Page or apple.com.
# NewWindowBehavior / NewTabBehavior: 0 Homepage, 1 Empty Page, 2 Same Page,
# 3 Bookmarks, 4 Start Page.
# Safari's preferences live in its sandbox container
# (~/Library/Containers/com.apple.Safari): the write only works when the
# terminal has Full Disk Access, so remind only when a setting is still wrong.
safari_blank_ok() {
  [[ "$(defaults read com.apple.Safari NewWindowBehavior 2>/dev/null)" == 1 &&
     "$(defaults read com.apple.Safari NewTabBehavior 2>/dev/null)" == 1 &&
     "$(defaults read com.apple.Safari HomePage 2>/dev/null)" == "about:blank" ]]
}
# Without Full Disk Access the settings cannot be read either: say so once per Mac,
# then trust the person (Mat, 2026-12-22: the reminder came back after it was
# done), and never quit Safari for a write that cannot work.
safari_plist="$HOME/Library/Containers/com.apple.Safari/Data/Library/Preferences/com.apple.Safari.plist"
safari_reminded="$HOME/.local/state/mac-setup/safari-reminded"
safari_hidden=no
safari_read_error="$(LC_ALL=C head -c 1 "$safari_plist" 2>&1 >/dev/null || true)"
if [[ "$safari_read_error" == *"not permitted"* ]]; then safari_hidden=yes; fi
if [[ "$safari_hidden" == no ]] && ! safari_blank_ok; then
  # A running Safari keeps its own copy and writes it back when it quits,
  # undoing the change: quit it first (only when something has to change).
  if pgrep -xq Safari; then
    osascript -e 'tell application "Safari" to quit' 2>/dev/null || true
    for _ in {1..20}; do pgrep -xq Safari || break; sleep 0.5; done
  fi
  defaults write com.apple.Safari NewWindowBehavior -int 1 2>/dev/null || true
  defaults write com.apple.Safari NewTabBehavior -int 1 2>/dev/null || true
  defaults write com.apple.Safari HomePage -string "about:blank" 2>/dev/null || true
fi
if [[ "$safari_hidden" == yes && -e "$safari_reminded" ]]; then
  echo "   Not checked: this terminal may not read Safari's settings (you were told once)"
elif ! safari_blank_ok; then
  if [[ "$safari_hidden" == yes ]]; then mkdir -p "${safari_reminded%/*}" && touch "$safari_reminded"; fi
  type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
  manual_step "Safari: open new windows, new tabs and the homepage on an empty page" \
    "Give this terminal Full Disk Access and re-run make macos-safari, or in" \
    "Safari › Settings › General: New windows open with › Empty Page," \
    "New tabs open with › Empty Page, Homepage › about:blank"
fi

echo "==> Configuring Safari (downloads in iCloud Drive)"
# Safari saves to the Downloads folder of iCloud Drive, the one in the Dock
# (dock.sh), on every Mac (Florion, 2026-12-22). The folder already exists in his
# iCloud: wait for it instead of creating it, which could leave a "Downloads 2".
type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
icloud_downloads="$HOME/Library/Mobile Documents/com~apple~CloudDocs/Downloads"
# macos-defaults.sh sources this file, `make macos-safari` runs it from the repo.
safari_downloads_js="${SCRIPT_DIR:-.}/macos/safari-downloads.js"
safari_downloads() { osascript -l JavaScript "$safari_downloads_js" "$@" 2>/dev/null || true; }
if [[ ! -d "$icloud_downloads" ]]; then
  manual_step "Downloads: the Downloads folder of iCloud Drive is not on this Mac yet" \
    "System Settings › your name › iCloud › Drive: turn on Sync this Mac," \
    "wait until Downloads shows up in iCloud Drive in the Finder, then run:" \
    "cd ~/code/mac-setup && make macos (sets it in the Dock and in Safari)"
elif [[ "$(safari_downloads)" == "$icloud_downloads" ]]; then
  echo "   Safari already saves to iCloud Drive › Downloads"
elif [[ "$(safari_downloads "$icloud_downloads")" == "$icloud_downloads" ]]; then
  echo "   Safari now saves to iCloud Drive › Downloads"
else
  manual_step "Safari: save downloads to the Downloads folder of iCloud Drive" \
    "Safari › Settings › General › File download location › Other…," \
    "then iCloud Drive › Downloads"
fi
