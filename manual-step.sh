#!/usr/bin/env bash
#
# manual-step.sh - Steps only a person can do, collected and shown once at the end.
#
#   ./manual-step.sh "First line" ["detail line"...]   record one step
#   ./manual-step.sh --show                            print the list, then empty it
#
# run-steps.sh (make install / update / sync) and bootstrap.sh export
# MAC_SETUP_MANUAL_STEPS, a temp file, so every step of the run adds to one list
# printed after everything else, with duplicates removed. A target run on its
# own (e.g. `make raycast`) has no list, so its steps are printed right away.
#
set -euo pipefail

list="${MAC_SETUP_MANUAL_STEPS:-}"

if [[ "${1:-}" == "--show" ]]; then
  [[ -n "$list" && -s "$list" ]] || exit 0
  echo ""
  echo "════════════════════════════════════════════"
  echo "  ⚠️  To do by hand:"
  echo "════════════════════════════════════════════"
  # One step per blank-line-separated block; the same block twice is shown once.
  awk 'BEGIN { RS = ""; ORS = "\n" } !seen[$0]++ { print; print "" }' "$list"
  : > "$list"
  exit 0
fi

(( $# )) || exit 0
first="$1"
shift
if [[ -n "$list" ]]; then
  {
    echo "  • $first"
    for line in "$@"; do echo "    $line"; done
    echo ""
  } >> "$list"
else
  echo "  ⚠️  $first"
  for line in "$@"; do echo "     $line"; done
fi
