# mac-setup

Automated configuration of my Mac: installs apps, applies my macOS
settings, and symlinks all my config files (dotfiles) — so a fresh Mac is
ready in one command.

---

## 🚀 Install on a fresh Mac

A single line to paste in Terminal:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/cflorion/mac-setup/main/bootstrap.sh)"
```

It asks this Mac's name: **retro** (the M1 Max at home), **gloss** or **mat**
(after the screen),
installs the Command Line Tools + Homebrew, clones this repo into
`~/code/mac-setup`, then runs `make install` (everything else). A failed step
does not stop the others: they are listed at the end, to re-run one by one.

### Moving to a new Mac

1. On the old Mac: `make secrets-export` packs SSH keys, signing keys and the
   untracked `.env` files of `~/code` into an AES-256 encrypted disk image on
   the Desktop (you choose its password). Machine-specific extra paths go in
   `~/.config/mac-setup/secrets-extra.txt` (local, never committed).
2. AirDrop the image to the new Mac. Never put it in iCloud Drive.
3. On the new Mac: run the bootstrap line above, then
   `make secrets-import`. Secrets of repos not cloned yet are skipped: clone
   them, then run it again. Delete the image on both Macs afterwards.

### Two Macs, one setup

The repo is the single source of truth. When you install or remove an app on
one Mac, put it in the `Brewfile` (or `apps-mas.sh`), commit, and run
`make sync` on the other Mac. `make drift` lists what differs from the repo.

Each Mac is named after its screen and called `mac-NAME` on the network:
`mac-retro` (the M1 Max at home, still `mac-old` until it is reinstalled), `mac-gloss` (glossy screen) and `mac-mat`
(nano-texture screen). `make name NAME=…` sets it, with the role that goes
with it in `~/.config/mac-setup/role`: `desktop` for retro, `laptop` for the
others (`make role ROLE=…` overrides it). The role keeps home-only jobs on one
Mac: the Somneo sync. The daily trackers visit runs on Glossy only. Old also stays reachable
after a restart, before anyone logs in (`make always-on`: Tailscale as a
system daemon, FileVault off). It never sleeps; only its display turns off,
after 2 minutes idle or as soon as a Screens session ends.

> Some settings require a manual step. They are gathered, without duplicates,
> in one **⚠️ To do by hand** list printed at the very end of `make install`,
> `make update` and `make sync`: only the end of the output needs reading.

---

## 🛠️ Commands (`make`)

### Daily
| Command | Effect |
|---|---|
| `make sync` | Pull the repo, apply it (`make update`), then show the drift |
| `make update` | Fast update: Homebrew, Node, dotfiles, macOS settings |
| `make drift` | List apps installed here but not in the repo, and the reverse |
| `make name NAME=retro\|gloss\|mat` | Name this Mac (and set its role) |
| `make role ROLE=desktop\|laptop` | Override this Mac's role |
| `make secrets-export` | Pack the secrets into an encrypted image for a new Mac |
| `make secrets-import` | Restore them from that image (`DMG=…` to pick one) |

### Full install
| Command | Effect |
|---|---|
| `make install` | Install everything (fresh machine) — runs all the blocks below |

### Block by block (useful to re-run a single part)
| Command | Effect |
|---|---|
| `make brew` | Install the apps listed in `Brewfile` |
| `make mas` | Install Mac App Store apps |
| `make node` | Install Node.js LTS (via fnm) |
| `make npm-global` | Install global packages (via pnpm) |
| `make link` | Symlink dotfiles into `~` and `~/.config/` |
| `make macos` | Apply all macOS settings |
| `make macos-<module>` | Apply a single setting (see the list below) |
| `make raycast` | Configure Raycast (frees Cmd+Space, imports the config) |
| `make orbstack` | OrbStack at login: the engine alone, without any icon, on Gloss; the app elsewhere |
| `make cleanshot` | CleanShot X: screenshots go straight to the clipboard, without an overlay |
| `make skhd` | (Re)start skhd, the global shortcuts of `dotfiles/skhd/skhdrc` (Hyper+letter apps) |
| `make trackers` | Open the private trackers once a day (Glossy only; removes the agent elsewhere) |
| `make somneo-sleep-sync` | Mirror the iPhone Sleep wake time to a Philips Somneo (desktop only) |

`make macos-<module>` modules:
`finder` · `dock` · `keyboard` · `trackpad` · `mission-control` · `desktop` ·
`control-center` · `pointer`

The DASUNG Paperlike agent lives in its own repository,
[cflorion/ditherbuster](https://github.com/cflorion/ditherbuster), cloned in
`~/code/ditherbuster` and installed from there (`make install-control`).
The general install/update targets do not enable it. See its documentation
for hardware evidence and returning to the official client.

### Philips Somneo wake-time sync

`make somneo-sleep-sync` installs a LaunchAgent that watches the Sleep Focus
schedule synced from the iPhone to this Mac. For a wake time of 08:00, it sets
Somneo profile 1 to ring at 07:55 with a 25-minute sunrise, so the light starts
at 07:30. The iPhone alarm is never changed and remains the fallback.

The Somneo alarm is programmed for the next occurrence only. Before writing,
the helper requires a wake boundary between 10 minutes and 36 hours away,
identifies an HF367x on the local network, and verifies the alarm by reading it
back. Its saved state is updated only after that verification succeeds. The
existing Somneo sound choice is preserved.

On first install, add `~/Applications/Somneo Sleep Sync.app` in **System
Settings → Privacy & Security → Full Disk Access**. macOS requires this explicit
consent to read the protected Focus schedule. The small background app reads
only that file and exports only the next wake timestamp—not the Focus database.
The unprivileged, auditable Python script handles the network and alarm logic.

Useful diagnostics:

```bash
somneo-sleep-sync --dry-run
somneo-sleep-sync --status
tail -f ~/Library/Logs/somneo-sleep-sync.log
```

This relies on macOS' private `Assertions.json` representation of synced Focus
schedules, so a future macOS update may require adapting the parser. Failure is
safe: the helper logs an error and leaves the independent iPhone alarm intact.

---

## 📂 Layout

```
mac-setup/
├── Makefile              # Entry point: all the commands above
├── bootstrap.sh          # First-install script (run via curl)
├── Brewfile              # Homebrew apps (formulae + casks)
│
├── apps-mas.sh           # Mac App Store apps (via `mas`)
├── macos-defaults.sh     # Runs every module in macos/
├── raycast.sh            # Raycast config
├── run-steps.sh          # Runs install/update steps, keeps going, lists failures
├── drift.sh              # Differences between this Mac and the repo
├── secrets-export.sh     # Secrets -> encrypted disk image
├── secrets-import.sh     # Encrypted disk image -> secrets
│
├── macos/                # macOS settings, one file per domain
│   ├── finder.sh         # Finder
│   ├── dock.sh           # Dock + hot corners
│   ├── keyboard.sh       # Keyboard (key repeat, accents…)
│   ├── trackpad.sh       # Trackpad
│   ├── mission-control.sh
│   ├── desktop.sh        # Desktop
│   ├── control-center.sh # Control Center / menu bar
│   └── pointer.sh        # Pointer + accessibility
│
├── dotfiles/             # Configs symlinked by `make link`
│   ├── .zshrc            # → ~/            (dotfiles into the home dir)
│   ├── .gitconfig        # included by ~/.gitconfig
│   ├── nvim/             # → ~/.config/nvim/    (Neovim / LazyVim)
│   ├── wezterm/          # → ~/.config/wezterm/ (terminal)
│   ├── skhd/             # → ~/.config/skhd/ (global hotkeys)
│   ├── karabiner/        # → ~/.config/karabiner/ (key remaps, e.g. Hyper)
│   ├── atuin/ lazygit/ zed/ starship.toml …
│   ├── bin/              # → ~/.local/bin/  (scripts: commit, pr, trackers-daily…)
│   ├── raycast/          # Raycast config export (*.rayconfig)
│   └── msga/             # msga prefs: e-ink theme, font (merged by `make msga`)
│
├── apps/eye-break/       # EyeBreak: menu-bar app for eye breaks, mac-mat only (`make eye-break`)
├── launchd/              # LaunchAgents (e.g. daily trackers in Safari, Somneo sync)
├── wallpapers/           # Wallpapers
│
├── shortcuts.md          # All my keyboard shortcuts (Karabiner, Raycast, WezTerm…)
└── CLAUDE.md             # Notes for the AI assistant working on this repo
```

> Secrets never go into this public repo: they travel in the encrypted image
> made by `make secrets-export`.

---

## 📖 Going further

- **[shortcuts.md](shortcuts.md)** — the full list of my keyboard shortcuts.
- **[CLAUDE.md](CLAUDE.md)** — detailed architecture and repo conventions.
