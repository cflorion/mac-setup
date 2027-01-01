DOTFILES_DIR := $(shell pwd)/dotfiles
CONFIG_DIR := $(HOME)/.config

# This Mac's name (retro, gloss, mat; the M1 Max is
# still old until it is reinstalled: see machine-name.sh), set by bootstrap.sh
# or `make name`, which also writes the role that goes with it.
# This Mac's role, read from a local file written by `make name` or `make role`:
#   desktop  a home Mac: takes builds, gets the signing keys
#   laptop   a travelling Mac (default): does not
# Jobs only one Mac may run do not follow the role but the list in posts.txt.
ROLE_FILE := $(HOME)/.config/mac-setup/role
ROLE ?= $(shell cat "$(ROLE_FILE)" 2>/dev/null || echo laptop)

# Steps of `make install`, run in order by run-steps.sh, which keeps going when
# one fails and lists the failures at the end. The App Store
# apps are only checked, last: make mas needs a manual sign-in and downloads
# Xcode (several GB).
INSTALL_STEPS := retired machine-name brew always-on open-pdf-studio node npm-global link caps-off secrets projects orbstack agents skhd macos cleanshot raycast wezterm eye-break msga runnerbar ditherbuster runners runners-watch cleanup automations safari-webapps claude-mods trackers sim-crash-dismiss somneo-sleep-sync
UPDATE_STEPS := retired brew node link caps-off secrets projects orbstack agents skhd macos cleanshot eye-break ditherbuster runners-watch automations safari-webapps claude-mods trackers sim-crash-dismiss somneo-sleep-sync

# The tracker visits run on Glossy only, by name, not role (Florion's choice,
# 2026-12-14): `make trackers` installs the agent there and removes it elsewhere.
TRACKERS_MAC := gloss

# CI jobs boot iOS simulators all day on the home Macs: SimCrashDismiss closes their
# crash dialogs there and is removed elsewhere.
SIM_CRASH_DISMISS_MACS := old retro gloss

# EyeBreak (eye breaks) belongs on Mat only and is removed elsewhere (Florion's
# choice, 2026-12-22).
EYE_BREAK_MAC := mat

.PHONY: vm-setup vm-test vm-again all install update sync drift leave projects orbstack secrets secrets-push secrets-identities secrets-signing secrets-key name machine-name always-on mas-check role posts move retired link agents brew open-pdf-studio npm-global mas macos node raycast cleanshot sim-crash-dismiss backup restore-ssh secrets-export secrets-import skhd wezterm trackers eye-break msga somneo-sleep-sync somneo-install safari-webapps claude-mods \
	runnerbar ditherbuster runners runners-on runners-off runners-status runners-watch runners-watch-show cleanup cleanup-report cleanup-apply cleanup-auto automations caps-off \
	macos-finder macos-dock macos-keyboard macos-trackpad macos-mission-control macos-desktop macos-control-center macos-pointer macos-safari macos-crash-reporter macos-icloud macos-dns macos-e-ink

all: install

# Full setup for a new machine (asks for the sudo password once)
install:
	@echo "==> Installing $$(./machine-name.sh get | sed 's/^/mac-/;s/$$/, /')a $(ROLE) Mac"
	@./run-steps.sh --sudo "Setup" $(INSTALL_STEPS) mas-check

# Fast update for daily use
update:
	@./run-steps.sh "Update" $(UPDATE_STEPS)

# Keep both Macs alike: pull the repo, apply it, then report what differs.
# Re-invokes make so a pulled Makefile is the one that runs.
sync:
	@echo "==> Pulling mac-setup..."
	@git pull --ff-only || echo "  ⚠️  Pull skipped (local changes or diverged branch); applying the current checkout."
	@export MAC_SETUP_MANUAL_STEPS="$$(mktemp)"; \
		$(MAKE) --no-print-directory update; status=$$?; \
		./drift.sh; \
		./manual-step.sh --show; exit $$status

# Try the whole installation in a virtual Mac, nothing changes on this one
# (tests/vm/install-vm.sh): vm-setup once, vm-test in a brand new Mac, vm-again
# over the last one. VM_NAME=retro|gloss|mat, REF=commit or branch.
vm-setup:
	@./tests/vm/install-vm.sh setup

vm-test:
	@./tests/vm/install-vm.sh run $(REF)

vm-again:
	@./tests/vm/install-vm.sh again $(REF)

# Read-only report: apps installed here but not in the repo, and the reverse
drift:
	@./drift.sh

# Secrets vault (secrets/vault.sh, private repo cflorion/mac-secrets, age):
# secrets restores what this Mac's role needs, secrets-push sends this Mac's
# secrets, secrets-identities adds the keychain's code-signing identities,
# secrets-signing lets builds use them on this Mac (asks its password),
# secrets-key puts the vault key in Apple Passwords (once, by hand).
secrets:
	@echo "==> Restoring secrets from the vault..."
	@bash ./secrets/vault.sh pull

secrets-push:
	@bash ./secrets/vault.sh push

secrets-identities:
	@bash ./secrets/vault.sh identities

# Once per Mac: builds may use the signing keys without a window each time.
secrets-signing:
	@bash ./secrets/vault.sh signing

secrets-key:
	@bash ./secrets/vault-key.sh

# Clone the active projects and install the background jobs each one owns,
# by role (projects.sh). FORCE=1 reinstalls them.
projects:
	@echo "==> Projects and their background jobs..."
	@bash ./projects.sh

# OrbStack always on and out of sight, on every Mac: the engine without the app
orbstack:
	@./orbstack.sh

# Before erasing this Mac: saves unpushed work of private repos on GitHub,
# then says "Tu peux effacer ce Mac" or lists what exists only here.
leave:
	@./leave.sh

# Name this Mac (retro | gloss | mat): writes the name and its role, and renames
# the Mac mac-NAME (asks for the sudo password)
name:
	@./machine-name.sh set "$(NAME)"

# Give the Mac its saved name again (step of make install)
machine-name:
	@./machine-name.sh apply

# Old only: Tailscale as a system daemon, FileVault off, restart after a power
# cut, so the home Mac stays reachable after a restart (always-on.sh)
always-on:
	@./always-on.sh

# Override the role that `make name` set: make role ROLE=desktop | make role ROLE=laptop
role:
	@case "$(ROLE)" in desktop|laptop) ;; *) echo "ROLE must be desktop or laptop" >&2; exit 1;; esac
	@mkdir -p "$(dir $(ROLE_FILE))"
	@echo "$(ROLE)" > "$(ROLE_FILE)"
	@echo "==> This Mac is now a $(ROLE) Mac ($(ROLE_FILE))"

# Jobs that exactly one Mac holds (posts.txt). Move one, from the Mac that
# holds it: make move JOB=tpe TO=gloss
posts:
	@./posts.sh list

move:
	@./posts.sh move "$(JOB)" "$(TO)"

# Remove tools the repo dropped (Finicky), on this Mac and, through make sync,
# on the other one: brew bundle never uninstalls.
retired:
	@bash ./retired.sh

brew:
	@echo "==> Installing from Brewfile..."
	@brew bundle --file Brewfile

# Install Open PDF Studio — no Homebrew cask; downloads the latest DMG from GitHub
# releases through the public API (no gh sign-in needed on a fresh Mac).
open-pdf-studio:
	@if [ -d "/Applications/Open PDF Studio.app" ]; then \
		echo "==> Open PDF Studio already installed, skipping"; \
	else \
		set -e; echo "==> Downloading Open PDF Studio..."; \
		url=$$(curl -fsSL https://api.github.com/repos/OpenAEC-Foundation/open-pdf-studio/releases/latest \
			| jq -r '.assets[] | select(.name | endswith("universal.dmg")) | .browser_download_url' | head -1); \
		[ -n "$$url" ] || { echo "  No universal DMG in the latest release"; exit 1; }; \
		curl -fsSL "$$url" -o /tmp/open-pdf-studio.dmg; \
		VOLUME=$$(mktemp -d); \
		hdiutil attach /tmp/open-pdf-studio.dmg -nobrowse -readonly -quiet -mountpoint "$$VOLUME"; \
		cp -R "$$VOLUME/Open PDF Studio.app" /Applications/; \
		hdiutil detach "$$VOLUME" -quiet; \
		rm /tmp/open-pdf-studio.dmg; \
	fi

node:
	@echo "==> Installing Node.js LTS via fnm..."
	@eval "$$(fnm env)" && fnm install --lts && fnm default lts-latest

npm-global:
	@echo "==> Installing global npm packages..."
	@mkdir -p "$(HOME)/Library/pnpm"
	@PNPM_HOME="$(HOME)/Library/pnpm" PATH="$(HOME)/Library/pnpm/bin:$(PATH)" pnpm add -g @popina/cli @openai/codex

mas:
	@echo "==> Installing App Store apps..."
	@bash ./apps-mas.sh

# Only names the missing ones (last step of make install, see apps-mas.sh)
mas-check:
	@bash ./apps-mas.sh --check

macos:
	@echo "==> Applying macOS defaults..."
	@bash ./macos-defaults.sh

macos-finder:
	@bash -euo pipefail -c 'source ./macos/finder.sh && killall Finder || true'

macos-dock:
	@bash -euo pipefail -c 'source ./macos/dock.sh && killall Dock || true'

macos-keyboard:
	@bash -euo pipefail -c 'source ./macos/keyboard.sh'

macos-trackpad:
	@bash -euo pipefail -c 'source ./macos/trackpad.sh'

macos-mission-control:
	@bash -euo pipefail -c 'source ./macos/mission-control.sh && killall Dock || true'

macos-desktop:
	@bash -euo pipefail -c 'source ./macos/desktop.sh && killall Finder || true'

macos-control-center:
	@bash -euo pipefail -c 'source ./macos/control-center.sh && killall SystemUIServer || true'

macos-pointer:
	@bash -euo pipefail -c 'source ./macos/pointer.sh'

macos-safari:
	@bash -euo pipefail -c 'source ./macos/safari.sh'

macos-crash-reporter:
	@bash -euo pipefail -c 'source ./macos/crash-reporter.sh'

macos-icloud:
	@bash -euo pipefail -c 'source ./macos/icloud.sh'

macos-dns:
	@bash -euo pipefail -c 'manual_step() { ./manual-step.sh "$$@"; }; source ./macos/dns.sh'

macos-e-ink:
	@bash -euo pipefail -c 'source ./macos/e-ink.sh && killall Finder || true'

raycast:
	@echo "==> Configuring Raycast..."
	@bash ./raycast.sh

# CleanShot X copies each screenshot to the clipboard, without its overlay
cleanshot:
	@bash ./cleanshot.sh

# skhd runs the global shortcuts of dotfiles/skhd/skhdrc: Hyper+letter opens an
# app filling the screen (app-fullscreen, Hyper+F = Finder), Raycast GitHub commands. Needs
# the permission to control other apps: app-control.sh guides through it. FlashSpace, which held Hyper+letter until
# 2026-12-07, is stopped here if it is still around.
skhd: link
	@echo "==> Starting skhd..."
	@launchctl bootout gui/$$(id -u)/com.user.flashspace 2>/dev/null || true
	@/bin/rm -f "$(HOME)/Library/LaunchAgents/com.user.flashspace.plist"
	@osascript -e 'tell application "FlashSpace" to quit' >/dev/null 2>&1 || true
	@./skhd-service.sh
	@sleep 2; ./app-control.sh skhd


# Smart symlink: dotfiles/.* -> ~, dotfiles/<dir> -> ~/.config/<dir>
link:
	@echo "==> Linking dotfiles..."
	@mkdir -p $(CONFIG_DIR)
	@mkdir -p $(HOME)/.local
	@# Link hidden files (e.g. .zshrc) to HOME
	@find $(DOTFILES_DIR) -maxdepth 1 -name ".*" \
		-not -name "." -not -name ".." -not -name ".git" -not -name ".gitconfig" -not -name ".DS_Store" \
		-exec ln -sfnv {} $(HOME)/ \;
	@# ~/.gitconfig is a local file that includes the repo's: `git config --global`
	@# (e.g. the CI runner's safe.directory) then writes there, not into the repo.
	@if [ -L $(HOME)/.gitconfig ] || [ ! -e $(HOME)/.gitconfig ]; then \
		/bin/rm -f $(HOME)/.gitconfig; \
		printf '[include]\n\tpath = %s/.gitconfig\n' "$(DOTFILES_DIR)" > $(HOME)/.gitconfig; \
		echo "  Created $(HOME)/.gitconfig (includes $(DOTFILES_DIR)/.gitconfig)"; \
	elif ! grep -qF "$(DOTFILES_DIR)/.gitconfig" $(HOME)/.gitconfig; then \
		git config --file $(HOME)/.gitconfig --add include.path "$(DOTFILES_DIR)/.gitconfig"; \
		echo "  Included $(DOTFILES_DIR)/.gitconfig in $(HOME)/.gitconfig"; \
	fi
	@# Link starship.toml to ~/.config/starship.toml (special case: file, not directory)
	@ln -sfnv $(DOTFILES_DIR)/starship.toml $(CONFIG_DIR)/starship.toml
	@# Link zed/settings.json only (preserve Zed's own extensions, keymap, etc.)
	@mkdir -p $(CONFIG_DIR)/zed
	@ln -sfnv $(DOTFILES_DIR)/zed/settings.json $(CONFIG_DIR)/zed/settings.json
	@# Link directories to ~/.config/ (except bin/ and zed/, handled here and above)
	@for dir in $(DOTFILES_DIR)/*/; do \
		name=$$(basename "$$dir"); \
		if [ "$$name" = "zed" ]; then \
			continue; \
		elif [ "$$name" = "bin" ]; then \
			if [ -d "$(HOME)/.local/bin" ] && [ ! -L "$(HOME)/.local/bin" ]; then \
				echo "  Moving the existing $(HOME)/.local/bin aside to $(HOME)/.local/bin.bak"; \
				mv "$(HOME)/.local/bin" "$(HOME)/.local/bin.bak"; \
				if [ -L "$(HOME)/.local/bin.bak/claude" ] && [ ! -e "$$dir/claude" ]; then \
					cp -P "$(HOME)/.local/bin.bak/claude" "$$dir/claude"; \
				fi; \
			fi; \
			echo "  Linking $$dir -> $(HOME)/.local/bin"; \
			ln -sfnv "$$dir" "$(HOME)/.local/bin"; \
		else \
			target="$(CONFIG_DIR)/$$name"; \
			if [ -d "$$target" ] && [ ! -L "$$target" ]; then \
				echo "  Backing up $$target -> $$target.bak"; \
				mv "$$target" "$$target.bak"; \
			fi; \
			ln -sfnv "$$dir" "$$target"; \
		fi; \
	done

# AI agents: one shared rule file, agents/AGENTS.md, their built-in sandboxes on
# (each tool keeps its own folder), and one shared memory.
agents:
	@echo "==> AI agents: shared rules and built-in sandboxes..."
	@bash ./agents/agents-home.sh
	@echo "==> Wiring the shared agent memory (~/code/agent-memory)..."
	@bash ./agents/agent-memory.sh
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/io.github.cflorion.agent-memory-sync.plist > $(HOME)/Library/LaunchAgents/io.github.cflorion.agent-memory-sync.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.agent-memory-sync.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.agent-memory-sync.plist

# Install WezTerm login helpers
# Reuses a responsive mux server, or cleans stale unix-domain sockets before
# daemonizing a new one at login. This avoids both disrupting a live mux and
# the "after spawning server failed to connect" boot-time race notification.
wezterm:
	@echo "==> Installing WezTerm login helpers..."
	@mkdir -p $(HOME)/Library/LaunchAgents
	@# Migrate: remove old socket-cleaner-only agent if present
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.wezterm-clean-socket.plist 2>/dev/null || true
	@/bin/rm -f $(HOME)/Library/LaunchAgents/com.user.wezterm-clean-socket.plist
	@# Install mux-server agent (reuse live mux, otherwise clean stale sockets and start it)
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.wezterm-mux-server.plist > $(HOME)/Library/LaunchAgents/com.user.wezterm-mux-server.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.wezterm-mux-server.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.wezterm-mux-server.plist
	@echo "  WezTerm mux server registered!"

# Open the private torrent trackers in Safari once a day (keeps accounts active).
# The agent fires at login and hourly; the script's daily stamp makes it act once.
# Glossy only (TRACKERS_MAC): on any other Mac this removes the agent.
trackers:
	@mkdir -p $(HOME)/Library/LaunchAgents
	@# Migrate: remove the hand-installed agent if present
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.trackers-daily.plist 2>/dev/null || true
	@/bin/rm -f $(HOME)/Library/LaunchAgents/io.github.cflorion.trackers-daily.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist 2>/dev/null || true
	@if [ "$$(./machine-name.sh get)" = "$(TRACKERS_MAC)" ]; then \
		echo "==> Installing daily trackers opener (mac-$(TRACKERS_MAC))..."; \
		sed "s|__HOME__|$(HOME)|g" launchd/com.user.trackers-daily.plist > $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist; \
		launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist; \
		echo "  Trackers opener registered! Stay logged in to each site in Safari."; \
	else \
		/bin/rm -f $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist; \
		echo "==> Trackers opener: mac-$(TRACKERS_MAC) only, not installed here"; \
	fi

# SimCrashDismiss (apps/sim-crash-dismiss): closes the "quit unexpectedly"
# dialogs of iOS Simulator processes, keeps those of real Mac apps. SIM_CRASH_DISMISS_MACS only;
# removed elsewhere. Needs Accessibility, asked again after each rebuild.
sim-crash-dismiss:
	@mkdir -p $(HOME)/Library/LaunchAgents
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.sim-crash-dismiss.plist 2>/dev/null || true
	@if [ -n "$(filter $(SIM_CRASH_DISMISS_MACS),$(shell ./machine-name.sh get))" ]; then \
		echo "==> Installing SimCrashDismiss..."; \
		bash ./apps/sim-crash-dismiss/build.sh; \
		sed "s|__HOME__|$(HOME)|g" launchd/io.github.cflorion.sim-crash-dismiss.plist > $(HOME)/Library/LaunchAgents/io.github.cflorion.sim-crash-dismiss.plist; \
		launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.sim-crash-dismiss.plist; \
		sleep 3; \
		if [ -e $(HOME)/.local/state/sim-crash-dismiss/untrusted ]; then \
			./manual-step.sh "SimCrashDismiss needs Accessibility" "$$(./app-control.sh pane): allow SimCrashDismiss (in ~/Applications), for the whole Mac"; \
		fi; \
	else \
		/bin/rm -f $(HOME)/Library/LaunchAgents/io.github.cflorion.sim-crash-dismiss.plist; \
		/bin/rm -rf $(HOME)/Applications/SimCrashDismiss.app; \
		echo "==> SimCrashDismiss: $(SIM_CRASH_DISMISS_MACS) only, not installed here"; \
	fi

# RunnerBar (cflorion/runnerbar): ONE menu-bar app + floating badge for every
# GitHub Actions runner on this Mac. Each producer registers a source in
# ~/.runnerbar/sources.d; the old one-app-per-project agents are removed.
RUNNERBAR_DIR := $(HOME)/code/runnerbar
OLD_RUNNERBARS := com.chezion.runnerbar io.github.cflorion.boox-linux.runnerbar dev.runnerbar.app
runnerbar:
	@echo "==> Installing RunnerBar (one app for every project's runners)..."
	@[ -d "$(RUNNERBAR_DIR)/.git" ] || gh repo clone cflorion/runnerbar "$(RUNNERBAR_DIR)"
	@git -C "$(RUNNERBAR_DIR)" pull --ff-only -q || true
	@for old in $(OLD_RUNNERBARS); do \
		launchctl bootout gui/$$(id -u)/$$old 2>/dev/null || true; \
		/bin/rm -f "$(HOME)/Library/LaunchAgents/$$old.plist"; \
	done
	@RUNNERBAR_LAUNCHD_LABEL=io.github.cflorion.runnerbar RUNNERBAR_NAME=Runners RUNNERBAR_LANGUAGE=fr \
		"$(RUNNERBAR_DIR)/scripts/runnerbar.sh" install
	@# The ioniontv pool (desktop only, from the ioniontv repo; its files keep the old chezion paths) keeps its state file.
	@if [ -f "$(HOME)/.chezion/mac-runners/scripts/runnerbar-control.sh" ]; then \
		"$(RUNNERBAR_DIR)/scripts/runnerbar.sh" register ioniontv ioniontv \
			"$(HOME)/.chezion/vue-runners.json" "$(HOME)/.chezion/mac-runners/scripts/runnerbar-control.sh"; \
	fi

# Ditherbuster (cflorion/ditherbuster): the DASUNG Paperlike agent, on every
# Mac. Control mode, because the Paperlike 253 shows no image unless a host
# sends its USB keepalive every few seconds (seen on mac-gloss, 2026-12-17).
DITHERBUSTER_DIR := $(HOME)/code/ditherbuster
ditherbuster:
	@echo "==> Installing Ditherbuster (Paperlike control)..."
	@[ -d "$(DITHERBUSTER_DIR)/.git" ] || gh repo clone cflorion/ditherbuster "$(DITHERBUSTER_DIR)"
	@git -C "$(DITHERBUSTER_DIR)" pull --ff-only -q || true
	@$(MAKE) -C "$(DITHERBUSTER_DIR)" install-control

# runner-pool: just-in-time GitHub Actions runners for the organisations and
# repositories listed in the local ~/.config/mac-setup/runners.conf. On by
# default on the desktop, off on the laptop (runners-on / RunnerBar to start).
runners:
	@echo "==> Installing runner-pool..."
	@bash ./runners/runner-pool.sh install

runners-on:
	@bash ./runners/runner-pool.sh on

runners-off:
	@bash ./runners/runner-pool.sh off

runners-status:
	@bash ./runners/runner-pool.sh status

# Warns Florion when the runners of a home Mac stop, or when GitHub's own
# machines do the work (runners/watch.py). Home Macs only: Mat runs no builds.
RUNNERS_WATCH_MACS := gloss old retro
RUNNERS_WATCH_PLIST := $(HOME)/Library/LaunchAgents/io.github.cflorion.runners-watch.plist

runners-watch:
	@echo "==> Installing the runners' watch..."
	@launchctl bootout gui/$$(id -u) $(RUNNERS_WATCH_PLIST) 2>/dev/null || true
	@case " $(RUNNERS_WATCH_MACS) " in \
		*" $$(cat $(HOME)/.config/mac-setup/name 2>/dev/null) "*) \
			mkdir -p $(HOME)/Library/LaunchAgents; \
			sed "s|__HOME__|$(HOME)|g" launchd/io.github.cflorion.runners-watch.plist > $(RUNNERS_WATCH_PLIST); \
			launchctl bootstrap gui/$$(id -u) $(RUNNERS_WATCH_PLIST);; \
		*) /bin/rm -f $(RUNNERS_WATCH_PLIST); echo "  Not a build Mac: nothing to watch.";; \
	esac

runners-watch-show:
	@/usr/bin/python3 ./runners/watch.py --show

# Weekly housekeeping (cleanup/mac-cleanup.sh): build caches, simulators,
# Docker images, git-ignored artifacts/ and build/ folders and Trash items
# unused for 30 days. Reports only until `make cleanup-auto` turns removal on.
cleanup:
	@echo "==> Installing the weekly Mac cleanup..."
	@mkdir -p $(HOME)/Library/LaunchAgents $(HOME)/Library/Logs/mac-cleanup
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.mac-cleanup.plist > $(HOME)/Library/LaunchAgents/com.user.mac-cleanup.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.mac-cleanup.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.mac-cleanup.plist
	@echo "  Runs on Sundays. Report: ~/Library/Logs/mac-cleanup/last-report.txt"

cleanup-report:
	@bash ./cleanup/mac-cleanup.sh report

cleanup-apply:
	@bash ./cleanup/mac-cleanup.sh apply

cleanup-auto:
	@bash ./cleanup/mac-cleanup.sh auto on

# One page for every background automation (LaunchAgents): schedule, next run,
# last run, failures, history and logs. Refreshed every 10 min; `automations`
# in a terminal refreshes and opens it.
automations:
	@echo "==> Installing the automations page..."
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/io.github.cflorion.automations.plist > $(HOME)/Library/LaunchAgents/io.github.cflorion.automations.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.automations.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.automations.plist
	@echo "  Page: ~/.local/state/automations/index.html (open it with: automations)"

# Caps Lock is never wanted (the key is Hyper/Escape through Karabiner), but the
# lock still comes on when Karabiner is not grabbing the keyboard (FileVault or
# login screen, Karabiner restart, remote screen). Build caps-off and keep its
# watcher running: it turns the lock off within a second, log ~/Library/Logs/caps-off.log.
caps-off:
	@echo "==> Installing the Caps Lock watcher..."
	@$(DOTFILES_DIR)/bin/caps-off --build
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/io.github.cflorion.caps-off.plist > $(HOME)/Library/LaunchAgents/io.github.cflorion.caps-off.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.caps-off.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.caps-off.plist

# Build the EyeBreak menu-bar app (20-20-20 eye breaks) into ~/Applications
# and start it at login. Needs only the Xcode Command Line Tools (swiftc).
# EYE_BREAK_MAC only: removed elsewhere. Left alone when nothing changed, so an
# update does not restart an app that was paused or quit.
EYE_BREAK_BIN := $(HOME)/Applications/EyeBreak.app/Contents/MacOS/EyeBreak
eye-break:
	@if [ "$$(./machine-name.sh get)" != "$(EYE_BREAK_MAC)" ]; then \
		launchctl bootout gui/$$(id -u)/com.user.eye-break 2>/dev/null || true; \
		pkill -x EyeBreak 2>/dev/null || true; \
		/bin/rm -f $(HOME)/Library/LaunchAgents/com.user.eye-break.plist; \
		/bin/rm -rf $(HOME)/Applications/EyeBreak.app; \
		echo "==> EyeBreak: mac-$(EYE_BREAK_MAC) only, not installed here"; \
	elif [ "$(EYE_BREAK_BIN)" -nt apps/eye-break/EyeBreak.swift ] \
		&& [ "$(EYE_BREAK_BIN)" -nt apps/eye-break/Info.plist ] \
		&& launchctl print gui/$$(id -u)/com.user.eye-break >/dev/null 2>&1; then \
		echo "==> EyeBreak up to date"; \
	else \
		set -e; echo "==> Building EyeBreak..."; \
		bash ./apps/eye-break/build.sh; \
		mkdir -p $(HOME)/Library/LaunchAgents; \
		launchctl bootout gui/$$(id -u)/com.user.eye-break 2>/dev/null || true; \
		sed "s|__HOME__|$(HOME)|g" launchd/com.user.eye-break.plist > $(HOME)/Library/LaunchAgents/com.user.eye-break.plist; \
		launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.eye-break.plist; \
		echo "  EyeBreak running (eye icon in the menu bar)."; \
	fi

# Safari web apps (File > Add to Dock) listed in safari-webapps.sh, e.g. Google
# Chat. Created only when missing from ~/Applications, by driving Safari's menu:
# needs Accessibility for the terminal. Sign in once inside each new web app.
safari-webapps:
	@bash ./safari-webapps.sh

# Claude mods kept in claude-mods/ (noir-pur: pure black Claude Desktop theme).
# Names their folders in CLAUDE_CODE_PLUGIN_DIRS (~/.claude/settings.json), so
# every new Claude session loads them.
claude-mods:
	@bash ./claude-mods.sh

# Apply the tracked msga preferences (e-ink custom theme, font size, animations).
# Merged into msga's settings.json; quit msga first.
msga:
	@bash ./msga-settings.sh

# Mirror the next scheduled Sleep Focus end to the Philips Somneo on the LAN.
# The iPhone alarm remains untouched and authoritative; the script only programs
# a one-shot Somneo profile after validating the device and its readback.
# Only on the Mac that holds the somneo post; its agents are removed elsewhere.
somneo-sleep-sync:
	@if ./posts.sh holds somneo; then \
		$(MAKE) --no-print-directory somneo-install; \
	else \
		for label in com.user.somneo-focus-bridge com.user.somneo-sleep-sync; do \
			launchctl bootout gui/$$(id -u)/$$label 2>/dev/null || true; \
			/bin/rm -f "$(HOME)/Library/LaunchAgents/$$label.plist"; \
		done; \
		echo "==> Somneo sync: mac-$$(./posts.sh holder somneo) only, not installed here"; \
	fi

somneo-install:
	@echo "==> Installing Somneo Sleep Focus sync..."
	@mkdir -p $(HOME)/Library/LaunchAgents $(HOME)/Library/Logs "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/MacOS"
	@chmod +x $(DOTFILES_DIR)/bin/somneo-sleep-sync
	@if [ ! -x "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/MacOS/SomneoSleepSync" ] \
		|| [ somneo/SomneoSleepSync.m -nt "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/MacOS/SomneoSleepSync" ] \
		|| [ somneo/Info.plist -nt "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/Info.plist" ]; then \
		xcrun clang -fobjc-arc -Os -Wall -Wextra -framework Foundation somneo/SomneoSleepSync.m -o "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/MacOS/SomneoSleepSync"; \
		cp somneo/Info.plist "$(HOME)/Applications/Somneo Sleep Sync.app/Contents/Info.plist"; \
		codesign --force --sign - "$(HOME)/Applications/Somneo Sleep Sync.app" >/dev/null; \
	fi
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.somneo-focus-bridge.plist > $(HOME)/Library/LaunchAgents/com.user.somneo-focus-bridge.plist
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.somneo-sleep-sync.plist > $(HOME)/Library/LaunchAgents/com.user.somneo-sleep-sync.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.somneo-focus-bridge.plist 2>/dev/null || true
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.somneo-sleep-sync.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.somneo-focus-bridge.plist
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.somneo-sleep-sync.plist
	@echo "  Somneo sync registered; the next future Sleep Focus boundary will be mirrored."

# Pack the secrets a new Mac cannot regenerate (SSH keys, signing keys, untracked
# .env files...) into an encrypted disk image to AirDrop to the other Mac.
secrets-export:
	@./secrets-export.sh

# Restore them on the other Mac: make secrets-import [DMG=~/Downloads/mac-secrets-….dmg]
secrets-import:
	@./secrets-import.sh $(DMG)

# Former names, kept so old habits still work
backup: secrets-export
restore-ssh: secrets-import
