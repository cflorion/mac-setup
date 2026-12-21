# This Mac's name (old, retro, gloss, mat), written by `make name`.
MAC_NAME = (File.read(File.expand_path("~/.config/mac-setup/name")).strip rescue "")

# Homebrew 6 refuses items of third-party taps until trusted: trust only the item used.
tap "asmvik/formulae", trusted: { formula: "skhd" }
tap "punarinta/msga", trusted: { cask: "msga" }
tap "sozercan/repo", trusted: { cask: "kaset" }
# tart depends on softnet (same tap), so both are trusted.
tap "openai/tools", trusted: { formulae: ["tart", "softnet"] }

# --- Dev tools ---
brew "git"
brew "git-lfs"
brew "git-delta"
brew "gh"
brew "neovim"
brew "lazygit"
brew "fnm"
brew "pnpm"
brew "python"
brew "uv"
brew "watchman"
brew "lua"
brew "shellcheck"
brew "yamllint"
brew "rustup"
brew "lld@22"

# --- Mobile (Flutter, Android, iOS) ---
brew "fvm"
brew "cocoapods"
brew "openjdk@17"
brew "xcodegen"
brew "apktool"
brew "jadx"
brew "pake"

# --- Infra & cloud ---
brew "age"  # encrypts the secrets vault (secrets/vault.sh)
brew "ansible"
brew "ansible-lint"
brew "opentofu"
brew "flyctl"
brew "scw"
brew "caddy"
brew "rclone"
brew "pgcli"
brew "prometheus"
brew "ipmitool"
brew "lima-additional-guestagents"
# Tart: macOS and Linux VMs on Apple silicon (github.com/openai/tart).
brew "openai/tools/tart"
brew "squashfs"
brew "wireshark"

# --- Terminal utilities ---
brew "ripgrep"
brew "fd"
brew "tree"
brew "bat"
brew "eza"
brew "fzf"
brew "zoxide"
brew "jq"
brew "dust"
brew "trash"
brew "coreutils"
brew "findutils"
brew "starship"
brew "atuin"
brew "zsh-autosuggestions"
brew "zsh-syntax-highlighting"
brew "yazi"
brew "ffmpegthumbnailer"
brew "unar"
brew "poppler"
brew "imagemagick"

# --- System tools ---
brew "mas"
brew "dockutil"
brew "switchaudio-osx"
brew "nowplaying-cli"
brew "container"
brew "scrcpy"
brew "asmvik/formulae/skhd"

# --- Dev apps ---
cask "visual-studio-code"
cask "zed"
cask "wezterm"
cask "punarinta/msga/msga"
cask "orbstack"
cask "utm"
cask "gcloud-cli"

# --- AI apps ---
cask "claude"
cask "claude-code"
cask "chatgpt"
# Drives Claude Code and Codex from every Mac and the iPhone; its setup lives in the cflorion/ionCode repo.
cask "t3-code"

# --- Productivity ---
cask "raycast"
cask "google-chrome"
cask "slack"
cask "superhuman"
cask "whatsapp"
cask "beeper"
cask "linear"
cask "pdf-expert"
cask "skim"
cask "cleanshot"
cask "pixelsnap"

# --- Media ---
cask "vlc"
cask "sozercan/repo/kaset"
cask "plezy"
cask "calibre"

# --- Browsers ---
cask "ladybird"

# --- Keyboard & display ---
cask "karabiner-elements"

# --- Utilities ---
cask "android-platform-tools"
cask "keycastr"
cask "homerow"
cask "sf-symbols"
cask "stats"
cask "protonvpn"
# The home Macs run the command-line tailscaled as a system daemon, which
# starts before anyone logs in (always-on.sh); the app only starts after login.
cask "tailscale-app" unless %w[old retro gloss].include?(MAC_NAME)
brew "tailscale" if %w[old retro gloss].include?(MAC_NAME)

# --- Fonts ---
cask "font-jetbrains-mono-nerd-font"
