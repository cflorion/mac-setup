#!/usr/bin/env bash
#
# secrets-export.sh - Pack the secrets a new Mac cannot regenerate into an
# AES-256 encrypted disk image, to AirDrop to the other Mac and open there
# with `make secrets-import`.
#
# What goes in (paths relative to $HOME; missing ones are skipped):
#   - the generic list below (SSH keys, ADB key, App Store Connect keys, ...);
#   - one path per line from ~/.config/mac-setup/secrets-extra.txt, a local,
#     untracked file for machine-specific paths (# starts a comment);
#   - untracked secret files in the git repos under ~/code: .env*, *.tfvars,
#     .dev.vars, key.properties, *.p8, *.p12, *.jks, *.keystore;
#   - optionally, the code-signing identities of the login keychain (.p12).
#
# Nothing is printed but file paths. The image password is typed by you, at
# hdiutil's prompt; the plain-text staging folder is deleted on exit.
#
set -euo pipefail

EXTRA_LIST="${SECRETS_EXTRA_LIST:-$HOME/code/mac-secrets/paths.txt}"
[[ -f "$EXTRA_LIST" ]] || EXTRA_LIST="$HOME/.config/mac-setup/secrets-extra.txt"
LIST=0
if [[ "${1:-}" == --list ]]; then LIST=1; shift; fi  # print what would be packed (used by leave.sh)
OUT="${1:-$HOME/Desktop/mac-secrets-$(date +%Y-%m-%d).dmg}"
MANIFEST="$HOME/.local/state/mac-setup/secrets-manifest.txt"

DEFAULT_PATHS=(
  .ssh
  .gnupg
  .android/adbkey
  .android/adbkey.pub
  .android/debug.keystore
  .appstoreconnect
  .private_keys
  .local/share/atuin/key
  SamsungCertificate
  .config/mac-setup/runners.conf
)

umask 077
work="$(mktemp -d)"
trap '/bin/rm -rf "$work"' EXIT
stage="$work/mac-secrets"
mkdir -p "$stage/home"

if (( ! LIST )) && [[ -e "$OUT" ]]; then
  echo "==> $OUT already exists; move it away or pass another path." >&2
  exit 1
fi

copy_rel() {
  local rel="${1#"$HOME"/}"
  rel="${rel#./}"
  [[ -e "$HOME/$rel" ]] || return 0
  if (( LIST )); then
    ( cd "$HOME" && find "./$rel" -type f -not -name 'S.*' -not -name '*.lock' -not -path '*/agent/*' | sed 's#^\./##' )
    return 0
  fi
  # Relative to $HOME so the image keeps paths like .ssh/id_ed25519.
  ( cd "$HOME" && rsync -aR \
    --exclude 'agent/' --exclude 'S.*' --exclude '*.lock' --exclude '.#lk*' --exclude 'known_hosts.old' \
    "./$rel" "$stage/home/" )
  echo "  + ~/$rel"
}

(( LIST )) || echo "==> Collecting secrets into an encrypted image"

for rel in "${DEFAULT_PATHS[@]}"; do
  copy_rel "$rel"
done

if [[ -f "$EXTRA_LIST" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="$(echo "$line" | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')"
    [[ -z "$line" ]] && continue
    copy_rel "${line/#\~/$HOME}"
  done < "$EXTRA_LIST"
fi

(( LIST )) || echo "==> Scanning ~/code for untracked secret files..."
if [[ -d "$HOME/code" ]]; then
  for repo in "$HOME"/code/*/; do
    repo="${repo%/}"
    [[ -d "$repo/.git" || -f "$repo/.git" ]] || continue
    while IFS= read -r -d '' file; do
      rel_in_repo="${file#"$repo"/}"
      # Tracked files are already in git: only untracked ones need copying.
      git -C "$repo" ls-files --error-unmatch -- "$rel_in_repo" >/dev/null 2>&1 && continue
      copy_rel "$file"
    done < <(find "$repo" \
      \( -name node_modules -o -name .git -o -name build -o -name dist -o -name Pods \
         -o -name .dart_tool -o -name .venv -o -name venv -o -name DerivedData -o -name .gradle \
         -o -name .terraform -o -name ephemeral -o -name worktrees -o -name .claude \
         -o -name artifacts -o -name target -o -name .next \) -prune \
      -o -type f \( -name '.env' -o -name '.env.*' -o -name '*.tfvars' -o -name '.dev.vars' \
         -o -name 'backup.env' -o -name 'key.properties' -o -name '*.p8' -o -name '*.p12' \
         -o -name '*.jks' -o -name '*.keystore' \) \
      ! -name '*.example' ! -name '*.sample' ! -name '*.template' -print0 2>/dev/null)
  done
fi

(( LIST )) && exit 0

echo ""
read -r -p "Also export the code-signing identities (certificates + private keys) of the login keychain? [y/N] " answer
if [[ "$answer" =~ ^[YyOo] ]]; then
  mkdir -p "$stage/keychain"
  echo "  macOS asks for a passphrase to protect the .p12, then may ask to allow access to each key."
  if security export -k "$HOME/Library/Keychains/login.keychain-db" -t identities -f pkcs12 \
      -o "$stage/keychain/identities.p12"; then
    echo "  + keychain identities"
  else
    echo "  ✗ Export failed: in Keychain Access, select the certificates, File > Export Items (.p12)."
  fi
fi

( cd "$stage/home" && find . -type f | sed 's|^\./|~/|' | sort ) > "$stage/MANIFEST.txt"
count="$(wc -l < "$stage/MANIFEST.txt" | tr -d ' ')"

echo ""
echo "==> Creating $OUT ($count files). Choose a strong password at the prompt."
hdiutil create -quiet -volname mac-secrets -srcfolder "$stage" -encryption AES-256 \
  -format UDZO "$OUT"

# What was packed, with checksums: leave.sh compares it with the files on disk.
mkdir -p "$(dirname "$MANIFEST")"
{ echo "# $OUT, $(date '+%F %T')"
  [[ -f "$stage/keychain/identities.p12" ]] && echo "# keychain-identities $(security find-identity -v -p codesigning | grep -c '"')"
  ( cd "$stage/home" && find . -type f -exec shasum -a 256 {} + | sed 's#  \./#  #' ); } > "$MANIFEST"

echo ""
echo "==> Done: $OUT"
echo "    1. AirDrop it to the other Mac (never through iCloud Drive or a cloud folder)."
echo "    2. There, run: make secrets-import DMG=~/Downloads/$(basename "$OUT")"
echo "    3. Delete the image on both Macs once imported."
echo ""
echo "    Not included (do by hand): app passwords you added to the login keychain"
echo "    (security add-generic-password ...), app licences, and app sign-ins."
