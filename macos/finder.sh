echo "==> Configuring Finder"
# Hidden files stay hidden (Florion, 2026-12-24); Cmd+Shift+. shows them in a Finder window
defaults write com.apple.finder AppleShowAllFiles -bool false
defaults write NSGlobalDomain AppleShowAllExtensions -bool true
defaults write com.apple.finder ShowPathbar -bool true
defaults write com.apple.finder ShowRecentTags -bool false
