#!/usr/bin/env bash
set -euo pipefail

# -----------------------------------------------------------------------------
# Disable Spotlight keyboard shortcuts (free Cmd+Space for Raycast)
# -----------------------------------------------------------------------------

echo "==> Disabling Spotlight keyboard shortcuts"

HOTKEYS_PLIST="$HOME/Library/Preferences/com.apple.symbolichotkeys.plist"

# Spotlight Search (Cmd+Space) — ID 64
/usr/libexec/PlistBuddy -c "Set ':AppleSymbolicHotKeys:64:enabled' false" "$HOTKEYS_PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add ':AppleSymbolicHotKeys:64:enabled' bool false" "$HOTKEYS_PLIST"

# Spotlight Finder Search (Cmd+Alt+Space) — ID 65
/usr/libexec/PlistBuddy -c "Set ':AppleSymbolicHotKeys:65:enabled' false" "$HOTKEYS_PLIST" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add ':AppleSymbolicHotKeys:65:enabled' bool false" "$HOTKEYS_PLIST"

# Apply changes immediately
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null \
  || killall SystemUIServer || true

# -----------------------------------------------------------------------------
# Raycast is kept to the bare minimum: the launcher (Cmd+Space), its built-in
# Clipboard History, Emoji & Symbols and Search Menu Items, and the GitHub
# extension. Every hotkey lives in dotfiles/skhd/skhdrc (raycast:// deeplinks),
# so no Raycast settings export is needed (it is encrypted, unreadable in git).
# -----------------------------------------------------------------------------

echo "==> Opening the GitHub extension for installation (confirm in Raycast)..."
open "https://raycast.com/raycast/github"

"$(dirname "$0")/manual-step.sh" \
  "Raycast: set its hotkey to Cmd+Space (Settings > General), sign in to the GitHub extension" \
  "Raycast: the first time each skhd shortcut opens a Raycast command, answer 'Always Run Command'" \
  "(⌃⌥⌘= clipboard, ⌃⌥⌘: emoji, ⌃⌥⌘, menu items, Meh+P/I/N GitHub; see dotfiles/skhd/skhdrc)"
