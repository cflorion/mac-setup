echo "==> Configuring pointer"
# Shake to locate pointer: OFF
defaults write NSGlobalDomain CGDisableCursorLocationMagnification -bool true
# Pointer size: ~1.5 (range 1.0 normal to 4.0 large)
sudo defaults write com.apple.universalaccess mouseDriverCursorSize -float 1.5

echo "==> Accessibility: increase contrast, reduce transparency"
# com.apple.universalaccess is protected: the write only works when the terminal
# has Full Disk Access, so remind only when the settings are still off.
defaults write com.apple.universalaccess increaseContrast -bool true 2>/dev/null || true
defaults write com.apple.universalaccess reduceTransparency -bool true 2>/dev/null || true
if [[ "$(defaults read com.apple.universalaccess increaseContrast 2>/dev/null)" != 1 ||
      "$(defaults read com.apple.universalaccess reduceTransparency 2>/dev/null)" != 1 ]]; then
  type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
  manual_step \
    "    ⚠️  Manual step: System Settings > Accessibility > Display" \
    "    - Increase contrast: ON" \
    "    - Reduce transparency: ON"
fi
