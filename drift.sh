#!/usr/bin/env bash
#
# drift.sh - Show how this Mac differs from the repo, so both Macs stay alike.
# Read-only: it installs and removes nothing.
#
#   - Brewfile entries not installed here
#   - Homebrew formulae (installed on request) and casks missing from the Brewfile
#   - App Store apps installed here but missing from apps-mas.sh (and the reverse)
#   - Apps in /Applications installed by hand (neither Homebrew nor App Store)
#   - Folders in ~/code that are not a GitHub clone (often left by an AI agent)
#
# Fix a difference by adding the app to the Brewfile / apps-mas.sh (then commit,
# and `make sync` on the other Mac), or by uninstalling it here.
#
set -euo pipefail

cd "$(dirname "$0")"

echo "==> Drift between this Mac and the repo"

echo ""
echo "── In the Brewfile, not installed here"
formulae="$(brew list --formula -1)"
casks="$(brew list --cask -1)"
missing=0
# Tailscale is the command line on the home Macs, the app on the others (Brewfile).
case "$(./machine-name.sh get)" in old | retro | gloss) other=tailscale-app ;; *) other=tailscale ;; esac
while read -r kind name; do
  [[ "$name" == "$other" ]] && continue
  short="${name##*/}"
  if [[ "$kind" == brew ]]; then list="$formulae"; else list="$casks"; fi
  grep -qxF "$short" <<<"$list" && continue
  echo "  $kind $name"
  missing=$((missing + 1))
done < <(sed -nE 's/^(brew|cask) "([^"]+)".*/\1 \2/p' Brewfile)
(( missing )) || echo "  (none)"

echo ""
echo "── Installed here on request, not in the Brewfile (dependencies left out)"
wanted_formulae="$(sed -nE 's/^brew "([^"]+)".*/\1/p' Brewfile | sed 's|.*/||')"
wanted_casks="$(sed -nE 's/^cask "([^"]+)".*/\1/p' Brewfile | sed 's|.*/||')"
extra=0
for f in $(brew leaves --installed-on-request); do
  grep -qxF "${f##*/}" <<<"$wanted_formulae" && continue
  echo "  brew $f"
  extra=$((extra + 1))
done
for c in $casks; do
  grep -qxF "$c" <<<"$wanted_casks" && continue
  echo "  cask $c"
  extra=$((extra + 1))
done
(( extra )) || echo "  (none)"

echo ""
echo "── App Store"
if command -v mas >/dev/null 2>&1; then
  wanted="$(grep -oE '^[[:space:]]*"?[0-9]{6,}' apps-mas.sh | tr -dc '0-9\n' | sort -u)"
  installed="$(mas list 2>/dev/null | awk '{print $1}' | sort -u)"
  extra="$(comm -13 <(echo "$wanted") <(echo "$installed"))"
  missing="$(comm -23 <(echo "$wanted") <(echo "$installed"))"
  if [[ -n "$extra" ]]; then
    echo "  Installed here, not in apps-mas.sh:"
    mas list | grep -wF -f <(echo "$extra") | sed 's/^ */    /'
  fi
  if [[ -n "$missing" ]]; then
    echo "  In apps-mas.sh, not installed here (ids): $(echo $missing)"
  fi
  [[ -z "$extra$missing" ]] && echo "  (in sync)"
else
  echo "  mas not installed"
fi

echo ""
echo "── Apps in /Applications installed by hand"
# Every .app a cask mentions: its app artifact, or for casks that install
# through a .pkg, the paths their uninstall stanza removes.
brew_apps="$(brew info --cask --installed --json=v2 2>/dev/null \
  | jq -r '.casks[] | .artifacts[]? | .. | strings | select(endswith(".app"))' \
  | sed 's|.*/||' | sort -u)
$(brew info --cask --installed --json=v2 2>/dev/null | jq -r '.casks[] | .name[] | (., gsub(" "; "-")) + ".app"')
$(brew info --cask --installed --json=v2 2>/dev/null \
  | jq -r '.casks[] | .artifacts[]? | objects | .uninstall?[]? | .pkgutil? // empty | if type == "array" then .[] else . end' \
  | sort -u | while read -r pkg; do
      # A .pkg cask can drop companion apps (Karabiner-EventViewer) that its
      # artifacts never name: take every app its installer receipt holds.
      pkgutil --files "$pkg" 2>/dev/null | sed -nE 's|^Applications/([^/]+\.app)$|\1|p'
    done)"
manual=0
while IFS= read -r app; do
  [[ "$app" == "Safari.app" ]] && continue
  grep -qxF "$app" <<<"$brew_apps" && continue
  [[ -d "/Applications/$app/Contents/_MASReceipt" ]] && continue
  echo "  $app"
  manual=$((manual + 1))
done < <(/bin/ls -1 /Applications | grep '\.app$')
(( manual )) || echo "  (none)"

echo ""
echo "── In ~/code, not a cloned repository (agents' leftovers?)"
stray=0
for path in "$HOME/code"/* "$HOME/code"/.[!.]*; do
  [[ -e "$path" ]] || continue
  name="${path##*/}"
  [[ "$name" == .DS_Store ]] && continue
  if [[ ! -d "$path" ]]; then
    echo "  $name (loose file)"
  elif [[ ! -e "$path/.git" ]]; then
    echo "  $name (not a git repository)"
  elif ! git -C "$path" remote get-url origin >/dev/null 2>&1; then
    echo "  $name (git repository with no origin)"
  else
    continue
  fi
  stray=$((stray + 1))
done
(( stray )) || echo "  (none)"
if [[ -x /usr/local/bin/tailscaled && -x /opt/homebrew/bin/tailscaled ]] &&
  [[ "$(/usr/local/bin/tailscaled --version | head -1)" != "$(/opt/homebrew/bin/tailscaled --version | head -1)" ]]; then
  echo "  Tailscale's service is older than the installed version: make always-on"
fi
for d in .claude .codex; do
  [[ -d "$HOME/$d" ]] && echo "  Agent files: ~/$d takes $(du -sh "$HOME/$d/" 2>/dev/null | cut -f1)"
done
true
