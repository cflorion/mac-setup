echo "==> Configuring crash reporter"
# Every Mac keeps the default "quit unexpectedly" dialog, so a real app's crash
# is seen. On mac-old the dialogs of iOS Simulator processes (CI jobs boot
# simulators all day; PosterBoard, SpringBoard… crash on boot or shutdown) are
# closed by the SimCrashDismiss agent instead (`make sim-crash-dismiss`,
# Florion's choice, 2026-12-16). This removes the earlier DialogType none,
# which hid every app's dialog.
defaults delete com.apple.CrashReporter DialogType 2>/dev/null || true
