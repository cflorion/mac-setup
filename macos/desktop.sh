echo "==> Configuring menu bar"
# Auto-hide menu bar: never on the Macs that stay at home, not even over a full
# screen app; always on the travel Mac (Florion's choice, 2026-12-23).
case "$(cat "$HOME/.config/mac-setup/name" 2>/dev/null || true)" in
  old | retro | gloss)
    defaults write NSGlobalDomain _HIHideMenuBar -bool false
    defaults write NSGlobalDomain AppleMenuBarVisibleInFullscreen -bool true
    ;;
  *) defaults write NSGlobalDomain _HIHideMenuBar -bool true ;;
esac
# Tell the running apps, as System Settings does; else it waits for a new login.
osascript -l JavaScript >/dev/null 2>&1 <<'EOF' || true
ObjC.import('Foundation')
const center = $.NSDistributedNotificationCenter.defaultCenter
for (const name of ['AppleInterfaceMenuBarHidingChangedNotification', 'AppleInterfaceFullScreenMenuBarVisibilityChangedNotification']) {
  center.postNotificationNameObjectUserInfoDeliverImmediately(name, $(), $(), true)
}
EOF

# Recent documents, apps, servers: none (0)
defaults write NSGlobalDomain NSRecentDocumentsLimit -int 0
defaults write com.apple.recentitems RecentDocuments -dict MaxAmount 0
defaults write com.apple.recentitems RecentApplications -dict MaxAmount 0
defaults write com.apple.recentitems RecentServers -dict MaxAmount 0

echo "==> Setting wallpaper"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Through AppKit, not System Events: that asks for a permission, and with nobody
# to answer, its 2-minute timeout stopped every setting after this one.
osascript -l JavaScript - "$SCRIPT_DIR/wallpapers/black.png" "$SCRIPT_DIR/wallpapers/white.png" >/dev/null <<'EOF' ||
ObjC.import('AppKit')
ObjC.import('CoreGraphics')
// Black on the built-in screen, white on the others.
function run([builtIn, external]) {
  const workspace = $.NSWorkspace.sharedWorkspace
  const screens = $.NSScreen.screens
  for (let i = 0; i < screens.count; i++) {
    const screen = screens.objectAtIndex(i)
    const id = ObjC.unwrap(screen.deviceDescription.objectForKey('NSScreenNumber'))
    const image = $.NSURL.fileURLWithPath($.CGDisplayIsBuiltin(id) ? builtIn : external)
    if (!workspace.setDesktopImageURLForScreenOptionsError(image, screen, $({}), null)) {
      throw new Error('wallpaper refused on ' + ObjC.unwrap(screen.localizedName))
    }
  }
}
EOF
  "$SCRIPT_DIR/manual-step.sh" "Wallpaper not set: System Settings > Wallpaper, images in $SCRIPT_DIR/wallpapers"

echo "==> Configuring Desktop & Stage Manager"
# Show items on desktop: ON
defaults write com.apple.finder CreateDesktop -bool true
# Sort desktop items by: Snap to Grid (keep items aligned)
/usr/libexec/PlistBuddy -c "Set :DesktopViewSettings:IconViewSettings:arrangeBy grid" ~/Library/Preferences/com.apple.finder.plist 2>/dev/null || \
/usr/libexec/PlistBuddy -c "Add :DesktopViewSettings:IconViewSettings:arrangeBy string grid" ~/Library/Preferences/com.apple.finder.plist
# Show items in Stage Manager: OFF
defaults write com.apple.windowmanager AutoHide -bool false
# Click wallpaper to reveal desktop: only in Stage Manager
defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
# Stage Manager: OFF
defaults write com.apple.WindowManager GloballyEnabled -bool false
# Show recent apps in Stage Manager: OFF
defaults write com.apple.WindowManager HideDesktop -bool false
defaults write com.apple.WindowManager ShowRecentApps -bool false
# Show app windows: all at once (En une fois)
defaults write com.apple.WindowManager AppWindowGroupingBehavior -bool false
