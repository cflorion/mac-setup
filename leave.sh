#!/usr/bin/env bash
#
# leave.sh - Before erasing this Mac: make sure nothing exists only here.
# Run by `make leave`. It ends with "Tu peux effacer ce Mac" or the list of
# what is still only on this Mac.
#
# It changes nothing on the Mac. It only writes to GitHub, and only for
# Florion's own private repositories (owner cflorion or kissapps-studio):
# work that is not pushed (commits on local branches, uncommitted changes,
# untracked files, stashes) is saved as hidden refs
# refs/archive/<mac>/<date-time>/<name>, which clutter no branch list. Get them back
# with: git fetch origin 'refs/archive/*:refs/archive/*'.
# Public and team repositories (mac-setup, popina/*) are only listed: their
# leftovers are for a person to look at.
#
# Checks:
#   - ~/code: every folder is a clone; nothing is left only here (see above);
#   - the shared agent memory (~/code/agent-memory) is pushed;
#   - secrets: every key or certificate found is in the last encrypted backup
#     (make secrets-export, which records what it packed) and unchanged since;
#     signing identities of the keychain too;
#   - files outside the three places: home folder, Downloads, Desktop and
#     Documents when they are not in iCloud;
#   - background jobs that run from a folder no repository installs;
#   - Claude Code scheduled tasks (they live only on the Mac).
#
set -euo pipefail

repo="$(cd "$(dirname "$0")" && pwd)"
mac="$(cat "$HOME/.config/mac-setup/name" 2>/dev/null || scutil --get LocalHostName)"
mac="${mac#mac-}"
today="$(date +%Y-%m-%d)"
archive_base="refs/archive/mac-$mac/$today-$(date +%H%M)"
problems=0
notes=()

red() { problems=$((problems + 1)); echo "  ✗ $*"; }
ok() { echo "  ✓ $*"; }
info() { echo "    $*"; }

human() { du -sh "$1" 2>/dev/null | cut -f1; }

own_private() { # owner/name -> 0 when Florion's own private repository
  local slug=$1 owner=${1%%/*} vis
  [[ "$owner" == cflorion || "$owner" == kissapps-studio ]] || return 1
  vis="$(gh repo view "$slug" --json visibility -q .visibility 2>/dev/null)" || return 1
  [[ "$vis" == PRIVATE ]]
}

push_archive() { # dir ref commit; skipped when an archive ref already holds it
  local known
  known="$(git -C "$1" ls-remote origin 'refs/archive/*' 2>/dev/null || true)"
  already=0
  grep -q "^$3" <<<"$known" && { already=1; return 0; }
  git -C "$1" push -q origin "$3:$2" 2>/dev/null
}

# Snapshot of a working tree, untracked files included, as a commit on HEAD.
snapshot() { # dir -> commit id
  local dir=$1 idx tree
  idx="$(mktemp)"
  cp "$(git -C "$dir" rev-parse --path-format=absolute --git-path index)" "$idx" 2>/dev/null || true
  # Secret-looking files stay out: once pushed, a deleted ref does not erase
  # them. The Secrets section below checks they are in the encrypted backup.
  GIT_INDEX_FILE="$idx" git -C "$dir" add -A -- . \
    ':!*.p8' ':!*.p12' ':!*.pfx' ':!*.jks' ':!*.keystore' ':!*.key' ':!*.pem' ':!*.pri' \
    ':!*.env' ':!.env*' ':!*.tfvars' ':!.dev.vars' ':!key.properties' ':!*token*' \
    ':!*secret*' ':!*credentials*' ':!*.mobileprovision' ':!id_*' >/dev/null 2>&1
  tree="$(GIT_INDEX_FILE="$idx" git -C "$dir" write-tree)"
  /bin/rm -f "$idx"
  # Fixed dates: the same work gives the same commit, so it is archived once.
  local date; date="$(git -C "$dir" log -1 --format=%cI HEAD)"
  GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" \
    git -C "$dir" commit-tree "$tree" -p HEAD -m "leave: uncommitted work on mac-$mac"
}

# Work in a repo that is not Florion's own private one (public or team: no
# hidden refs pushed there) goes to iCloud Drive as a git bundle instead.
icloud="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
save_bundle() { # dir name label commit
  local dir=$1 out="$icloud/mac-leave/mac-$mac/$2" file
  [[ -d "$icloud" ]] || return 1
  file="$out/$3-${4:0:10}.bundle"
  [[ -s "$file" ]] && return 0
  mkdir -p "$out"
  git -C "$dir" update-ref refs/leave/tmp "$4"
  git -C "$dir" bundle create -q "$file" refs/leave/tmp --not --remotes 2>/dev/null || {
    git -C "$dir" update-ref -d refs/leave/tmp; return 1; }
  git -C "$dir" update-ref -d refs/leave/tmp
}

echo "==> Avant d'effacer mac-$mac"

# ── Agent memory first: its sync is a commit, so it must run before the checks.
[[ -x "$repo/agents/agent-memory-sync.sh" ]] && bash "$repo/agents/agent-memory-sync.sh" || true

echo ""
echo "── Code (~/code)"
for entry in "$HOME"/code/* "$HOME"/code/.[!.]*; do
  [[ -e "$entry" ]] || continue
  name="$(basename "$entry")"
  [[ "$name" == .DS_Store ]] && continue
  if [[ -f "$entry" ]] && grep -qF "	code/$name" "$HOME/code/mac-secrets/index.tsv" 2>/dev/null; then
    ok "$name (dans le coffre)"; continue
  fi
  if [[ ! -e "$entry/.git" ]] || ! url="$(git -C "$entry" remote get-url origin 2>/dev/null)"; then
    red "$name n'est pas un dépôt GitHub ($(human "$entry"))"
    continue
  fi
  slug="$(sed -E 's#.*github.com[:/]##; s#\.git$##' <<<"$url")"
  git -C "$entry" fetch -q --all --prune 2>/dev/null || info "$name : GitHub injoignable, vérification sur l'état connu"
  can_archive=0
  own_private "$slug" && can_archive=1
  left=()

  # Commits reachable from no remote ref (local branches, worktree HEADs).
  while read -r wt; do
    [[ -n "$wt" ]] || continue
    head="$(git -C "$wt" rev-parse HEAD 2>/dev/null)" || continue
    label="$(git -C "$wt" symbolic-ref --short -q HEAD || echo "detached-${head:0:7}")"
    label="${label//\//-}"
    [[ "$wt" != "$entry" ]] && label="wt-$(basename "$wt")-$label"
    if [[ -n "$(git -C "$wt" rev-list "$head" --not --remotes 2>/dev/null | head -1)" ]]; then
      left+=("$label|$head|commits non poussés")
    fi
    if [[ -n "$(git -C "$wt" status --porcelain 2>/dev/null)" ]]; then
      snap="$(snapshot "$wt")"
      left+=("$label-wip|$snap|changements non commités")
    fi
  done < <(git -C "$entry" worktree list --porcelain | sed -n 's/^worktree //p')
  while read -r b; do
    [[ -n "$b" ]] || continue
    if [[ -n "$(git -C "$entry" rev-list "refs/heads/$b" --not --remotes | head -1)" ]]; then
      left+=("${b//\//-}|$(git -C "$entry" rev-parse "refs/heads/$b")|branche locale")
    fi
  done < <(git -C "$entry" for-each-ref --format='%(refname:short)' refs/heads)
  n=0
  while read -r s; do
    [[ -n "$s" ]] || continue
    left+=("stash-$n|$(git -C "$entry" rev-parse "$s")|remise de côté")
    n=$((n + 1))
  done < <(git -C "$entry" stash list --format='%gd')

  # De-duplicate by commit.
  seen=" "
  kept=0
  for item in "${left[@]+"${left[@]}"}"; do
    IFS='|' read -r label commit what <<<"$item"
    [[ "$seen" == *" $commit "* ]] && continue
    seen="$seen$commit "
    ref="$archive_base/$label"
    if (( can_archive )); then
      if push_archive "$entry" "$ref" "$commit"; then
        (( already )) || info "$name : $what mis à l'abri ($ref)"
      else
        red "$name : $what ($label), mise à l'abri impossible"
        kept=1
      fi
    elif save_bundle "$entry" "$name" "$label" "$commit"; then
      info "$name : $what ($label) gardé dans iCloud Drive (mac-leave/mac-$mac/$name)"
    else
      red "$name : $what ($label) : dépôt public ou d'équipe, copie dans iCloud impossible"
      kept=1
    fi
  done
  (( ${#left[@]} == 0 )) && ok "$name"
  (( ${#left[@]} > 0 && kept == 0 )) && ok "$name (travail local mis à l'abri)"
done

echo ""
echo "── Mémoire des agents"
mem="$HOME/code/agent-memory"
if [[ ! -d "$mem/.git" ]]; then
  red "~/code/agent-memory absent (make agents)"
elif [[ -n "$(git -C "$mem" status --porcelain)" || -n "$(git -C "$mem" rev-list origin/main..HEAD 2>/dev/null)" ]]; then
  red "mémoire des agents pas entièrement poussée (voir ~/Library/Logs/agent-memory-sync.log)"
else
  ok "poussée sur GitHub"
fi
# Claude memory still in a tool's own folder (not linked to the shared one).
for d in "$HOME"/.claude/projects/*/memory; do
  [[ -d "$d" && ! -L "$d" ]] || continue
  [[ -n "$(find "$d" -name '*.md' -print -quit)" ]] || continue
  red "mémoire Claude hors du dépôt commun : ${d#"$HOME"/}"
done

echo ""
echo "── Secrets (coffre chiffré cflorion/mac-secrets)"
vault_sh="$repo/secrets/vault.sh"
if bash "$vault_sh" push >/dev/null 2>&1; then
  missing="$(bash "$vault_sh" status 2>/dev/null || true)"
  if [[ -n "$missing" ]]; then
    red "$(grep -c . <<<"$missing") secret(s) pas dans le coffre :"
    head -15 <<<"$missing" | sed 's/^/    /'
  else
    ok "$(grep -c . "$HOME/code/mac-secrets/index.tsv") secrets, tous dans le coffre"
  fi
else
  red "coffre injoignable (GitHub ? make secrets) : les secrets n'ont pas été vérifiés"
fi
ids="$(security find-identity -v -p codesigning 2>/dev/null | grep -c '"' || true)"
if (( ids > 0 )); then
  have="$(grep -c . "$HOME/code/mac-secrets/keychain/identities.txt" 2>/dev/null || echo 0)"
  (( have >= ids )) || bash "$vault_sh" identities >/dev/null 2>&1 || true
  have="$(grep -c . "$HOME/code/mac-secrets/keychain/identities.txt" 2>/dev/null || echo 0)"
  if (( have >= ids )); then ok "$ids identité(s) de signature Apple, dans le coffre"
  else red "$ids identité(s) de signature Apple, pas dans le coffre (make secrets-identities)"; fi
fi
# The vault is only as safe as its key: it must exist outside this Mac.
key="$HOME/.config/mac-setup/age-key.txt"
if [[ -s "$key" ]]; then
  key_sum="$(shasum -a 256 "$key" | cut -d' ' -f1)"
  elsewhere=""
  for m in mac-old mac-retro mac-gloss mac-mat; do
    [[ "$m" == "mac-$mac" ]] && continue
    s="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$m" 'shasum -a 256 ~/.config/mac-setup/age-key.txt 2>/dev/null' 2>/dev/null | cut -d' ' -f1)" || true
    [[ "$s" == "$key_sum" ]] && elsewhere="$elsewhere $m"
  done
  [[ -f "$HOME/.config/mac-setup/age-key-in-passwords" ]] && elsewhere="$elsewhere Mots-de-passe"
  if [[ -n "$elsewhere" ]]; then ok "clé du coffre aussi sur :$elsewhere"
  else red "la clé du coffre n'existe que sur ce Mac : make secrets-key (la range dans Mots de passe)"; fi
else
  red "pas de clé du coffre sur ce Mac (~/.config/mac-setup/age-key.txt)"
fi
echo ""
echo "── Fichiers hors des trois endroits"
# Folders macOS or a tool recreates by itself (OrbStack's mount, fvm's Flutter SDKs).
skip_home=' Applications Desktop Documents Downloads Library Movies Music Pictures Public code OrbStack fvm '
for item in "$HOME"/*; do
  name="$(basename "$item")"
  [[ "$skip_home" == *" $name "* ]] && continue
  # A link into iCloud Drive (BOOX-backups): the files are already there.
  [[ -L "$item" && "$(readlink "$item")" == "$HOME/Library/Mobile Documents/"* ]] && { ok "~/$name est dans iCloud"; continue; }
  # Entirely in the secrets vault (SamsungCertificate…): nothing is lost.
  if [[ -d "$item" && -s "$HOME/code/mac-secrets/index.tsv" ]]; then
    all_in=1
    while IFS= read -r f; do
      grep -qF "	${f#"$HOME"/}" "$HOME/code/mac-secrets/index.tsv" || { all_in=0; break; }
    done < <(find "$item" -type f -not -name .DS_Store)
    (( all_in )) && { ok "~/$name est dans le coffre"; continue; }
  fi
  red "~/$name ($(human "$item")) : ni dans iCloud ni sur GitHub"
done
for f in Desktop Documents; do
  # Not the folder inside iCloud Drive: another Mac puts it there (macos/icloud.sh).
  if [[ "$(defaults read com.apple.finder "FXICloudDrive$f" 2>/dev/null)" == 1 ]]; then
    ok "$f est dans iCloud"
  elif [[ -n "$(find "$HOME/$f" -mindepth 1 -not -name '.DS_Store' -not -name '.localized' -print -quit)" ]]; then
    red "$f n'est pas dans iCloud et n'est pas vide ($(human "$HOME/$f"))"
  fi
done
if [[ -n "$(find "$HOME/Downloads" -mindepth 1 -not -name '.DS_Store' -not -name '.localized' -print -quit)" ]]; then
  red "Downloads n'est pas vide ($(human "$HOME/Downloads")) : trie-le (rien n'y est sauvegardé)"
fi

echo ""
echo "── Tâches de fond"
known_jobs="$(sed -n 's/^  "[a-z]*|[^|]*|\([^|]*\)|.*/\1/p' "$repo/projects.sh" | tr '\n' ' ') io.github.cflorion.runnerbar"
for plist in "$HOME"/Library/LaunchAgents/*.plist; do
  [[ -e "$plist" ]] || continue
  args="$(plutil -convert json -o - "$plist" 2>/dev/null | /usr/bin/python3 -c 'import json,sys; d=json.load(sys.stdin); print("\n".join(d.get("ProgramArguments") or [d.get("Program","")]))' 2>/dev/null || true)"
  label="$(basename "$plist" .plist)"
  case "$label" in com.google.*|com.t3tools.*|actions.runner.*|homebrew.*) continue ;; esac
  # Reinstalled by make projects (JOBS) or make runnerbar: the copy is expected.
  [[ " $known_jobs " == *" $label "* ]] && continue
  while read -r a; do
    case "$a" in
      *.sh|*.py|*.js|*.rb|*/bin/*|*/MacOS/*) ;;
      *) [[ "$a" == "$(head -1 <<<"$args")" ]] || continue ;;
    esac
    case "$a" in
      "$HOME/code/"*|"$HOME/.local/bin/"*|"$HOME/Applications/"*) ;;
      "$HOME/"*) notes+=("$label lance ${a/#$HOME/~} : une copie hors dépôt, vérifie qu'un dépôt sait la réinstaller"); break ;;
    esac
  done <<<"$args"
done
for n in "${notes[@]+"${notes[@]}"}"; do echo "  ? $n"; done
tasks="$( (find "$HOME/.claude/scheduled-tasks" -name SKILL.md 2>/dev/null || true) | wc -l | tr -d ' ')"
(( tasks == 0 )) || red "$tasks tâche(s) planifiée(s) de Claude Code, seulement sur ce Mac (~/.claude/scheduled-tasks)"

echo ""
if (( problems == 0 )); then
  echo "==> Tu peux effacer ce Mac : tout est sur GitHub, dans iCloud ou dans le coffre."
else
  echo "==> Pas encore : $problems point(s) ci-dessus n'existent que sur ce Mac."
  exit 1
fi
