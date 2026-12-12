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
