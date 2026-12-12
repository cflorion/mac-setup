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
# Florion does not use them. activateSettings applies the change without a logout.
for hk in "60 262144" "61 786432"; do
  defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "${hk% *}" \
    "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>32</integer><integer>49</integer><integer>${hk#* }</integer></array><key>type</key><string>standard</string></dict></dict>"
done
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u 2>/dev/null || true

type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
# Homerow shortcuts: Click ⌃⌥⌘H, Scroll ⌃⌥⌘J (Karabiner maps Hyper+U / Hyper+J
# onto them). Stored as KeyboardShortcuts JSON: carbon key 4 = H, 38 = J,
# modifiers 6400 = ⌃ 4096 + ⌥ 2048 + ⌘ 256. Homerow would overwrite them on exit,
# so a running Homerow is quit first and reopened after the write.
homerow_shortcut() { printf '{"carbonKeyCode":%s,"carbonModifiers":6400,"mouseButtonNumbers":[],"modifierKeyCodes":[]}' "$1"; }
homerow_click="$(homerow_shortcut 4)"
homerow_scroll="$(homerow_shortcut 38)"
if [[ -d /Applications/Homerow.app ]] &&
   [[ "$(defaults read com.superultra.Homerow KeyboardShortcuts_clickMode 2>/dev/null)" != "$homerow_click" ||
      "$(defaults read com.superultra.Homerow KeyboardShortcuts_scrollMode 2>/dev/null)" != "$homerow_scroll" ]]; then
  echo "==> Setting Homerow shortcuts (Click ⌃⌥⌘H, Scroll ⌃⌥⌘J)"
  homerow_was_running=false
  if pgrep -xq Homerow; then
    homerow_was_running=true
    osascript -e 'quit app "Homerow"' >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Homerow || break; sleep 0.5; done
  fi
  defaults write com.superultra.Homerow KeyboardShortcuts_clickMode -string "$homerow_click"
  defaults write com.superultra.Homerow KeyboardShortcuts_scrollMode -string "$homerow_scroll"
  if $homerow_was_running; then open -g -a Homerow; fi
fi
