echo "==> Configuring Dock"
defaults write com.apple.dock magnification -bool false
defaults write com.apple.dock mineffect -string "genie"
defaults write com.apple.dock dblclickbehavior -string "Zoom"
defaults write com.apple.dock minimize-to-application -bool false
# mac-old, later mac-retro (the home Mac, on a fixed screen) keeps a smaller Dock always shown, on the left;
# the laptops hide it to save screen space (Florion's choice, 2026-12-16).
mac_name="$(cat "$HOME/.config/mac-setup/name" 2>/dev/null)"
if [ "$mac_name" = "old" ] || [ "$mac_name" = "retro" ]; then
  defaults write com.apple.dock tilesize -int 36
  defaults write com.apple.dock autohide -bool false
  defaults write com.apple.dock orientation -string "left"
else
  defaults write com.apple.dock tilesize -int 64
  defaults write com.apple.dock autohide -bool true
  defaults write com.apple.dock orientation -string "bottom"
fi
defaults write com.apple.dock launchanim -bool false
defaults write com.apple.dock show-process-indicators -bool false
defaults write com.apple.dock show-recents -bool false

echo "==> Configuring hot corners"
defaults write com.apple.dock wvous-tl-corner -int 1
defaults write com.apple.dock wvous-tr-corner -int 4
defaults write com.apple.dock wvous-bl-corner -int 1
defaults write com.apple.dock wvous-br-corner -int 1
defaults write com.apple.dock wvous-tl-modifier -int 0
defaults write com.apple.dock wvous-tr-modifier -int 0
defaults write com.apple.dock wvous-bl-modifier -int 0
defaults write com.apple.dock wvous-br-modifier -int 0

echo "==> Rebuilding Dock"
if command -v dockutil >/dev/null 2>&1; then
  dockutil --no-restart --remove all
  # Downloads is the folder of iCloud Drive, the one Safari saves to (safari.sh),
  # not the one of this Mac (Florion, 2026-12-22). Until iCloud has brought it
  # here, the local one stands in; the next run replaces it.
  dock_downloads="$HOME/Library/Mobile Documents/com~apple~CloudDocs/Downloads"
  if [ ! -d "$dock_downloads" ]; then
    echo "    Downloads folder not found in iCloud, using the local one for now"
    dock_downloads="$HOME/Downloads"
  fi
  dockutil --no-restart --add "$dock_downloads" --view grid --display stack
  NOTES_DE_FRAIS="$HOME/Library/Mobile Documents/com~apple~CloudDocs/Documents/Notes de frais"
  if [ -d "$NOTES_DE_FRAIS" ]; then
    dockutil --no-restart --add "$NOTES_DE_FRAIS" --view grid --display stack
  else
    echo "    Notes de frais folder not found in iCloud, skipping that Dock item"
  fi
else
  echo "dockutil not installed, skipping Dock configuration"
fi
