#!/usr/bin/env bash
#
# apps-mas.sh - Install the Mac App Store apps. Needs a manual sign-in to the
# App Store app first (mas cannot sign in). Already-installed apps are skipped,
# a failed install does not stop the others, and Xcode (several GB) comes last.
# mas 7 asks for the sudo password itself, so run it from a terminal.
#
#   apps-mas.sh           install what is missing (make mas)
#   apps-mas.sh --check   only say what is missing: the last step of make install,
#                         because on a new Mac the App Store asked for the
#                         password again and again and the install never ended
#                         (mac-gloss, 2026-12-21). Reported cure: Free Downloads
#                         set to Never Require (mas issue 1253), not tried here yet.
#
set -euo pipefail

APPS=(
  "361304891 Numbers"
  "1663047912 Screens 5"
  "899247664 TestFlight"
  "497799835 Xcode"
)

installed="$(mas list 2>/dev/null | awk '{print $1}')"

if [[ "${1:-}" == --check ]]; then
  missing=()
  for entry in "${APPS[@]}"; do
    # mas list relies on Spotlight, which is not ready on a new Mac.
    grep -qxF "${entry%% *}" <<<"$installed" || compgen -G "/Applications/${entry#* }*.app" >/dev/null || missing+=("${entry#* }")
  done
  if (( ${#missing[@]} )); then
    list="$(printf '%s, ' "${missing[@]}")"
    "$(dirname "$0")/manual-step.sh" "App Store apps missing: ${list%, }. Sign in to the App Store, set System Settings > your name > Media & Purchases > Free Downloads to Never Require, then run: cd ~/code/mac-setup && make mas" \
      "If the App Store keeps asking for the password: Cancel, Control-C, and get them in the App Store app"
  else
    echo "  App Store apps: all there"
  fi
  # Builds fail until Xcode was opened once (licence, components).
  xcode=/Applications/Xcode.app/Contents/Developer
  if [[ -d "$xcode" ]] && ! DEVELOPER_DIR="$xcode" xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    "$(dirname "$0")/manual-step.sh" "Open Xcode once: accept the licence and install the iOS component"
  fi
  exit 0
fi

failed=()
for entry in "${APPS[@]}"; do
  id="${entry%% *}"
  name="${entry#* }"
  if grep -qxF "$id" <<<"$installed"; then
    echo "  $name already installed"
    continue
  fi
  echo "  Installing $name..."
  # mas 7: `install` only re-downloads an app this Apple ID already got;
  # `get` obtains a free app never got before (e.g. Screens 5).
  mas install "$id" 2>/dev/null || mas get "$id" || failed+=("$name")
done

if (( ${#failed[@]} )); then
  echo "  ✗ Not installed: ${failed[*]}"
  "$(dirname "$0")/manual-step.sh" "App Store: sign in (Store > Sign In), then run: make mas"
  exit 1
fi
