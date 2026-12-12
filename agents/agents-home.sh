#!/usr/bin/env bash
#
# agents-home.sh - Keep every AI agent's files in one folder, ~/.agents, and
# give every agent the same rules (agents/AGENTS.md).
#
#   ~/.agents/claude    Claude Code (~/.claude is a link to it)
#   ~/.agents/codex     Codex (~/.codex is a link to it)
#   ~/.agents/gemini    Gemini CLI, when installed (~/.gemini)
#   ~/.agents/scratch   throwaway work, wiped by cleanup/mac-cleanup.sh after 7 days
#
# Links rather than environment variables (CLAUDE_CONFIG_DIR, CODEX_HOME…):
# apps started from the Dock never read ~/.zshrc, and a moved config folder
# would make Claude Code ask to sign in again. ~/.claude.json stays in ~:
# Claude Code rewrites it by replacing the file, which would drop a link.
#
# Rules: Claude Code and Gemini import agents/AGENTS.md from their global
# instruction file (an `@path` line, so personal notes there are kept);
# Codex has no import, so ~/.codex/AGENTS.md is a link to it.
#
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
agents_home="$HOME/.agents"
rules="$repo/agents/AGENTS.md"

manual() { "$repo/manual-step.sh" "$@"; }

mkdir -p "$agents_home/scratch"

# Move ~/.NAME into ~/.agents/NAME and leave a link behind.
# REQUIRED=yes creates it even when the tool has never run.
gather() {
  local name=$1 required=$2
  local src="$HOME/.$name" dest="$agents_home/$name"
  if [[ -L "$src" ]]; then
    [[ "$(readlink "$src")" == "$dest" ]] && return 0
    manual "~/.$name links to $(readlink "$src"), not to ~/.agents/$name" \
      "Move its content to ~/.agents/$name, link ~/.$name to it, then run: make agents"
    return 0
  fi
  if [[ -d "$src" ]]; then
    if [[ -e "$dest" ]]; then
      manual "Both ~/.$name and ~/.agents/$name exist" \
        "Merge ~/.$name into ~/.agents/$name, remove ~/.$name, then run: make agents"
      return 0
    fi
    # A rename: a running agent keeps writing to the same folder.
    mv "$src" "$dest"
    echo "  Moved ~/.$name to ~/.agents/$name"
  elif [[ "$required" == no && ! -d "$dest" ]]; then
    return 0
  fi
  mkdir -p "$dest"
  if ln -sn "$dest" "$src" 2>/dev/null; then
    echo "  ~/.$name -> ~/.agents/$name"
  else
    manual "~/.$name was recreated while moving it to ~/.agents/$name" \
      "Quit the agent, merge ~/.$name into ~/.agents/$name, remove ~/.$name, then run: make agents"
  fi
}

# Add an `@rules` import line to an instruction file, keeping its content.
import_rules() {
  local file=$1
  [[ -d "$(dirname "$file")" ]] || return 0
  if [[ -L "$file" ]]; then
    [[ "$(readlink "$file")" == "$rules" ]] && return 0
    manual "~${file#"$HOME"} is a link; replace it with a file holding: @$rules"
    return 0
  fi
  touch "$file"
  grep -qxF "@$rules" "$file" && return 0
  [[ -s "$file" ]] && printf '\n' >>"$file"
  printf '@%s\n' "$rules" >>"$file"
  echo "  ~${file#"$HOME"} imports the shared agent rules"
}

gather claude yes
gather codex yes
gather gemini no

import_rules "$agents_home/claude/CLAUDE.md"
import_rules "$agents_home/gemini/GEMINI.md"

codex_rules="$agents_home/codex/AGENTS.md"
if [[ -L "$codex_rules" || ! -s "$codex_rules" ]]; then
  ln -sfn "$rules" "$codex_rules"
elif ! cmp -s "$codex_rules" "$rules"; then
  manual "~/.codex/AGENTS.md has its own content" \
    "Move what you want to keep into mac-setup's agents/AGENTS.md, delete the file, then run: make agents"
fi

echo "  Agent files: ~/.agents ($(du -sh "$agents_home" 2>/dev/null | cut -f1))"
