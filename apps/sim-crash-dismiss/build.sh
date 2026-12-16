#!/usr/bin/env bash
# Build SimCrashDismiss.app from SimCrashDismiss.swift into ~/Applications.
# Rebuilt only when the source or Info.plist changed: each new build has a new
# ad-hoc signature, which makes macOS ask for Accessibility again.
set -euo pipefail

cd "$(dirname "$0")"
DEST="$HOME/Applications/SimCrashDismiss.app"
BIN="$DEST/Contents/MacOS/SimCrashDismiss"

if [[ -x "$BIN" && "$BIN" -nt SimCrashDismiss.swift && "$BIN" -nt Info.plist ]]; then
  echo "  SimCrashDismiss up to date"
  exit 0
fi
APP="build/SimCrashDismiss.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
swiftc -O -framework AppKit -framework ApplicationServices -o "$APP/Contents/MacOS/SimCrashDismiss" SimCrashDismiss.swift
codesign --force --sign - "$APP"
mkdir -p "$HOME/Applications"
pkill -x SimCrashDismiss 2>/dev/null || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
rm -rf build
echo "  Installed $DEST"
