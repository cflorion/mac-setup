#!/usr/bin/env bash
#
# vault.sh - Florion's secrets, kept encrypted with age in the private
# repository cflorion/mac-secrets (cloned at ~/code/mac-secrets), so a Mac can
# be erased and a new one set up without carrying a disk image around.
#
#   vault.sh push          encrypt every secret found on this Mac into the vault,
#                          commit and push (needs only the public key: no prompt)
#   vault.sh pull          decrypt into ~ the secrets this Mac's role needs, never
#                          overwriting a file that differs (needs the private key)
#   vault.sh status        list secrets of this Mac that are not in the vault
#   vault.sh identities    also put the keychain's code-signing identities in the
#                          vault (macOS may ask to allow access to each key)
#
#   vault.sh signing       let Apple's tools use those identities without a
#                          window each time (asks the session password)
#
# Which files: the generic list and the ~/code scan of secrets-export.sh,
# plus paths.txt in the vault (one path relative to ~ per line; it replaces the
# local ~/.config/mac-setup/secrets-extra.txt, so the list travels too).
# Which Macs: roles.txt in the vault, "desktop PATH-PREFIX" lines; anything
# not listed goes to every Mac.
#
# Keys: ~/.config/mac-setup/age-key.txt is the private key. Its only other copy
# is in Florion's Apple Passwords (entry "mac-secrets age key"): on a new Mac,
# paste it there, then run make secrets. recipient.txt in the vault is the
# public key. index.tsv records "sha256 TAB path" of each plaintext, so push
# skips what is unchanged and leave.sh can tell what is missing.
#
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
vault="$HOME/code/mac-secrets"
key="$HOME/.config/mac-setup/age-key.txt"
role="$(cat "$HOME/.config/mac-setup/role" 2>/dev/null || echo laptop)"
manual() { "$repo/manual-step.sh" "$@"; }

need_vault() {
  if [[ ! -d "$vault/.git" ]]; then
    if gh auth status >/dev/null 2>&1; then
      gh repo clone cflorion/mac-secrets "$vault" -- --quiet
    else
      manual "Secrets vault not cloned (GitHub not signed in)" "Run: gh auth login, then: make secrets"
      exit 0
    fi
  fi
  command -v age >/dev/null || { manual "age is missing" "Run: make brew, then: make secrets"; exit 0; }
  git -C "$vault" pull -q --ff-only 2>/dev/null || true
  touch "$vault/index.tsv" "$vault/paths.txt" "$vault/roles.txt"
}

# Every secret file on this Mac, relative to ~ (one per line).
candidates() {
  {
    SECRETS_EXTRA_LIST="$vault/paths.txt" bash "$repo/secrets-export.sh" --list 2>/dev/null
    # Key-like files in the usual folders, even when no list names them yet.
    find "$HOME/.config" "$HOME/.ssh" "$HOME/.private_keys" "$HOME/.appstoreconnect" \
         "$HOME/SamsungCertificate" "$HOME/Downloads" "$HOME/Library/Application Support/KissMail Builds" \
         -type f \( -name '*.p8' -o -name '*.p12' -o -name '*.pfx' -o -name '*.jks' -o -name '*.keystore' \
         -o -name '*.key' -o -name '*.pem' -o -name '*.pri' -o -name '*token*' -o -name '*.env' \
         -o -name 'id_*' -o -name '*credentials*' -o -name '*api-key*' \) \
         -not -name '*.pub' -not -name '*.py' -not -name '*.pyc' \
         -not -path '*/node_modules/*' -not -path '*/site-packages/*' -not -path '*/virtenv/*' \
         -not -path '*/__pycache__/*' 2>/dev/null | sed "s#^$HOME/##"
  } | grep -v -E '(^|/)(known_hosts(\.old)?|\.DS_Store)$|\.pub$|^\.config/mac-setup/age-key\.txt$' |
    not_ignored | sort -u
}

# ignore.txt in the vault: path prefixes never kept (logs, keys of retired servers).
not_ignored() {
  local f="$vault/ignore.txt" rel prefix skip
  [[ -s "$f" ]] || { cat; return; }
  while read -r rel; do
    skip=0
    while read -r prefix; do
      [[ -z "$prefix" || "$prefix" == \#* ]] && continue
      [[ "$rel" == "$prefix"* ]] && { skip=1; break; }
    done <"$f"
    (( skip )) || printf '%s\n' "$rel"
  done
}

sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
indexed() { awk -F'\t' -v p="$1" '$2 == p { print $1 }' "$vault/index.tsv"; }

wanted_here() { # path -> 0 when this Mac's role gets it
  local p=$1 r prefix
  while read -r r prefix; do
    [[ -z "$r" || "$r" == \#* ]] && continue
    [[ "$p" == "$prefix"* ]] || continue
    [[ "$r" == "$role" ]]; return
  done <"$vault/roles.txt"
  return 0
}

commit_push() {
  cd "$vault"
  git add -A
  git diff --cached --quiet && return 0
  git commit -q -m "$1"
  git push -q origin HEAD:main
}

cmd_push() {
  need_vault
  local recipient="$vault/recipient.txt" n=0 rel s tmp
  [[ -s "$recipient" ]] || { echo "  No recipient.txt in the vault." >&2; exit 1; }
  tmp="$(mktemp)"
  while read -r rel; do
    [[ -f "$HOME/$rel" ]] || continue
    # A Mac only sends what its role gets. The laptop reads the home Macs'
    # runners.conf, and never replaces it.
    wanted_here "$rel" || continue
    [[ "$rel" == .config/mac-setup/runners.conf && "$role" != desktop ]] && continue
    s="$(sha "$HOME/$rel")"
    [[ "$(indexed "$rel")" == "$s" ]] && continue
    mkdir -p "$vault/vault/$(dirname "$rel")"
    age -R "$recipient" -o "$vault/vault/$rel.age" "$HOME/$rel"
    awk -F'\t' -v p="$rel" '$2 != p' "$vault/index.tsv" >"$tmp"
    printf '%s\t%s\n' "$s" "$rel" >>"$tmp"
    LC_ALL=C sort -t$'\t' -k2 "$tmp" -o "$vault/index.tsv"
    n=$((n + 1))
  done < <(candidates)
  /bin/rm -f "$tmp"
  commit_push "vault: $n file(s) from $(scutil --get LocalHostName), $(date '+%F %T')"
  echo "  Secrets vault: $n file(s) added or updated"
}

can_sign() { security find-identity -v -p codesigning 2>/dev/null | grep '"' >/dev/null; }

# macOS shows a password window each time a build uses an imported key, until
# Apple's own tools are allowed to. Only the session password can allow them, so
# this needs a person at the terminal. Then a throwaway program is signed.
allow_signing() {
  [[ -t 0 ]] || return 1
  echo "  Type this Mac's session password, so that builds can use the signing keys:"
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s "$HOME/Library/Keychains/login.keychain-db" >/dev/null || return 1
  local dir ok=1
  dir="$(mktemp -d)"
  cp /usr/bin/true "$dir/try"
  codesign --force --sign "Apple Distribution" "$dir/try" 2>/dev/null && codesign --verify "$dir/try" && ok=0
  /bin/rm -rf "$dir"
  if (( ok == 0 )); then echo "  Signing works"; else echo "  ✗ Signing does not work yet"; fi
  return "$ok"
}

cmd_pull() {
  need_vault
  if [[ ! -s "$key" ]]; then
    manual "Secrets not restored: this Mac has no vault key" \
      "Copy the entry \"mac-secrets age key\" from the Passwords app into ~/.config/mac-setup/age-key.txt (chmod 600), then run: make secrets"
    return 0
  fi
  local s rel n=0 kept=0 out
  while IFS=$'\t' read -r s rel; do
    [[ -n "$rel" ]] || continue
    wanted_here "$rel" || continue
    out="$HOME/$rel"
    # A file inside a project waits for its clone (projects.sh pulls again).
    if [[ "$rel" == code/*/* ]]; then
      local proj="${rel#code/}"; proj="${proj%%/*}"
      [[ -e "$HOME/code/$proj/.git" ]] || continue
    fi
    # The install puts an example there first (runner-pool.sh): the vault's wins.
    # Any version of it: a file with no group, only comments (mac-mat, 2026-12-28).
    if [[ "$rel" == */runners.conf && -f "$out" ]] && ! grep -qE '^[[:space:]]*[^#[:space:]]' "$out"; then
      /bin/rm -f "$out"
    fi
    if [[ -e "$out" ]]; then
      [[ "$(sha "$out")" == "$s" ]] && continue
      kept=$((kept + 1))
      echo "  Kept ~/$rel (differs from the vault; push it or remove it to take the vault's)"
      continue
    fi
    mkdir -p "$(dirname "$out")"
    chmod 700 "$(dirname "$out")" 2>/dev/null || true
    (umask 077; age -d -i "$key" -o "$out" "$vault/vault/$rel.age")
    n=$((n + 1))
  done <"$vault/index.tsv"
  # Apple's own intermediate certificates, public: without them macOS calls the
  # identities untrusted and nothing can be signed (new mac-gloss, 2026-12-21).
  if [[ -f "$vault/keychain/intermediates.pem" && "$role" == desktop ]] && ! can_sign; then
    security import "$vault/keychain/intermediates.pem" -k "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1 || true
  fi
  if [[ -f "$vault/keychain/identities.p12.age" && "$role" == desktop ]] && ! can_sign; then
    local p12 pass
    p12="$(mktemp -d)/identities.p12"
    age -d -i "$key" -o "$p12" "$vault/keychain/identities.p12.age"
    pass="$(age -d -i "$key" "$vault/keychain/passphrase.age")"
    security import "$p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$pass" -T /usr/bin/codesign -T /usr/bin/security >/dev/null &&
      echo "  Code-signing identities imported into the login keychain"
    allow_signing || manual "Let Apple's tools use the signing keys: make secrets-signing"
    /bin/rm -rf "$(dirname "$p12")"
  fi
  echo "  Secrets restored: $n file(s)$( (( kept )) && echo ", $kept kept as they were")"
}

cmd_status() {
  need_vault
  local rel missing=0
  while read -r rel; do
    [[ -f "$HOME/$rel" ]] || continue
    wanted_here "$rel" || continue
    [[ "$(indexed "$rel")" == "$(sha "$HOME/$rel")" ]] && continue
    echo "~/$rel"
    missing=$((missing + 1))
  done < <(candidates)
  return $(( missing > 0 ))
}

cmd_identities() {
  need_vault
  local dir pass count
  count="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"' || true)"
  (( count > 0 )) || { echo "  No code-signing identity in the keychain."; return 0; }
  dir="$(mktemp -d)"
  pass="$(openssl rand -base64 24)"
  echo "  Exporting $count code-signing identities; macOS may ask to allow access to each key."
  security export -k "$HOME/Library/Keychains/login.keychain-db" -t identities -f pkcs12 \
    -P "$pass" -o "$dir/identities.p12"
  mkdir -p "$vault/keychain"
  age -R "$vault/recipient.txt" -o "$vault/keychain/identities.p12.age" "$dir/identities.p12"
  printf '%s' "$pass" | age -R "$vault/recipient.txt" -o "$vault/keychain/passphrase.age"
  security find-certificate -a -c "Apple Worldwide Developer Relations" -p >"$vault/keychain/intermediates.pem"
  security find-identity -v -p codesigning | grep '"' | sed -E 's/^ *[0-9]+\) [0-9A-F]+ //' >"$vault/keychain/identities.txt"
  /bin/rm -rf "$dir"
  commit_push "vault: $count code-signing identities from $(scutil --get LocalHostName)"
  echo "  Code-signing identities are in the vault"
}

case "${1:-}" in
  push) cmd_push ;;
  pull) cmd_pull ;;
  status) cmd_status ;;
  identities) cmd_identities ;;
  signing) allow_signing ;;
  *) echo "usage: $0 push|pull|status|identities|signing" >&2; exit 2 ;;
esac
