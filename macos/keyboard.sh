echo "==> Configuring keyboard"
defaults write NSGlobalDomain KeyRepeat -int 2
defaults write NSGlobalDomain InitialKeyRepeat -int 15
defaults write NSGlobalDomain AppleKeyboardUIMode -int 3

echo "==> Enabling press-and-hold for accented characters (É, À, Ç…)"
defaults write -g ApplePressAndHoldEnabled -bool true

echo "==> Disabling Fn key emoji picker"
defaults write com.apple.HIToolbox AppleFnUsageType -int 0

type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
manual_step \
  "    ⚠️  Manual step: Handy → Settings → Shortcut → set to ⌃⌥⌘D" \
  "    (⌘ left/right tap → Handy dictation is already configured in Karabiner)"

manual_step \
  "    ⚠️  Manual step: Homerow → Settings → set shortcuts:" \
  "    Click → ⌃⌥⌘H   |   Scroll → ⌃⌥⌘J" \
  "    (Hyper+U → click, Hyper+J → scroll are already configured in Karabiner)"
