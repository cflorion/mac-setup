# Rules for every AI agent on this Mac

Shared by Claude Code, Codex, Gemini and any tool that reads a global
`AGENTS.md`. Source: `agents/AGENTS.md` in the mac-setup repo (`make agents`
wires it into each tool). Change it there, never in a tool's own copy.

## Keep the Mac clean

- `~/code` holds only real projects, each a clone of a GitHub repository.
  Never create, `git init` or clone a repository there unless the user asked
  for that exact repository.
- Throwaway work goes in `~/.agents/scratch/<short-name>/`: experiments,
  test clones, downloads, generated files only this task needs. Anything left
  untouched there for 7 days is deleted, so keep nothing there that must last.
- Do not write into the home folder itself, the Desktop, Documents or
  Downloads unless the user asked for it.
- Agent state and caches live under `~/.agents/` (each tool's folder, e.g.
  `~/.claude`, is a link into it). Do not create new caches or dot-folders
  elsewhere.
- Do not add your own folders at the top of `~/.agents/` either: a task's files
  go in `scratch/`, and what must last goes in the project (its git-ignored
  `artifacts/`). A big tool a project needs for good (an SDK, a virtual machine)
  is the one exception: tell Florion its size first. The weekly clean-up reports
  to him whatever appears in `~`, `~/code` and `~/.agents`.
- Do not install anything globally (brew, `pnpm -g`, `npm -g`, `pip --user`,
  `cargo install`, `go install`…) unless the user asked. A tool needed for good
  belongs in mac-setup's `Brewfile`: say so instead.
- When the task is done, delete what you created in the scratch folder and no
  longer need.

## Project memory: one place, every agent

What an agent learns about a project lives in `~/code/agent-memory/<project>/`
(private repo `cflorion/agent-memory`; `<project>` is the folder name in
`~/code`, e.g. `flot`). `~/code/agent-memory/general/` holds what applies to
every project. Claude Code, Codex and any other agent use the same files, so
Florion can switch agents without losing anything.

- At the start of a task, read `<project>/MEMORY.md` and `general/MEMORY.md`
  (Claude Code loads both by itself) and open the notes they point to when
  they matter.
- Save there, in the turn you learn it, what a later session would otherwise
  have to ask Florion again: decisions, preferences, how things are set up,
  traps. One file per subject with a short frontmatter (`name`, `description`,
  `metadata.type`), plus one line in `MEMORY.md`:
  `- [Title](file.md) — hook`. Update a note rather than adding a duplicate.
- Never write a secret there; write where the secret is kept.
- Do not use a tool's private memory (Codex memories, `~/.claude/projects`)
  for this, and do not commit it into the project's own repository. Changes
  are committed and pushed for you every 15 minutes.

## Florion's machines (Tailscale)

All devices are on one tailnet; reach them as `<name>` or
`<name>.tail4ab57a.ts.net` (e.g. `ssh mac-gloss`). Check with
`tailscale status`. Snapshot of 14 December 2026:

| Tailscale name | What it is |
|---|---|
| `mac-old` | MacBook Pro M1 Max, 64 GB (also its ComputerName/hostname); becomes `mac-retro` when it is reinstalled |
| `mac-gloss` | MacBook Pro M5 Pro, 64 GB, glossy screen (`mac-glossy` until its reinstall on 21 December 2026) |
| `chezion-ovh` | Linux server at OVH |
| `chezion-agent-vault` | Linux server, tagged device |
| `ionphone` | Florion's iPhone |
| `ipad165` | Florion's iPad |
| `boox-tab` | BOOX tablet (Linux) |
| `boox-palma` | BOOX Palma (Linux) |
| `tabultracpro` | BOOX Tab Ultra C Pro (Android) |
| `apple-tv` | Apple TV |

Use these names, not IP addresses, in scripts and docs. When a device is
added or renamed, update this table.
