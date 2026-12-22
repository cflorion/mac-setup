echo "==> Checking iCloud Drive (Desktop and Documents)"
# Desktop and Documents live in iCloud Drive on every Mac (Florion, 2026-12-22:
# Mat and Gloss both had it off). Apple gives no command to turn it on: the
# switch merges the folders of this Mac with those in iCloud, and the Finder keys
# below only report its state (writing them moves nothing), so check and remind.
# The folders showing up inside iCloud Drive prove nothing: another Mac puts them there.
icloud_folders_on() {
  [[ "$(defaults read com.apple.finder FXICloudDriveDesktop 2>/dev/null)" == 1 &&
     "$(defaults read com.apple.finder FXICloudDriveDocuments 2>/dev/null)" == 1 ]]
}
if icloud_folders_on; then
  echo "   Desktop and Documents are in iCloud"
else
  type manual_step &>/dev/null || manual_step() { local l; for l in "$@"; do echo "$l"; done; }
  manual_step "iCloud: Desktop and Documents of this Mac are not in iCloud Drive" \
    "System Settings › your name › iCloud › Drive:" \
    "turn on Sync this Mac, then Desktop & Documents Folders"
fi
