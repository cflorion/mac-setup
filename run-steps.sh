#!/usr/bin/env bash
#
# run-steps.sh - Run Makefile targets one after another, keep going when one
# fails, and list the failed ones at the end (exit 1 if any failed).
#
# Usage: ./run-steps.sh [--sudo] <label> <target>...
#   --sudo  ask for the password once and keep sudo alive for the whole run,
#           so pkg installers and casks late in the run do not stop to prompt.
#
set -euo pipefail

keep_sudo=false
if [[ "${1:-}" == "--sudo" ]]; then
  keep_sudo=true
  shift
fi

label="$1"
shift

if $keep_sudo; then
  sudo -v
  # Refresh the sudo timestamp until this script exits.
  ( while kill -0 "$$" 2>/dev/null; do sudo -n true 2>/dev/null; sleep 50; done ) &
  keepalive_pid=$!
  trap 'kill "$keepalive_pid" 2>/dev/null || true' EXIT
fi

failed=()
for target in "$@"; do
  echo ""
  echo "──── $label: $target"
  if ! make --no-print-directory "$target"; then
    failed+=("$target")
    echo "  ✗ $target failed, continuing"
  fi
done

echo ""
if (( ${#failed[@]} )); then
  echo "==> $label finished with failures: ${failed[*]}"
  echo "    Fix the cause, then re-run each one with: make <target>"
  exit 1
fi
echo "==> $label complete!"
