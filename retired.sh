#!/usr/bin/env bash
set -euo pipefail

# Remove tools this repo dropped, so `make sync` clears them from the other Mac
# too (brew bundle installs what the Brewfile lists but never uninstalls).
# Cheap and silent when nothing is left. Part of `make install` and `make update`.

manual_step() { "$(dirname "$0")/manual-step.sh" "$@"; }

# --- Finicky (dropped 2026-12-12): links go straight to Safari again ---------
retire_finicky() {
  local app="" left=0
  local a
  for a in /Applications/Finicky.app "$HOME/Applications/Finicky.app"; do
    if [[ -d "$a" ]]; then app="$a"; fi
  done
  if command -v brew >/dev/null 2>&1 && brew list --cask finicky >/dev/null 2>&1; then left=1; fi
  if [[ -n "$app" || -L "$HOME/.finicky.js" || -e "$HOME/.finicky.js" ]]; then left=1; fi
  (( left )) || return 0

  echo "==> Removing Finicky..."

  # Hand links back to Safari first, while Finicky is still the default
  # browser. Apple has no command line for this: NSWorkspace asks the person
  # to confirm in a system dialog ("Use Safari" / "Keep Finicky").
  local swift_file
  swift_file="$(mktemp -d)/default-browser.swift"
  cat >"$swift_file" <<'SWIFT'
import AppKit
let ws = NSWorkspace.shared
guard let current = ws.urlForApplication(toOpen: URL(string: "https://example.com")!),
      current.lastPathComponent == "Finicky.app" else { exit(2) }
guard let safari = ws.urlForApplication(withBundleIdentifier: "com.apple.Safari") else { exit(1) }
var result: Int32? = nil
ws.setDefaultApplication(at: safari, toOpenURLsWithScheme: "http") { error in
  result = (error == nil) ? 0 : 1
}
let deadline = Date().addingTimeInterval(120)
while result == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
exit(result ?? 1)
SWIFT
  local rc=0
  swift "$swift_file" 2>/dev/null || rc=$?
  if (( rc == 0 )); then
    echo "  Default browser: Safari."
  elif (( rc != 2 )); then
    manual_step "Default browser: set Safari" \
      "System Settings › Desktop & Dock › Default web browser › Safari"
  fi
  rm -rf "$(dirname "$swift_file")"

  osascript -e 'tell application "Finicky" to quit' >/dev/null 2>&1 || true
  pkill -x Finicky 2>/dev/null || true
  osascript -e 'tell application "System Events" to delete (every login item whose name is "Finicky")' \
    >/dev/null 2>&1 || true

  if command -v brew >/dev/null 2>&1 && brew list --cask finicky >/dev/null 2>&1; then
    brew uninstall --zap --cask finicky || true
  fi
  if [[ -n "$app" && -d "$app" ]]; then rm -rf "$app"; fi

  # Config link (pointed at the repo's dotfiles/.finicky.js) and app data,
  # under both bundle ids Finicky has used (net.kassett, then se.johnste).
  rm -f "$HOME/.finicky.js"
  local id
  for id in net.kassett.finicky se.johnste.finicky; do
    rm -rf "$HOME/Library/Preferences/$id.plist" \
      "$HOME/Library/Caches/$id" \
      "$HOME/Library/HTTPStorages/$id" \
      "$HOME/Library/HTTPStorages/$id.binarycookies" \
      "$HOME/Library/Saved Application State/$id.savedState" \
      "$HOME/Library/WebKit/$id"
    defaults delete "$id" >/dev/null 2>&1 || true
  done
  rm -rf "$HOME/Library/Application Support/Finicky" "$HOME/Library/Logs/Finicky"

  # Forget the app in Launch Services, so it no longer shows as a browser.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -u "${app:-/Applications/Finicky.app}" >/dev/null 2>&1 || true

  echo "  Finicky removed."
}

# --- builtin-display (shelved 2026-12-17) ------------------------------------
# Hyper+E switch for the built-in screen: Glossy had a kernel panic in the
# display driver (EXDisplayPipe) about 10 minutes after a use. Code kept in
# display/, no longer installed. The screen is turned back on before removal.
retire_builtin_display() {
  local plist="$HOME/Library/LaunchAgents/io.github.cflorion.builtin-display.plist"
  local bin="$HOME/.local/share/mac-setup/builtin-display"
  local state="$HOME/.local/state/builtin-display"
  [[ -e "$plist" || -e "$bin" || -e "$state" ]] || return 0

  echo "==> Removing builtin-display..."
  if [[ -x "$bin" ]]; then "$bin" on >/dev/null 2>&1 || true; fi
  launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null || true
  rm -f "$plist" "$bin" "$HOME/Library/Logs/builtin-display.log"
  rm -rf "$state"
  echo "  builtin-display removed."
}

# SketchyBar (menu-bar replacement) was dropped in the 2026-12-06 app triage,
# but brew bundle never uninstalls: its formula and the theme-reload agent
# stayed on mac-old.
retire_sketchybar() {
  local plist="$HOME/Library/LaunchAgents/com.user.sketchybar-theme.plist"
  local installed=0
  if command -v brew >/dev/null 2>&1 && brew list --formula sketchybar >/dev/null 2>&1; then installed=1; fi
  [[ -e "$plist" || -e "$HOME/.config/sketchybar" || $installed == 1 ]] || return 0

  echo "==> Removing SketchyBar..."
  launchctl bootout "gui/$(id -u)" "$plist" 2>/dev/null || true
  rm -f "$plist"
  (( installed )) && { brew services stop sketchybar >/dev/null 2>&1 || true; brew uninstall --formula sketchybar >/dev/null 2>&1 || true; }
  rm -rf "$HOME/.config/sketchybar"
  echo "  SketchyBar removed."
}

retire_finicky
retire_builtin_display
retire_sketchybar
