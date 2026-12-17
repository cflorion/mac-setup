#!/usr/bin/env bash
# Turns the built-in screen off/on while an external screen is plugged in
# (display/builtin-display.swift): builtin-display off | on | toggle | status.
# Shelved 2026-12-17 (kernel panic on Glossy, see retired.sh): not installed. The Swift source is compiled once into a cached
# binary, rebuilt when the source changes.
set -euo pipefail

src="$(cd "$(dirname "$(readlink -f "$0")")" && pwd -P)/builtin-display.swift"
bin="$HOME/.local/share/mac-setup/builtin-display"

if [[ ! -x "$bin" || "$src" -nt "$bin" ]]; then
  mkdir -p "$(dirname "$bin")"
  tmp="$(mktemp "$bin.XXXXXX")"
  /usr/bin/swiftc -O -o "$tmp" "$src"
  mv -f "$tmp" "$bin"
fi
exec "$bin" "$@"
