echo "==> Configuring keyboard"
defaults write NSGlobalDomain KeyRepeat -int 2
defaults write NSGlobalDomain InitialKeyRepeat -int 15
defaults write NSGlobalDomain AppleKeyboardUIMode -int 3

echo "==> Enabling press-and-hold for accented characters (É, À, Ç…)"
defaults write -g ApplePressAndHoldEnabled -bool true

echo "==> Disabling Fn key emoji picker"
defaults write com.apple.HIToolbox AppleFnUsageType -int 0

echo "==> Disabling input source switching shortcuts (⌃Space / ⌃⌥Space)"
# Symbolic hotkeys 60 (previous input source) and 61 (next source in menu):
# they clash with Raycast/skhd chords. activateSettings applies them without a logout.
for hk in "60 262144" "61 786432"; do
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "${hk% *}" \
    "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>${hk#* }</integer></array><key>type</key><string>standard</string></dict></dict>"
done
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null || true

type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
# Homerow shortcuts: Click ⌃⌥⌘H, Scroll ⌃⌥⌘J (Karabiner maps Hyper+U / Hyper+J
# onto them). Stored as KeyboardShortcuts JSON: carbon key 4 = H, 38 = J,
# modifiers 6400 = ⌃ 4096 + ⌥ 2048 + ⌘ 256. Written only while Homerow is quit
# (it would overwrite them on exit); reminded only when they differ.
homerow_shortcut() { printf '{"carbonKeyCode":%s,"carbonModifiers":6400,"mouseButtonNumbers":[],"modifierKeyCodes":[]}' "$1"; }
homerow_click="$(homerow_shortcut 4)"
homerow_scroll="$(homerow_shortcut 38)"
if [[ "$(defaults read com.superultra.Homerow KeyboardShortcuts_clickMode 2>/dev/null)" != "$homerow_click" ||
      "$(defaults read com.superultra.Homerow KeyboardShortcuts_scrollMode 2>/dev/null)" != "$homerow_scroll" ]]; then
  if pgrep -xq Homerow; then
    manual_step \
      "    ⚠️  Manual step: Homerow → Settings → set shortcuts (or quit Homerow and re-run make macos):" \
      "    Click → ⌃⌥⌘H   |   Scroll → ⌃⌥⌘J"
  else
    echo "==> Setting Homerow shortcuts (Click ⌃⌥⌘H, Scroll ⌃⌥⌘J)"
    defaults write com.superultra.Homerow KeyboardShortcuts_clickMode -string "$homerow_click"
    defaults write com.superultra.Homerow KeyboardShortcuts_scrollMode -string "$homerow_scroll"
  fi
fi
