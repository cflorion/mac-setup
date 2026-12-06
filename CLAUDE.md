# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What This Is

A macOS setup automation repo (cflorion/mac-setup) that configures a fresh Mac from scratch: installs apps via Homebrew/MAS, symlinks dotfiles, applies macOS defaults, and sets up development tools.
When the user ask changes, the goal is to update this macOs setup repo.

## Key Commands

- `make install` — Full setup for a new machine (steps in `INSTALL_STEPS`, then mas last; desktop adds ollama, trackers, somneo-sleep-sync). Run by `run-steps.sh --sudo`: sudo is asked once and kept alive, a failed step does not stop the others, failures are listed at the end
- `make update` — Fast daily update (brew, node, link, flashspace, macos, disabled SketchyBar; desktop adds somneo-sleep-sync)
- `make sync` — Keep the two Macs alike: `git pull --ff-only`, `make update`, then `drift.sh`
- `make drift` — Read-only report of what differs from the repo (Brewfile entries missing, brew packages and App Store apps not in the repo, apps in /Applications installed by hand)
- `make role ROLE=desktop|laptop` — Write this Mac's role to `~/.config/mac-setup/role` (default when absent: laptop)
- `make secrets-export` — Pack secrets (generic list in the script + `~/.config/mac-setup/secrets-extra.txt` + untracked `.env*`/`*.tfvars`/`*.p8`/`*.p12`… of the git repos in `~/code`, optionally keychain signing identities) into an AES-256 encrypted DMG on the Desktop. `make backup` is an alias
- `make secrets-import [DMG=…]` — Restore that DMG without overwriting existing files; skips repos not cloned yet (re-run after cloning). `make restore-ssh` is an alias
- `make link` — Symlink dotfiles only
- `make brew` — Install Homebrew packages only
- `make macos` — Apply all macOS defaults
- `make trackers` — Install the LaunchAgent that opens the private torrent trackers (c411.org, digitalcore.club, gemini-tracker.org, v3x.club, www.yggreborn.org, zxxclub.com) in Safari once a day
- `make eye-break` — Build the EyeBreak menu-bar app (eye breaks) into `~/Applications` and start it at login
- `make msga` — Merge the tracked msga preferences (`dotfiles/msga/settings.json`) into msga's settings; quit msga first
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
- **bootstrap.sh** — Curl-runnable first-time script: asks the machine role (or `MAC_ROLE=`), installs Xcode CLT (waits for the dialog), Homebrew, clones repo, runs `make install`.
- **Machine roles** — Two Macs share this repo: the M1 Max at home (`desktop`) and a MacBook Pro (`laptop`). Home-only targets (`DESKTOP_STEPS`: Somneo, trackers, the Ollama model) run only on the desktop. Anything else installed on one Mac belongs in the Brewfile so `make sync` brings it to the other. The repo is public: never commit secrets, hostnames or machine-specific secret paths (those go in the local `secrets-extra.txt`).
- **macos-defaults.sh** — Runner that sources all modules from `macos/`. Some settings require manual steps (logged to stdout).
- **macos/** — Individual `defaults write` modules: `finder.sh`, `dock.sh`, `keyboard.sh`, `trackpad.sh`, `mission-control.sh`, `desktop.sh`, `control-center.sh`, `pointer.sh`.
- **raycast.sh** — Disables Spotlight shortcuts (freeing Cmd+Space for Raycast), opens extension install URLs, imports the newest Raycast `*.rayconfig` export. Raycast commands bound to keys are **not** in that export: they are AeroSpace bindings in `aerospace.toml` running `open raycast://extensions/…` deeplinks (Meh+I → GitHub *My Issues*; Meh+N → GitHub *Search Issues* prefilled via `fallbackText` with `cflorion/chezion#81`, the "NEXT" issue, which that command resolves to the single issue). Raycast shows "Request to run …" the first time a command is triggered from outside Raycast: answer *Always Run Command* once per command.
- **apps-mas.sh** — Mac App Store installs via `mas`.
- **apps/eye-break/** — EyeBreak, a single-file AppKit menu-bar app (`EyeBreak.swift`, no Xcode project) for 20-20-20 eye breaks: every N minutes (default 20) a full-screen black overlay on every screen counts down N seconds (default 20); Esc/*Passer* skips, *Dans 5 min* snoozes. The menu sets interval and duration (UserDefaults, `io.github.cflorion.eyebreak`) and pauses 1 h or until resumed. Sleep, lock, or 60 s without input restarts the cycle. The menu-bar title shows whole minutes only, so it redraws once a minute (e-ink friendly). `build.sh` compiles with `swiftc`, ad-hoc signs and installs to `~/Applications/EyeBreak.app`; `launchd/com.user.eye-break.plist` starts it at login (quitting from the menu keeps it quit until next login). The break overlay is a non-activating `NSPanel` at `CGShieldingWindowLevel` on every Space and screen (`canHide = false`), re-fronted every second and on Space/app/screen changes: activating EyeBreak would make FlashSpace react and could hide it, so it never activates itself, and it is listed in FlashSpace's `floatingApps` so workspace switches don't hide it.
- **msga-settings.sh** — msga (Slack client, cask `punarinta/msga/msga`, source `punarinta/make-slack-great-again`) keeps its preferences in `~/Library/Application Support/msga/MSGA/settings.json` and rewrites the whole file on save (geometry, recent emoji…), so the tracked subset in `dotfiles/msga/settings.json` is **merged** in with `jq` rather than symlinked; skipped while msga runs (it would overwrite the merge on quit). Secrets stay in the Keychain. The subset is the e-ink setup: Custom light theme (`paletteLight` 4) with a white sidebar and yellow selection, Large font, emoji animation off. `customTheme.sidebarInverted` must stay `true` ("Darker sidebar" checked): false forces a light sidebar to #ededed grey. In the installed build, font size only applies after the Settings dialog's **Save**. To change it, edit msga's Settings, then copy the matching keys from its settings.json into the repo file.
- **installers/** — Vendor `.pkg` installers with no Homebrew cask (e.g. `XWebcamIns220.pkg` for FUJIFILM X Webcam). Installed by the `fuji-webcam` Makefile target via `sudo installer -pkg … -target /`, guarded so it skips when the app already exists.
- **pwa-helium.sh** — Recreates *native* Helium PWA `.app` shortcuts (Google Chat, Google Meet) in `~/Applications/Chromium Apps.localized/` by launching `Helium --app-id=<id>` (same trick as Chrome's `--app-id`, which regenerates the shortcut on disk). Used for Google web apps: they open external links via their parent browser process, bypassing the default browser, so Finicky can't route those clicks — running them *inside* Helium makes their links open in Helium. Each PWA must be installed once via Helium's ⋮ menu > "Install app…" (registers it in the Helium profile); the script regenerates it on re-runs. Installed by `make pwa-helium`. Note: the very first launch after regeneration triggers a Helium "rebuild" cycle that may not open a window — just launch it again.
- **Ditherbuster** — the DASUNG Paperlike agent (anti-dithering, USB control, `ditherbuster`/`dbust` CLI) moved to its own repo, `cflorion/ditherbuster`, cloned at `~/code/ditherbuster`; develop and install it there, not here. Only its AeroSpace float rule (`io.github.cflorion.ditherbuster`) stays in this repo.
- **launchd/** — LaunchAgent templates (`__HOME__` placeholder is substituted at install time). `com.user.trackers-daily.plist` runs `~/.local/bin/trackers-daily` at login and hourly; the script opens the trackers in Safari in the background (`open -g`) at most once a day (stamp in `~/.local/state/trackers-daily/last-run`, not written when offline so the next hour retries; `--force` bypasses it). Visits only count while each site's Safari session stays logged in. `com.user.sketchybar-theme.plist` runs `dark-notify` to reload sketchybar on light/dark switch when the optional bar is enabled by `make sketchybar`.
- **dotfiles/** — Symlinked into `~` and `~/.config/` by `make link`:
  - Hidden files (`.zshrc`, `.gitignore_global`, `.finicky.js`) → `~/`
  - `.gitconfig` is **included**, not symlinked: `~/.gitconfig` is a machine-local file whose `[include]` points at the repo copy, so `git config --global` writes (e.g. the CI runner's `safe.directory`) stay out of the repo. Edit shared settings in `dotfiles/.gitconfig`.
    - `.finicky.js` — Finicky is the system default browser and sends every link to Safari; holding **Shift** while clicking a link in another app sends it to Helium instead (`finicky.getModifierKeys()`, listed first so it also beats the Linear rule). Not ⌘ (Zed and VS Code open links on ⌘-click), ⌥ (⌥-click marks a Slack message unread) or ⌃ (⌃-click is a right-click, and Hyper and Meh both hold ⌃). The key is read when the URL arrives, so the rule relies on Finicky staying resident (`keepRunning`, true by default, set explicitly). Links clicked inside Safari never reach Finicky. In WezTerm, Shift+click is also a selection gesture (it extends the selection), so it is not a reliable way to send a terminal link to Helium.
  - Directories (`nvim/`, `lazygit/`, `sketchybar/`, `atuin/`, `wezterm/`, `karabiner/`, `aerospace/`, `raycast/`) → `~/.config/<name>/`
  - `bin/` → `~/.local/bin/` (custom scripts: `commit`, `pr`, `popina-pdf`, `aerospace-focus-or-open`, `aerospace-workspace-cycle`, `notes-scratch`, `trackers-daily`). Because `~/.local/bin` *is* this directory, installers that write there land in the repo: Claude Code's native installer keeps `claude` here as a symlink to `~/.local/share/claude/versions/<version>` and rewrites it on every auto-update, so it is gitignored.
    - `notes-scratch` — Hyper+N toggles Apple Notes (Antinote replacement): brings the main Notes window, on the `Brouillon` note (created on first run), over the current workspace — floated by the `com.apple.Notes` rule in `aerospace.toml` — so the scratch note syncs to the iPhone through iCloud; pressed while Notes is focused, it hides Notes by parking its windows on the off-bar `Notes` workspace (kept out of `spaces.lua`, like `OBS`). Every time the window is shown it is also pinned to a fixed size (`NOTES_SCRATCH_WIDTH`/`HEIGHT`, default 904×761) and centered on the display it lands on, because Apple Notes has no persistent window-size setting and a freshly launched window opens at its own small default. The resize is split across two engines: JXA (`NSScreen`) computes the centered origin — the only way to reach AppKit's screen geometry — but JXA's own `bounds` setter on a Notes window is a silent no-op, so classic AppleScript's `set bounds of window` applies it. Two other non-obvious constraints: it parks instead of ⌘H-hiding because AeroSpace turns a hidden app's window into a tiling one when it moves to another workspace (a manual ⌘H is handled by unhiding Notes first — `NSRunningApplication.unhide` does not front it); and Apple Notes derives a note's name from its **first line**, so `Brouillon` must stay on line 1.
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
- Manual steps that can't be automated are echoed to stdout as reminders.
- The repo lives at `~/code/mac-setup`.
- Secrets travel only in the encrypted DMG made by `secrets-export.sh` (AirDrop, never iCloud). The legacy `backup/` directory stays gitignored.
- Sketchybar is disabled by default, but its Lua config is preserved. It has C event providers (`helpers/event_providers/`) that compile via `make` — run `make sketchybar` to rebuild and re-enable it after changes.
- macOS defaults modules are sourced (not executed) by `macos-defaults.sh`, so they don't need their own shebang or `set -euo pipefail`.
- The `npm-global` target installs global packages via **pnpm** (`PNPM_HOME=~/Library/pnpm`), despite its name.
- The Raycast config file (`dotfiles/raycast/*.rayconfig`) is a binary export — update it by re-exporting from Raycast, not by hand-editing. `dotfiles/raycast/extensions/` is gitignored: Raycast rewrites it via the `~/.config/raycast` symlink and it is not config.
