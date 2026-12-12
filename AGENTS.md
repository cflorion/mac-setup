# AGENTS.md

This file provides guidance to Codex (Codex.ai/code) when working with code in this repository.

## What This Is

A macOS setup automation repo (cflorion/mac-setup) that configures a fresh Mac from scratch: installs apps via Homebrew/MAS, symlinks dotfiles, applies macOS defaults, and sets up development tools.
When the user ask changes, the goal is to update this macOs setup repo.

## Key Commands

- `make install` — Full setup for a new machine (brew, node, npm-global, link, FlashSpace, disabled SketchyBar, obsidian, macos, raycast, mas, ollama, pwa-helium, eye-break)
- `make update` — Fast daily update (brew, node, link, FlashSpace, macos, disabled SketchyBar)
- `make backup` — Backup SSH keys before formatting
- `make restore-ssh` — Restore SSH keys from most recent backup
- `make link` — Symlink dotfiles only
- `make brew` — Install Homebrew packages only
- `make macos` — Apply all macOS defaults
- `make flashspace` — Stop AeroSpace and start FlashSpace app workspaces plus auxiliary skhd shortcuts
- `make eye-break` — Build the EyeBreak menu-bar app (eye breaks) into `~/Applications` and start it at login
- `make fuji-webcam` — Install FUJIFILM X Webcam from the bundled `.pkg` (no Homebrew cask exists; needs sudo, restart after)
- `make sketchybar` — Build and enable the optional SketchyBar setup
- `make disable-sketchybar` — Stop SketchyBar and its theme watcher without deleting their configuration
- `make uhk-backup` — Snapshot the live UHK Agent user-config into `dotfiles/uhk/uhk-config.json` (commit the diff afterwards)
- `make macos-<module>` — Apply a single module (finder, dock, keyboard, trackpad, mission-control, desktop, control-center, pointer, e-ink)
- `make macos-e-ink` — Apply e-ink display optimizations (font smoothing off, reduce transparency, increase contrast)
- Bootstrap on a fresh Mac: `/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/cflorion/mac-setup/main/bootstrap.sh)"`

## Architecture

- **Makefile** — Orchestrates everything. `make install` is the entry point; individual targets can run independently.
- **Brewfile** — Declarative list of brew formulae, casks, and taps.
- **bootstrap.sh** — Curl-runnable first-time script: installs Xcode CLT, Homebrew, clones repo, runs `make install`.
- **macos-defaults.sh** — Runner that sources all modules from `macos/`. Some settings require manual steps (logged to stdout).
- **macos/** — Individual `defaults write` modules: `finder.sh`, `dock.sh`, `keyboard.sh`, `trackpad.sh`, `mission-control.sh`, `desktop.sh`, `control-center.sh`, `pointer.sh`.
- **raycast.sh** — Disables Spotlight shortcuts (freeing Cmd+Space for Raycast), opens extension install URLs, imports the newest Raycast `*.rayconfig` export. Raycast commands bound to keys are **not** in that export: they are skhd bindings in `skhdrc` running `open raycast://extensions/…` deeplinks (Meh+I → GitHub *My Issues*; Meh+N → GitHub *Search Issues* prefilled via `fallbackText` with `cflorion/ioniontv#81`, the "NEXT" issue, which that command resolves to the single issue). Raycast shows "Request to run …" the first time a command is triggered from outside Raycast: answer *Always Run Command* once per command.
- **apps-mas.sh** — Mac App Store installs via `mas`.
- **apps/eye-break/** — EyeBreak, a single-file AppKit menu-bar app (`EyeBreak.swift`, no Xcode project) for 20-20-20 eye breaks: every N minutes (default 20) a full-screen black overlay on every screen counts down N seconds (default 20); Esc/*Passer* skips, *Dans 5 min* snoozes. The menu sets interval and duration (UserDefaults, `io.github.cflorion.eyebreak`) and pauses 1 h or until resumed. Sleep, lock, or 60 s without input restarts the cycle. The menu-bar title shows whole minutes only, so it redraws once a minute (e-ink friendly). `build.sh` compiles with `swiftc`, ad-hoc signs and installs to `~/Applications/EyeBreak.app`; `launchd/com.user.eye-break.plist` starts it at login (quitting from the menu keeps it quit until next login). The break overlay is a non-activating `NSPanel` at `CGShieldingWindowLevel` on every Space and screen (`canHide = false`), re-fronted every second and on Space/app/screen changes: activating EyeBreak would make FlashSpace react and could hide it, so it never activates itself, and it is listed in FlashSpace's `floatingApps` so workspace switches don't hide it.
- **installers/** — Vendor `.pkg` installers with no Homebrew cask (e.g. `XWebcamIns220.pkg` for FUJIFILM X Webcam). Installed by the `fuji-webcam` Makefile target via `sudo installer -pkg … -target /`, guarded so it skips when the app already exists.
- **pwa-helium.sh** — Recreates *native* Helium PWA `.app` shortcuts (Google Chat, Google Meet) in `~/Applications/Chromium Apps.localized/` by launching `Helium --app-id=<id>` (same trick as Chrome's `--app-id`, which regenerates the shortcut on disk). Used for Google web apps: they open external links via their parent browser process, bypassing the default browser, so Finicky can't route those clicks — running them *inside* Helium makes their links open in Helium. Each PWA must be installed once via Helium's ⋮ menu > "Install app…" (registers it in the Helium profile); the script regenerates it on re-runs. Installed by `make pwa-helium`. Note: the very first launch after regeneration triggers a Helium "rebuild" cycle that may not open a window — just launch it again.
- **launchd/** — LaunchAgent templates (`__HOME__` placeholder is substituted at install time). `com.user.sketchybar-theme.plist` runs `dark-notify` to reload sketchybar on light/dark switch when the optional bar is enabled by `make sketchybar`.
- **dotfiles/** — Symlinked into `~` and `~/.config/` by `make link`:
  - Hidden files (`.zshrc`, `.gitignore_global`, `.finicky.js`) → `~/`
  - `.gitconfig` is **included**, not symlinked: `~/.gitconfig` is a machine-local file whose `[include]` points at the repo copy, so `git config --global` writes (e.g. the CI runner's `safe.directory`) stay out of the repo. Edit shared settings in `dotfiles/.gitconfig`.
    - `.finicky.js` — Finicky is the system default browser and sends every link to Safari; holding **Shift** while clicking a link in another app sends it to Helium instead (`finicky.getModifierKeys()`, listed first so it also beats the Linear rule). Not ⌘ (Zed and VS Code open links on ⌘-click), ⌥ (⌥-click marks a Slack message unread) or ⌃ (⌃-click is a right-click, and Hyper and Meh both hold ⌃). The key is read when the URL arrives, so the rule relies on Finicky staying resident (`keepRunning`, true by default, set explicitly). Links clicked inside Safari never reach Finicky. In WezTerm, Shift+click is also a selection gesture (it extends the selection), so it is not a reliable way to send a terminal link to Helium.
  - Directories (`nvim/`, `lazygit/`, `sketchybar/`, `atuin/`, `wezterm/`, `karabiner/`, `flashspace/`, `skhd/`, `aerospace/`, `raycast/`) → `~/.config/<name>/`; `aerospace/` is retained only as a disabled rollback config.
  - `bin/` → `~/.local/bin/` (custom scripts: `commit`, `pr`, `popina-pdf`, `flashspace-maximize`, `Codex`)
    - `flashspace-maximize` — Runs after each FlashSpace switch and fills the focused standard window through macOS Accessibility. It uses the visible display frame instead of macOS native fullscreen, so it never creates a native Space.
    - `flashspace-yazi-focus-or-open` — Hyper+F raises an existing `Yazi:` WezTerm window through macOS Accessibility or opens a new one. It has no separate workspace because FlashSpace manages whole applications.
  - `starship.toml` → `~/.config/starship.toml`
  - `zed/settings.json` → `~/.config/zed/settings.json` (only settings, not full dir)
  - `sublime-text/` → `~/Library/Application Support/Sublime Text/Packages/User/`
  - `obsidian/` → copied (not symlinked) to iCloud vault to avoid sync issues
  - `uhk/uhk-config.json` → **not** symlinked: the Ultimate Hacking Keyboard user-config export, re-imported manually via UHK Agent (like the Raycast export). See `dotfiles/uhk/README.md`.
- **documents/** — Templates (e.g. Typst) copied to `~/templates/` by `make link`.

## Git Workflow

- **No pull requests.** Every change is committed directly on `main` and pushed to `origin/main` at the end of the task, without the user having to ask. Do not create feature branches or open PRs; if work was done on another branch (e.g. a branch imposed by the session), integrate it into `main` (fast-forward or cherry-pick) and push `main`.
- Keep commits small and descriptive (Conventional Commits style: `feat(scope): …`, `fix(scope): …`).

## Conventions

- All shell scripts use `set -euo pipefail`.
- Manual steps that can't be automated go through `manual-step.sh` (`manual_step` in macos modules), never a plain echo: under `run-steps.sh`/`make sync`/bootstrap they are collected (env `MAC_SETUP_MANUAL_STEPS`) and printed once, deduplicated, at the very end. Automate a setting when possible, and only remind when a check shows it is still wrong.
- The repo lives at `~/code/mac-setup`.
- Backup directory (`backup/`) is gitignored and contains SSH key snapshots.
- Sketchybar is disabled by default, but its Lua config is preserved. It has C event providers (`helpers/event_providers/`) that compile via `make` — run `make sketchybar` to rebuild and re-enable it after changes.
- macOS defaults modules are sourced (not executed) by `macos-defaults.sh`, so they don't need their own shebang or `set -euo pipefail`.
- The `npm-global` target installs global packages via **pnpm** (`PNPM_HOME=~/Library/pnpm`), despite its name.
- FlashSpace is the workspace manager. Its JSON files define one application per virtual workspace and require no native Space creation. Window filling and Yazi focus use macOS Accessibility, with no Yabai dependency. Keep SIP enabled. The disabled AeroSpace config remains available for rollback.
- The Raycast config file (`dotfiles/raycast/*.rayconfig`) is a binary export — update it by re-exporting from Raycast, not by hand-editing. `dotfiles/raycast/extensions/` is gitignored: Raycast rewrites it via the `~/.config/raycast` symlink and it is not config.
