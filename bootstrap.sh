#!/usr/bin/env bash
#
# bootstrap.sh - First-time setup for a new Mac.
# Can be run standalone via:
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/cflorion/mac-setup/main/bootstrap.sh)"
#
# Set MAC_ROLE=desktop or MAC_ROLE=laptop to skip the role question.
# For ongoing updates, use: make sync
#
set -euo pipefail

REPO_URL="https://github.com/cflorion/mac-setup.git"
REPO_DIR="$HOME/code/mac-setup"
ROLE_FILE="$HOME/.config/mac-setup/role"

echo "==> Checking sudo access"
sudo -v

# Optional: uncomment to run macOS software updates
# echo "==> Updating macOS"
# sudo softwareupdate --install --all || true

echo "==> This Mac's role"
role="${MAC_ROLE:-$(cat "$ROLE_FILE" 2>/dev/null || true)}"
while [[ "$role" != desktop && "$role" != laptop ]]; do
  read -r -p "   desktop (home Mac: Somneo sync, daily trackers) or laptop? [laptop] " role
  role="${role:-laptop}"
done
mkdir -p "$(dirname "$ROLE_FILE")"
echo "$role" > "$ROLE_FILE"
echo "   $role"

echo "==> Installing Command Line Tools if missing"
if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install || true
  echo "   Confirm the installation in the dialog; waiting for it to finish..."
  until xcode-select -p >/dev/null 2>&1; do sleep 10; done
fi

echo "==> Installing Homebrew if missing"
if ! command -v brew >/dev/null 2>&1 && [[ ! -x /opt/homebrew/bin/brew ]]; then
  NONINTERACTIVE=1 /bin/bash -c \
    "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi

echo "==> Loading Homebrew into the shell"
if [[ -x /opt/homebrew/bin/brew ]]; then
  eval "$(/opt/homebrew/bin/brew shellenv)"
elif [[ -x /usr/local/bin/brew ]]; then
  eval "$(/usr/local/bin/brew shellenv)"
fi

echo "==> Creating code workspace"
mkdir -p "$HOME/code"

# Clone the repo if not already present (e.g. running via curl one-liner)
if [ ! -d "$REPO_DIR" ]; then
  echo "==> Cloning mac-setup repo..."
  git clone "$REPO_URL" "$REPO_DIR"
fi

cd "$REPO_DIR"

echo "==> Running full install via Makefile"
# Keep going after a failed step: run-steps.sh lists failures at the end.
# One list of manual steps for the whole bootstrap, shown last (manual-step.sh).
MAC_SETUP_MANUAL_STEPS="$(mktemp)"
export MAC_SETUP_MANUAL_STEPS
make install || true

./manual-step.sh "Restore secrets: AirDrop the mac-secrets DMG here, then run: cd ~/code/mac-setup && make secrets-import" \
  "Log out and back in: some settings only apply then"
echo ""
echo "==> Done."
./manual-step.sh --show
