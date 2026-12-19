#!/usr/bin/env bash
#
# vault-key.sh - Put the secrets vault's private key in Apple Passwords, its
# copy outside the Macs (`make secrets-key`, once). Apple has no command line
# for Passwords, so the key goes to the clipboard and the person pastes it.
#
set -euo pipefail
key="$HOME/.config/mac-setup/age-key.txt"
[[ -s "$key" ]] || { echo "No key at $key." >&2; exit 1; }
pbcopy <"$key"
open -a Passwords
cat <<'MSG'
==> The vault key is in the clipboard.
    In Passwords: + (new password), title "mac-secrets age key",
    paste it in Notes (not in the password field), then save.
MSG
read -r -p "Saved in Passwords? [y/N] " answer
printf '' | pbcopy
if [[ "$answer" =~ ^[YyOo] ]]; then
  date '+%F' >"$HOME/.config/mac-setup/age-key-in-passwords"
  echo "  Noted. make leave will count Passwords as the key's copy."
fi
