#!/usr/bin/env bash
#
# bootstrap.sh - First-time setup for a new Mac.
# Can be run standalone via:
#   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/cflorion/mac-setup/main/bootstrap.sh)"
#
# Set MAC_NAME=retro|gloss|mat to skip the name question (retro is the M1 Max,
# role desktop; the others are laptops). MAC_ROLE=desktop|laptop overrides the role.
# For ongoing updates, use: make sync
#
set -euo pipefail

REPO_URL="https://github.com/cflorion/mac-setup.git"
REPO_DIR="$HOME/code/mac-setup"
ROLE_FILE="$HOME/.config/mac-setup/role"
NAME_FILE="$HOME/.config/mac-setup/name"

echo "==> Checking sudo access"
sudo -v

# Optional: uncomment to run macOS software updates
# echo "==> Updating macOS"
# sudo softwareupdate --install --all || true

echo "==> This Mac's name"
name="${MAC_NAME:-$(cat "$NAME_FILE" 2>/dev/null || true)}"
# Its name until 2026-12-21.
if [[ "$name" == glossy ]]; then name=gloss; fi
while [[ "$name" != old && "$name" != retro && "$name" != gloss && "$name" != mat ]]; do
  read -r -p "   retro (M1 Max at home), gloss (glossy screen) or mat (nano-texture screen)? " name
done
role="${MAC_ROLE:-}"
if [[ "$role" != desktop && "$role" != laptop ]]; then
  [[ "$name" == old || "$name" == retro ]] && role=desktop || role=laptop
fi
mkdir -p "$(dirname "$ROLE_FILE")"
echo "$name" > "$NAME_FILE"
echo "$role" > "$ROLE_FILE"
echo "   mac-$name ($role)"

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

./manual-step.sh "Sign in to GitHub: gh auth login" \
  "Vault key: in Passwords, copy the note of \"mac-secrets age key\", then run: pbpaste > ~/.config/mac-setup/age-key.txt && chmod 600 ~/.config/mac-setup/age-key.txt" \
  "Then fetch projects, agent memory and secrets: cd ~/code/mac-setup && make sync" \
  "Log out and back in: some settings only apply then"
# The home Macs reach each other over ssh; the key comes from the vault.
if [[ "$name" != mat ]]; then
  ./manual-step.sh "So the other home Mac can reach this one: System Settings > General > Sharing > Remote Login, then: ssh-keygen -y -f ~/.ssh/id_ed25519 >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
fi
echo ""
echo "==> Done."
./manual-step.sh --show
