#!/usr/bin/env bash
#
# secrets-import.sh - Restore the secrets packed by secrets-export.sh.
# Usage: ./secrets-import.sh [path/to/mac-secrets-YYYY-MM-DD.dmg]
#        (default: the newest mac-secrets-*.dmg in ~/Downloads or ~/Desktop)
#
# Existing files are never overwritten. Secrets of a ~/code repo that is not
# cloned yet are skipped: clone it, then run this again (it is idempotent).
#
set -euo pipefail

DMG="${1:-}"
if [[ -z "$DMG" ]]; then
  DMG="$(/bin/ls -t "$HOME"/Downloads/mac-secrets-*.dmg "$HOME"/Desktop/mac-secrets-*.dmg 2>/dev/null | head -1 || true)"
fi
if [[ -n "$DMG" && ! -e "$DMG" ]]; then
  echo "==> $DMG does not exist on this Mac (AirDrop it here first)." >&2
  exit 1
fi
if [[ -z "$DMG" ]]; then
  echo "==> No mac-secrets-*.dmg found in ~/Downloads or ~/Desktop. Pass its path: make secrets-import DMG=/path/to.dmg" >&2
  exit 1
fi

mnt="$(mktemp -d)"
cleanup() {
  hdiutil detach -quiet "$mnt" 2>/dev/null || true
  rmdir "$mnt" 2>/dev/null || true
}
trap cleanup EXIT

echo "==> Opening $DMG (enter the image password)"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mnt" "$DMG"

src="$mnt/home"
restored=0
kept=0
pending_repos=()

while IFS= read -r -d '' file; do
  rel="${file#"$src"/}"
  if [[ "$rel" == code/*/* ]]; then
    repo="${rel#code/}"
    repo="${repo%%/*}"
    if [[ ! -d "$HOME/code/$repo" ]]; then
      [[ " ${pending_repos[*]-} " == *" $repo "* ]] || pending_repos+=("$repo")
      continue
    fi
  fi
  dest="$HOME/$rel"
  if [[ -e "$dest" ]]; then
    kept=$((kept + 1))
    continue
  fi
  mkdir -p "$(dirname "$dest")"
  cp -p "$file" "$dest"
  echo "  + ~/$rel"
  restored=$((restored + 1))
done < <(find "$src" -type f -print0)

# SSH and GnuPG refuse keys that other users can read.
if [[ -d "$HOME/.ssh" ]]; then
  chmod 700 "$HOME/.ssh"
  find "$HOME/.ssh" -type f ! -name '*.pub' ! -name 'known_hosts*' ! -name config -exec chmod 600 {} +
fi
[[ -d "$HOME/.gnupg" ]] && chmod -R go-rwx "$HOME/.gnupg"

if [[ -f "$mnt/keychain/identities.p12" ]]; then
  echo ""
  echo "==> Importing code-signing identities (enter the .p12 passphrase)"
  security import "$mnt/keychain/identities.p12" -k "$HOME/Library/Keychains/login.keychain-db" \
    -T /usr/bin/codesign -T /usr/bin/security \
    || echo "  ✗ Import failed: double-click identities.p12 in the image instead."
fi

echo ""
echo "==> $restored files restored, $kept already present (kept as they were)."
if (( ${#pending_repos[@]} )); then
  echo "    Not cloned yet, so skipped: ${pending_repos[*]}"
  echo "    Clone them into ~/code, then run: make secrets-import DMG=$DMG"
fi
echo "    Test SSH with: ssh -T git@github.com"
echo "    Once everything is restored, delete $DMG"
