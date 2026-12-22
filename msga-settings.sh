#!/bin/bash
# Merge the tracked msga preferences (dotfiles/msga/settings.json: the e-ink
# custom theme, font size, animations) into msga's live settings.json.
# Merged, not symlinked: msga rewrites the whole file (window geometry, recent
# emoji, ...) on every save. Secrets live in the Keychain, never in this file.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$REPO_DIR/dotfiles/msga/settings.json"
DEST_DIR="$HOME/Library/Application Support/msga/MSGA"
DEST="$DEST_DIR/settings.json"

echo "==> Applying msga settings..."

# msga writes its settings back on quit, which would undo the merge.
if pgrep -qf "/msga.app/Contents/MacOS/"; then
    echo "  msga is running: skipped. Quit it (Cmd+Q) and run 'make msga' again."
    exit 0
fi

mkdir -p "$DEST_DIR"
if [ -f "$DEST" ]; then
    tmp="$(mktemp)"
    jq -s '.[0] * .[1]' "$DEST" "$SRC" > "$tmp"
    mv "$tmp" "$DEST"
else
    cp "$SRC" "$DEST"
fi
chmod 600 "$DEST"
echo "  msga settings applied (custom e-ink theme, large font, no emoji animation)."
# macOS sets bit 0x40 of the quarantine mark once the person has allowed the app.
mark="$(xattr -p com.apple.quarantine /Applications/msga.app 2>/dev/null | cut -d';' -f1 || true)"
if [[ -n "$mark" ]] && (( (16#$mark & 16#40) == 0 )); then
    "$REPO_DIR/manual-step.sh" "msga is not notarized: on its first launch, allow it in System Settings > Privacy & Security > Open Anyway"
fi
