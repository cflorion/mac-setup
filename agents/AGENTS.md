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
- Do not install anything globally (brew, `pnpm -g`, `npm -g`, `pip --user`,
  `cargo install`, `go install`…) unless the user asked. A tool needed for good
  belongs in mac-setup's `Brewfile`: say so instead.
- When the task is done, delete what you created in the scratch folder and no
  longer need.

## Florion's machines (Tailscale)

All devices are on one tailnet; reach them as `<name>` or
`<name>.tail4ab57a.ts.net` (e.g. `ssh mac-glossy`). Check with
`tailscale status`. Snapshot of 14 December 2026:

| Tailscale name | What it is |
|---|---|
| `mac-old` | MacBook Pro M1 Max, 64 GB (also its ComputerName/hostname) |
| `mac-glossy` | the other Mac (macOS) |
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
