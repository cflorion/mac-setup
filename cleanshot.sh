#!/usr/bin/env bash
#
# cleanshot.sh - CleanShot X: a screenshot goes straight to the clipboard, ready
# to paste to an AI agent, and no overlay shows. To annotate one afterwards,
# Hyper+X opens the capture history (dotfiles/skhd/skhdrc).
#
set -euo pipefail

DOMAIN="pl.maketheweb.cleanshotx"
# What CleanShot does after a screenshot, a list of numbers read in its 5.0.5
# binary (undocumented): 0 overlay (the default), 1 copy, 2 save, 3 annotate,
# 4 upload and copy the link, 5 video editor, 6 pin. Recordings have their own
# key, afterVideoActions, left alone.
KEY="afterScreenshotActions"
COPY=1

echo "==> CleanShot X: screenshots straight to the clipboard..."

if [[ ! -d "/Applications/CleanShot X.app" ]]; then
  echo "  CleanShot X is not installed, skipped"
  exit 0
fi

current="$(defaults read "$DOMAIN" "$KEY" 2>/dev/null | tr -d '() \n' || true)"
if [[ "$current" == "$COPY" ]]; then
  echo "  Already set"
  exit 0
fi

# CleanShot reads its settings when it starts, and could write its own back.
running() { pgrep -x "CleanShot X" >/dev/null; }
was_running=false
if running; then
  was_running=true
  osascript -e "tell application id \"$DOMAIN\" to quit" >/dev/null 2>&1 || true
  for _ in {1..10}; do running || break; sleep 0.5; done
  if running; then
    echo "  CleanShot X did not quit (a recording in progress?): run 'make cleanshot' again later"
    exit 0
  fi
fi

defaults write "$DOMAIN" "$KEY" -array -int "$COPY"
if "$was_running"; then open -g -b "$DOMAIN"; fi
echo "  Done (Hyper+X opens the capture history)"
