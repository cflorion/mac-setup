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

# The two MAC_SETUP_* overrides are for the test VM (tests/vm/install-vm.sh).
REPO_URL="${MAC_SETUP_REPO_URL:-https://github.com/cflorion/mac-setup.git}"
REPO_DIR="$HOME/code/mac-setup"
ROLE_FILE="$HOME/.config/mac-setup/role"
NAME_FILE="$HOME/.config/mac-setup/name"
KEY_FILE="$HOME/.config/mac-setup/age-key.txt"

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
  # softwareupdate only lists them while this file exists (Homebrew's installer
  # does the same). The dialog is the fallback.
  clt_flag=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  touch "$clt_flag"
  clt="$(softwareupdate -l 2>/dev/null | sed -n 's/^\* Label: \(Command Line Tools.*\)$/\1/p' | sort -V | tail -n 1 || true)"
  if [[ -n "$clt" ]]; then
    echo "   $clt"
    sudo softwareupdate -i "$clt" || true
  fi
  rm -f "$clt_flag"
fi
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

if [[ -n "${MAC_SETUP_TEST_BIN:-}" ]]; then export PATH="$MAC_SETUP_TEST_BIN:$PATH"; fi

echo "==> Creating code workspace"
mkdir -p "$HOME/code"

# Clone the repo if not already present (e.g. running via curl one-liner)
if [ ! -d "$REPO_DIR" ]; then
  echo "==> Cloning mac-setup repo..."
  git clone "$REPO_URL" "$REPO_DIR"
fi

cd "$REPO_DIR"

# GitHub and the vault key come first, so that this one run also brings the
# projects, the secrets and the agent memory (on mac-gloss, 2026-12-21, they came
# last, and the list of manual steps was long and confusing). Both can be
# skipped: the steps left are then listed at the end.
github() { gh auth status -h github.com >/dev/null 2>&1; }
has_key() { grep -q '^AGE-SECRET-KEY-' "$KEY_FILE" 2>/dev/null; }

if [[ -t 0 ]] && ! github; then
  echo "==> Signing in to GitHub (a code to paste in the page that opens)"
  command -v gh >/dev/null 2>&1 || brew install --quiet gh
  gh auth login -h github.com -p https -w -s admin:org || true
fi
if [[ -t 0 ]] && ! has_key; then
  echo "==> The key of the secrets vault"
  while ! has_key; do
    read -r -p "   Copy the content of \"mac-secrets age key\", then press Return (or type skip): " answer
    [[ "$answer" == skip ]] && break
    if pbpaste | grep -q '^AGE-SECRET-KEY-'; then
      (umask 077 && pbpaste > "$KEY_FILE")
      echo "   Saved"
    else
      echo "   This is not the key: nothing saved"
    fi
  done
fi

echo "==> Running full install via Makefile"
# Keep going after a failed step: run-steps.sh lists failures at the end.
# One list of manual steps for the whole bootstrap, shown last (manual-step.sh).
MAC_SETUP_MANUAL_STEPS="$(mktemp)"
export MAC_SETUP_MANUAL_STEPS
make install || true

if ! github || ! has_key; then
  steps=()
  github || steps+=("gh auth login -h github.com -p https -w -s admin:org")
  has_key || steps+=("Copy the content of \"mac-secrets age key\", then: pbpaste > ~/.config/mac-setup/age-key.txt && chmod 600 ~/.config/mac-setup/age-key.txt")
  ./manual-step.sh "DO THIS FIRST, it brings the projects, the secrets and the agent memory:" \
    "${steps[@]}" "cd ~/code/mac-setup && make sync"
fi
./manual-step.sh "Last, log out and back in: some settings only apply then"
# The home Macs reach each other over ssh; the key comes from the vault.
if [[ "$name" != mat ]]; then
  ./manual-step.sh "So the other home Mac can reach this one: System Settings > General > Sharing > Remote Login, then: ssh-keygen -y -f ~/.ssh/id_ed25519 >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys"
fi
echo ""
echo "==> Done."
./manual-step.sh --show
