#!/bin/bash
# Load the Claude mods kept in claude-mods/ (e.g. noir-pur, the pure black
# Claude Desktop theme) in every Claude session on this Mac: their folders are
# named in CLAUDE_CODE_PLUGIN_DIRS, in the env block of ~/.claude/settings.json,
# which Claude Code and the desktop app read at session start.
# Merged with jq, not symlinked: Claude writes its own keys to that file.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
MODS_DIR="$REPO_DIR/claude-mods"
SETTINGS="$HOME/.claude/settings.json"

echo "==> Registering Claude mods..."

mods=""
for manifest in "$MODS_DIR"/*/.claude-plugin/plugin.json; do
    [ -f "$manifest" ] || continue
    dir="$(dirname "$(dirname "$manifest")")"
    mods="${mods:+$mods:}$dir"
    echo "  $(basename "$dir")"
done

mkdir -p "$(dirname "$SETTINGS")"
[ -s "$SETTINGS" ] || echo '{}' > "$SETTINGS"

# Keep folders added by hand, replace the ones under claude-mods/.
tmp="$(mktemp)"
jq --arg mods "$mods" --arg prefix "$MODS_DIR/" '
    ((.env.CLAUDE_CODE_PLUGIN_DIRS // "") | split(":")
        | map(select(. != "" and (startswith($prefix) | not)))) as $others
    | ($others + ($mods | split(":") | map(select(. != ""))) | join(":")) as $dirs
    | if $dirs == "" then del(.env.CLAUDE_CODE_PLUGIN_DIRS) else .env.CLAUDE_CODE_PLUGIN_DIRS = $dirs end
' "$SETTINGS" > "$tmp"
if cmp -s "$tmp" "$SETTINGS"; then
    /bin/rm -f "$tmp"
    echo "  Already registered."
else
    mv "$tmp" "$SETTINGS"
    echo "  Updated $SETTINGS (new Claude sessions load them)."
fi
