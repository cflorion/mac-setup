DOTFILES_DIR := $(shell pwd)/dotfiles
CONFIG_DIR := $(HOME)/.config
OBSIDIAN_VAULT := $(HOME)/Library/Mobile Documents/iCloud~md~obsidian/Documents/Travail/.obsidian

UHK_AGENT_DIR := $(HOME)/Library/Application Support/uhk-agent

# This Mac's role, read from a local file written by bootstrap.sh or `make role`:
#   desktop  the M1 Max at home: also runs the home-only jobs below
#   laptop   the travelling Mac (default): skips them
ROLE_FILE := $(HOME)/.config/mac-setup/role
ROLE ?= $(shell cat "$(ROLE_FILE)" 2>/dev/null || echo laptop)

# Steps of `make install`, run in order by run-steps.sh, which keeps going when
# one fails and lists the failures at the end. mas comes last: it needs a manual
# App Store sign-in and downloads Xcode (several GB).
INSTALL_STEPS := brew fuji-webcam open-pdf-studio node npm-global link flashspace disable-sketchybar obsidian macos raycast pwa-helium wezterm eye-break msga
UPDATE_STEPS := brew node link flashspace macos disable-sketchybar
# Home-only: one Somneo and one daily tracker visit are enough, and the Ollama
# model weighs about 15 GB.
DESKTOP_STEPS := ollama trackers somneo-sleep-sync

ifeq ($(ROLE),desktop)
INSTALL_STEPS += $(DESKTOP_STEPS)
UPDATE_STEPS += somneo-sleep-sync
endif

.PHONY: all install update sync drift role link brew fuji-webcam open-pdf-studio npm-global mas macos node raycast backup restore-ssh secrets-export secrets-import flashspace sketchybar disable-sketchybar obsidian ollama pwa-helium uhk-backup wezterm trackers eye-break msga somneo-sleep-sync \
	macos-finder macos-dock macos-keyboard macos-trackpad macos-mission-control macos-desktop macos-control-center macos-pointer macos-e-ink

all: install

# Full setup for a new machine (asks for the sudo password once)
install:
	@echo "==> Installing a $(ROLE) Mac"
	@./run-steps.sh --sudo "Setup" $(INSTALL_STEPS) mas

# Fast update for daily use
update:
	@./run-steps.sh "Update" $(UPDATE_STEPS)

# Keep both Macs alike: pull the repo, apply it, then report what differs.
# Re-invokes make so a pulled Makefile is the one that runs.
sync:
	@echo "==> Pulling mac-setup..."
	@git pull --ff-only || echo "  ⚠️  Pull skipped (local changes or diverged branch); applying the current checkout."
	@$(MAKE) --no-print-directory update
	@./drift.sh

# Read-only report: apps installed here but not in the repo, and the reverse
drift:
	@./drift.sh

# Set this Mac's role: make role ROLE=desktop | make role ROLE=laptop
role:
	@case "$(ROLE)" in desktop|laptop) ;; *) echo "ROLE must be desktop or laptop" >&2; exit 1;; esac
	@mkdir -p "$(dir $(ROLE_FILE))"
	@echo "$(ROLE)" > "$(ROLE_FILE)"
	@echo "==> This Mac is now a $(ROLE) Mac ($(ROLE_FILE))"

brew:
	@echo "==> Installing from Brewfile..."
	@brew bundle --file Brewfile

# Install FUJIFILM X Webcam — no Homebrew cask exists, so the .pkg is bundled
# in installers/. Needs sudo; restart afterwards to load the camera plugin.
fuji-webcam:
	@if [ -d "/Applications/FUJIFILM X Webcam 2.app" ]; then \
		echo "==> FUJIFILM X Webcam already installed, skipping"; \
	else \
		echo "==> Installing FUJIFILM X Webcam (needs sudo; restart afterwards)..."; \
		sudo installer -pkg installers/XWebcamIns220.pkg -target /; \
	fi

# Install Open PDF Studio — no Homebrew cask; downloads the latest DMG from GitHub
# releases through the public API (no gh sign-in needed on a fresh Mac).
open-pdf-studio:
	@if [ -d "/Applications/Open PDF Studio.app" ]; then \
		echo "==> Open PDF Studio already installed, skipping"; \
	else \
		echo "==> Downloading Open PDF Studio..."; \
		url=$$(curl -fsSL https://api.github.com/repos/OpenAEC-Foundation/open-pdf-studio/releases/latest \
			| jq -r '.assets[] | select(.name | endswith("universal.dmg")) | .browser_download_url' | head -1); \
		[ -n "$$url" ] || { echo "  No universal DMG in the latest release"; exit 1; }; \
		curl -fsSL "$$url" -o /tmp/open-pdf-studio.dmg; \
		VOLUME=$$(hdiutil attach /tmp/open-pdf-studio.dmg -nobrowse | tail -1 | awk '{print $$NF}'); \
		cp -r "$$VOLUME/Open PDF Studio.app" /Applications/; \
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

macos-e-ink:
	@bash -euo pipefail -c 'source ./macos/e-ink.sh && killall Finder || true'

raycast:
	@echo "==> Configuring Raycast..."
	@bash ./raycast.sh

# FlashSpace owns the virtual workspaces and their global shortcuts. Its
# integration script fills the focused window through macOS Accessibility,
# without tiling windows or creating native macOS Spaces. skhd retains the few
# non-workspace shortcuts that launch Raycast commands and focus/open Yazi.
flashspace: link
	@echo "==> Configuring FlashSpace app workspaces..."
	@if command -v aerospace >/dev/null 2>&1; then aerospace enable off 2>/dev/null || true; fi
	@osascript -e 'tell application "AeroSpace" to quit' >/dev/null 2>&1 || true
	@skhd --restart-service 2>/dev/null || skhd --start-service
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.flashspace.plist > $(HOME)/Library/LaunchAgents/com.user.flashspace.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.flashspace.plist 2>/dev/null || true
	@launchctl enable gui/$$(id -u)/com.user.flashspace
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.flashspace.plist
	@osascript -e 'tell application "FlashSpace" to quit' >/dev/null 2>&1 || true
	@sleep 0.3
	@open -gja FlashSpace
	@attempt=0; \
	while [ $$attempt -lt 30 ]; do \
		if flashspace list-workspaces >/dev/null 2>&1; then \
			echo "  FlashSpace started with declarative app workspaces."; \
			exit 0; \
		fi; \
		attempt=$$((attempt + 1)); \
		sleep 0.1; \
	done; \
	echo "  ⚠️  FlashSpace started, but its CLI did not answer yet."
# Smart symlink: dotfiles/.* -> ~, dotfiles/<dir> -> ~/.config/<dir>
link:
	@echo "==> Linking dotfiles..."
	@mkdir -p $(CONFIG_DIR)
	@mkdir -p $(HOME)/.local
	@mkdir -p $(HOME)/templates
	@# Install templates
	@cp -f $(DOTFILES_DIR)/../documents/popina-template.typ $(HOME)/templates/popina-pandoc.typ 2>/dev/null || true
	@# Link hidden files (e.g. .zshrc) to HOME
	@find $(DOTFILES_DIR) -maxdepth 1 -name ".*" \
		-not -name "." -not -name ".." -not -name ".git" -not -name ".gitconfig" \
		-exec ln -sfnv {} $(HOME)/ \;
	@# ~/.gitconfig is a local file that includes the repo's: `git config --global`
	@# (e.g. the CI runner's safe.directory) then writes there, not into the repo.
	@if [ -L $(HOME)/.gitconfig ] || [ ! -e $(HOME)/.gitconfig ]; then \
		/bin/rm -f $(HOME)/.gitconfig; \
		printf '[include]\n\tpath = %s/.gitconfig\n' "$(DOTFILES_DIR)" > $(HOME)/.gitconfig; \
		echo "  Created $(HOME)/.gitconfig (includes $(DOTFILES_DIR)/.gitconfig)"; \
	fi
	@# Link starship.toml to ~/.config/starship.toml (special case: file, not directory)
	@ln -sfnv $(DOTFILES_DIR)/starship.toml $(CONFIG_DIR)/starship.toml
	@# Link zed/settings.json only (preserve Zed's own extensions, keymap, etc.)
	@mkdir -p $(CONFIG_DIR)/zed
	@ln -sfnv $(DOTFILES_DIR)/zed/settings.json $(CONFIG_DIR)/zed/settings.json
	@# Link Sublime Text preferences (lives in ~/Library, not ~/.config)
	@mkdir -p "$(HOME)/Library/Application Support/Sublime Text/Packages/User"
	@ln -sfnv $(DOTFILES_DIR)/sublime-text/Preferences.sublime-settings \
		"$(HOME)/Library/Application Support/Sublime Text/Packages/User/Preferences.sublime-settings"
	@# Link directories to ~/.config/ (except bin/, zed/, sublime-text/ which are handled above)
	@for dir in $(DOTFILES_DIR)/*/; do \
		name=$$(basename "$$dir"); \
		if [ "$$name" = "zed" ] || [ "$$name" = "sublime-text" ] || [ "$$name" = "obsidian" ]; then \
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
	@# Link playbook repo into Obsidian vault (symlink so iCloud doesn't sync .git)
	@if [ -d "$(HOME)/code/playbook" ]; then \
		ln -sfnv $(HOME)/code/playbook "$(HOME)/Library/Mobile Documents/iCloud~md~obsidian/Documents/Travail/Projects/Budget"; \
	else \
		echo "  ~/code/playbook not found, skipping Obsidian playbook link"; \
	fi

# Copy Obsidian theme and plugins to vault (copy, not symlink, to avoid iCloud sync issues)
obsidian:
	@echo "==> Applying Obsidian config..."
	@if [ -d "$(OBSIDIAN_VAULT)" ]; then \
		cp -f $(DOTFILES_DIR)/obsidian/appearance.json "$(OBSIDIAN_VAULT)/appearance.json"; \
		cp -f $(DOTFILES_DIR)/obsidian/community-plugins.json "$(OBSIDIAN_VAULT)/community-plugins.json"; \
		mkdir -p "$(OBSIDIAN_VAULT)/themes/Vanilla AMOLED"; \
		cp -f "$(DOTFILES_DIR)/obsidian/themes/Vanilla AMOLED/manifest.json" "$(OBSIDIAN_VAULT)/themes/Vanilla AMOLED/manifest.json"; \
		cp -f "$(DOTFILES_DIR)/obsidian/themes/Vanilla AMOLED/theme.css" "$(OBSIDIAN_VAULT)/themes/Vanilla AMOLED/theme.css"; \
		cp -r $(DOTFILES_DIR)/obsidian/plugins/ "$(OBSIDIAN_VAULT)/plugins/"; \
		echo "  Obsidian config applied!"; \
	else \
		echo "  Obsidian vault not found, skipping (open Obsidian and create vault first)"; \
	fi

# Build and install sketchybar helpers (SbarLua, event providers, menus)
sketchybar:
	@echo "==> Setting up sketchybar..."
	@# Install SbarLua (Lua bindings for sketchybar)
	@if [ ! -d "$(HOME)/.local/share/sketchybar_lua" ]; then \
		echo "  Installing SbarLua..."; \
		rm -rf /tmp/SbarLua; \
		git clone https://github.com/FelixKratz/SbarLua.git /tmp/SbarLua; \
		cd /tmp/SbarLua && make install; \
		rm -rf /tmp/SbarLua; \
	fi
	@# Install sketchybar-app-font
	@if [ ! -f "$(HOME)/Library/Fonts/sketchybar-app-font.ttf" ]; then \
		echo "  Installing sketchybar-app-font..."; \
		curl -sL https://github.com/kvndrsslr/sketchybar-app-font/releases/download/v2.0.5/sketchybar-app-font.ttf \
			-o "$(HOME)/Library/Fonts/sketchybar-app-font.ttf"; \
	fi
	@# Build event providers (cpu_load, network_load, menus)
	@echo "  Building sketchybar helpers..."
	@cd $(CONFIG_DIR)/sketchybar/helpers && make
	@# Install theme watcher: dark-notify triggers sketchybar --reload on appearance change
	@echo "  Installing theme watcher..."
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.sketchybar-theme.plist > $(HOME)/Library/LaunchAgents/com.user.sketchybar-theme.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.sketchybar-theme.plist 2>/dev/null || true
	@launchctl enable gui/$$(id -u)/com.user.sketchybar-theme
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.sketchybar-theme.plist
	@# Start sketchybar service
	@brew services start sketchybar 2>/dev/null || true
	@echo "  Sketchybar ready!"

# Keep SketchyBar installed and configured, but do not run it by default.
# Run `make sketchybar` to re-enable it later.
disable-sketchybar:
	@echo "==> Disabling sketchybar..."
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.sketchybar-theme.plist 2>/dev/null || true
	@launchctl disable gui/$$(id -u)/com.user.sketchybar-theme
	@brew services stop sketchybar >/dev/null 2>&1 || true
	@echo "  Sketchybar disabled; configuration preserved."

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
trackers:
	@echo "==> Installing daily trackers opener..."
	@mkdir -p $(HOME)/Library/LaunchAgents
	@# Migrate: remove the hand-installed agent if present
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/io.github.cflorion.trackers-daily.plist 2>/dev/null || true
	@/bin/rm -f $(HOME)/Library/LaunchAgents/io.github.cflorion.trackers-daily.plist
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.trackers-daily.plist > $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.trackers-daily.plist
	@echo "  Trackers opener registered! Stay logged in to each site in Safari."

# Build the EyeBreak menu-bar app (20-20-20 eye breaks) into ~/Applications
# and start it at login. Needs only the Xcode Command Line Tools (swiftc).
eye-break:
	@echo "==> Building EyeBreak..."
	@bash ./apps/eye-break/build.sh
	@mkdir -p $(HOME)/Library/LaunchAgents
	@sed "s|__HOME__|$(HOME)|g" launchd/com.user.eye-break.plist > $(HOME)/Library/LaunchAgents/com.user.eye-break.plist
	@launchctl bootout gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.eye-break.plist 2>/dev/null || true
	@launchctl bootstrap gui/$$(id -u) $(HOME)/Library/LaunchAgents/com.user.eye-break.plist
	@echo "  EyeBreak running (eye icon in the menu bar)."

# Apply the tracked msga preferences (e-ink custom theme, font size, animations).
# Merged into msga's settings.json; quit msga first.
msga:
	@bash ./msga-settings.sh

# Mirror the next scheduled Sleep Focus end to the Philips Somneo on the LAN.
# The iPhone alarm remains untouched and authoritative; the script only programs
# a one-shot Somneo profile after validating the device and its readback.
somneo-sleep-sync:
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
	@echo "  ⚠️  Manual step (once): grant Full Disk Access to Somneo Sleep Sync.app."

# Install Helium PWAs — native Helium web apps (Google Chat, Google Meet).
# Their links open inside Helium instead of the default browser (unlike Chrome PWAs,
# whose external links bypass Finicky). Requires each PWA to be installed once via
# Helium's ⋮ menu > "Install app…"; the script regenerates the .app on re-runs.
pwa-helium:
	@bash ./pwa-helium.sh

# Pull Ollama models
ollama:
	@echo "==> Pulling Ollama models..."
	@brew services start ollama >/dev/null 2>&1 || true
	@for _ in 1 2 3 4 5 6 7 8 9 10; do ollama list >/dev/null 2>&1 && break; sleep 1; done
	@ollama list | grep -q mistral-small3.2 || ollama pull mistral-small3.2 || true

# Snapshot the live UHK Agent user-config into the repo (re-imported manually via Agent)
uhk-backup:
	@echo "==> Backing up UHK config..."
	@latest=$$(ls -t "$(UHK_AGENT_DIR)"/*.json 2>/dev/null | head -1); \
	if [ -n "$$latest" ]; then \
		cp "$$latest" $(DOTFILES_DIR)/uhk/uhk-config.json; \
		echo "  Saved $$latest -> dotfiles/uhk/uhk-config.json"; \
	else \
		echo "  No UHK Agent config found (open UHK Agent at least once first)"; \
	fi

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
