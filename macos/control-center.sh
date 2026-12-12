echo "==> Configuring Control Center"
# Wi-Fi: show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible WiFi" -bool true

# Bluetooth: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible Bluetooth" -bool false

# AirDrop: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible AirDrop" -bool false

# Focus/Concentration: never show in menu bar, even while a Focus is on
# (8 = hidden, as for every other module set to "Don't show")
defaults write com.apple.controlcenter "NSStatusItem Visible FocusModes" -bool false
defaults -currentHost write com.apple.controlcenter FocusModes -int 8

# Fast User Switching: not in menu bar (stays in Control Center)
defaults -currentHost write com.apple.controlcenter UserSwitcher -int 8

# Stage Manager: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible StageManager" -bool false

# Screen Mirroring: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible ScreenMirroring" -bool false

# Display/Brightness: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible Display" -bool false

# Sound: show when active
defaults write com.apple.controlcenter "NSStatusItem Visible Sound" -bool true
defaults -currentHost write com.apple.controlcenter Sound 2

# Now Playing: do not show in menu bar
defaults write com.apple.controlcenter "NSStatusItem Visible NowPlaying" -bool false

# Accessibility Shortcuts: hide from menu bar and control center
defaults -currentHost write com.apple.controlcenter AccessibilityShortcuts 0

# Keyboard Brightness: hide from menu bar and control center
defaults -currentHost write com.apple.controlcenter KeyboardBrightness 0

# Spotlight: do not show in menu bar
defaults -currentHost write com.apple.Spotlight MenuItemHidden -bool true

# Siri: do not show in menu bar
defaults write com.apple.Siri StatusMenuVisible -bool false
defaults write com.apple.Siri UserHasDeclinedEnable -bool true

# Time Machine: do not show in menu bar
defaults write com.apple.TimeMachine ShowStatusItem -bool false

# Weather: do not show in menu bar. On macOS 26 the icon is the Control Center
# module "Weather" (System Settings > Menu Bar) drawn by the com.apple.weather.menu
# extra; com.apple.weather menuBarIconEnabled alone does not remove it.
defaults -currentHost write com.apple.controlcenter Weather -int 8
defaults write com.apple.weather.menu "NSStatusItem Visible Item-0" -bool false 2>/dev/null || true
defaults write com.apple.weather menuBarIconEnabled -bool false 2>/dev/null || true
killall com.apple.weather.menu 2>/dev/null || true

# Passwords: do not show in menu bar (Passwords > Settings > Show in menu bar)
defaults write com.apple.Passwords EnableMenuBarExtra -bool false 2>/dev/null || true
killall com.apple.Passwords.MenuBarExtra 2>/dev/null || true

# Battery: show in menu bar, not in control center, show percentage, show energy mode when active
defaults write com.apple.controlcenter "NSStatusItem Visible Battery" -bool true
defaults -currentHost write com.apple.controlcenter Battery 1
defaults write com.apple.menuextra.battery ShowPercent -bool true
defaults write com.apple.menuextra.battery ShowTime -bool false
defaults write com.apple.menuextra.battery PowerModeShowOnlyOnBattery -bool true

# Clock: show day of week and date (compact form) next to the time
defaults write com.apple.menuextra.clock ShowDate -int 1
defaults write com.apple.menuextra.clock ShowDayOfWeek -bool true

# Menu bar modules are read by ControlCenter at launch: restart it (it relaunches itself)
killall ControlCenter 2>/dev/null || true
