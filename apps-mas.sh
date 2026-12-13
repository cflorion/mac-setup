#!/usr/bin/env bash
#
# apps-mas.sh - Install the Mac App Store apps. Needs a manual sign-in to the
# App Store app first (mas cannot sign in). Already-installed apps are skipped,
# a failed install does not stop the others, and Xcode (several GB) comes last.
#
set -euo pipefail

APPS=(
  "1289583905 Pixelmator Pro"
  "361304891 Numbers"
  "1663047912 Screens 5"
  "899247664 TestFlight"
  "497799835 Xcode"
)

installed="$(mas list 2>/dev/null | awk '{print $1}')"
failed=()
for entry in "${APPS[@]}"; do
  id="${entry%% *}"
  name="${entry#* }"
  if grep -qxF "$id" <<<"$installed"; then
    echo "  $name already installed"
    continue
  fi
  echo "  Installing $name..."
  mas install "$id" || failed+=("$name")
done

if (( ${#failed[@]} )); then
  echo "  ✗ Not installed: ${failed[*]}"
  "$(dirname "$0")/manual-step.sh" "App Store: sign in (Store > Sign In), then run: make mas"
  exit 1
fi
