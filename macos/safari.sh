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
if ! safari_blank_ok; then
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
if ! safari_blank_ok; then
  type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
  manual_step "Safari: open new windows, new tabs and the homepage on an empty page" \
    "Give this terminal Full Disk Access and re-run make macos-safari, or in" \
    "Safari › Settings › General: New windows open with › Empty Page," \
    "New tabs open with › Empty Page, Homepage › about:blank"
fi
