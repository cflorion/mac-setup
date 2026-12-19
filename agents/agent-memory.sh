#!/usr/bin/env bash
#
# agent-memory.sh - Give every agent the same project memory, on every Mac.
#
# The memory lives in one private repository, cflorion/agent-memory, cloned at
# ~/code/agent-memory: one folder per project (named like its folder in
# ~/code), plus general/ for what applies everywhere. One repository rather
# than a folder inside each project, because some projects cannot carry it:
# mac-setup is public, the popina repositories belong to a team, and ioniontv
# only takes changes through pull requests.
#
# For each git clone in ~/code this script:
#   - creates ~/code/agent-memory/<project>/;
#   - sets Claude Code's autoMemoryDirectory in the clone's
#     .claude/settings.local.json (git-ignored everywhere by
#     dotfiles/.gitignore_global), so Claude's built-in memory reads and writes
#     there. The desktop app reads settings from the main checkout, so its
#     worktree sessions share it;
#   - replaces Claude's old default folder ~/.claude/projects/<slug>/memory
#     by a link to the new one, once its notes are in the repository, so a
#     session started where the setting is not read still finds them.
#
# Codex and the other agents have no such setting: agents/AGENTS.md tells them
# where to read and write. Codex's own memory is turned off so there is only
# one memory. agents/agent-memory-sync.sh commits and pushes (LaunchAgent).
#
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
memory="$HOME/code/agent-memory"
manual() { "$repo/manual-step.sh" "$@"; }

if [[ ! -d "$memory/.git" ]]; then
  if gh auth status >/dev/null 2>&1; then
    gh repo clone cflorion/agent-memory "$memory" -- --quiet
    echo "  Cloned the agent memory into ~/code/agent-memory"
  else
    manual "Agent memory not cloned (GitHub not signed in)" \
      "Run: gh auth login, then: make agents"
    exit 0
  fi
fi

if ! command -v jq >/dev/null; then
  manual "jq is missing: agent memory not wired" "Run: make brew, then: make agents"
  exit 0
fi

linked=0
for clone in "$HOME"/code/*/; do
  clone="${clone%/}"
  name="$(basename "$clone")"
  [[ "$name" == agent-memory ]] && continue
  [[ -e "$clone/.git" ]] || continue
  git -C "$clone" remote get-url origin >/dev/null 2>&1 || continue

  dir="$memory/$name"
  mkdir -p "$dir"

  # Claude Code: point its built-in memory at the shared folder.
  settings="$clone/.claude/settings.local.json"
  want="~/code/agent-memory/$name"
  mkdir -p "$clone/.claude"
  [[ -s "$settings" ]] || echo '{}' >"$settings"
  if [[ "$(jq -r '.autoMemoryDirectory // ""' "$settings")" != "$want" ]]; then
    tmp="$(mktemp)"
    jq --arg d "$want" '.autoMemoryDirectory = $d' "$settings" >"$tmp" && mv "$tmp" "$settings"
    echo "  $name: Claude memory -> ~/code/agent-memory/$name"
  fi

  # Claude's old default folder: link it once its notes are all in the repo.
  slug="$(printf '%s' "$clone" | sed 's#[/.]#-#g')"
  old="$HOME/.claude/projects/$slug/memory"
  if [[ -L "$old" ]]; then
    :
  elif [[ -d "$old" ]]; then
    missing=0
    for f in "$old"/*.md; do
      [[ -e "$f" ]] || continue
      b="$(basename "$f")"
      [[ "$b" == MEMORY.md ]] && continue
      if [[ ! -e "$dir/$b" ]] && ! find "$dir" -name "$b" -print -quit | grep -q .; then
        missing=1
      fi
    done
    if (( missing )); then
      manual "~/.claude/projects/$slug/memory has notes that are not in ~/code/agent-memory/$name" \
        "Copy them (and their MEMORY.md lines) into ~/code/agent-memory/$name, then run: make agents"
    else
      mv "$old" "$old.before-agent-memory"
      ln -s "$dir" "$old"
      linked=$((linked + 1))
    fi
  else
    mkdir -p "$(dirname "$old")"
    ln -s "$dir" "$old"
  fi
done
(( linked )) && echo "  Linked $linked old Claude memory folder(s) to the shared memory"

# Codex: one memory only, the shared one (agents/AGENTS.md says where).
codex_config="$HOME/.agents/codex/config.toml"
if [[ -f "$codex_config" ]]; then
  if grep -Eq '^(memories|generate_memories|use_memories) = true' "$codex_config"; then
    sed -i '' -E 's/^(memories|generate_memories|use_memories) = true/\1 = false/' "$codex_config"
    echo "  Codex: its own memory turned off (it uses ~/code/agent-memory)"
  fi
fi
