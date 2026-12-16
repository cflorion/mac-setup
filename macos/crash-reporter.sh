echo "==> Configuring crash reporter"
# No "quit unexpectedly" dialog on mac-old only. Almost every crash there comes
# from iOS Simulator devices that CI jobs create, boot and delete all day
# (mac-old runs the runners): their PosterBoard, MobileCal, AegirPoster… crash
# on boot or shutdown, and each one left a modal dialog that piled up while the
# Mac sat unattended (2026-12-16: ~660 of ~690 reports in a week were simulator
# ones). Reports are still written to ~/Library/Logs/DiagnosticReports and
# shown in Console.app; only the dialog goes. The other Macs keep the dialog,
# to see and report an app's crash (Florion's choice, 2026-12-16).
# Undocumented key; deleting it restores the default dialog.
if [ "$(cat "$HOME/.config/mac-setup/name" 2>/dev/null)" = "old" ]; then
  defaults write com.apple.CrashReporter DialogType -string none
else
  defaults delete com.apple.CrashReporter DialogType 2>/dev/null || true
fi
