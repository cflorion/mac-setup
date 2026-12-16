echo "==> Configuring crash reporter"
# No "quit unexpectedly" dialog. Almost every crash on these Macs comes from
# iOS Simulator devices that CI jobs create, boot and delete all day (mac-old
# runs the runners): their PosterBoard, MobileCal, AegirPoster… crash on boot
# or shutdown, and each one left a modal dialog that piled up while the Mac sat
# unattended (2026-12-16: ~660 of ~690 reports in a week were simulator ones).
# Reports are still written to ~/Library/Logs/DiagnosticReports and shown in
# Console.app; only the dialog goes. Undocumented key: back to the dialog with
#   defaults write com.apple.CrashReporter DialogType -string crashreport
defaults write com.apple.CrashReporter DialogType -string none
