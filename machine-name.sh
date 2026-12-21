#!/usr/bin/env bash
#
# machine-name.sh - The name of this Mac, after its screen.
#
#   old      the M1 Max at home (role desktop), until it is reinstalled
#   retro    the same M1 Max, once reinstalled (role desktop)
#   gloss    the MacBook Pro with a classic glossy screen (role laptop)
#   mat      the Mac with a nano-texture screen, it travels (role laptop)
#
#   ./machine-name.sh set NAME   write ~/.config/mac-setup/name, the role that
#                                goes with it, and apply the name
#   ./machine-name.sh apply      give the Mac the name mac-NAME (computer name,
#                                local host name, host name; needs sudo) and
#                                the same name in Tailscale when it is installed
#   ./machine-name.sh get        print the name (nothing when unset)
#
# The role file stays the switch for home-only jobs: `make role` after
# `make name` overrides it (e.g. when Mat becomes the home Mac).
#
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
config_dir="$HOME/.config/mac-setup"
name_file="$config_dir/name"
role_file="$config_dir/role"

valid() {
  case "$1" in old | retro | gloss | mat) return 0 ;; *) return 1 ;; esac
}

get() {
  local value
  value=$(cat "$name_file" 2>/dev/null || true)
  if valid "$value"; then printf '%s\n' "$value"; fi
}

apply() {
  local name host current
  name=$(get)
  if [[ -z "$name" ]]; then
    "$here/manual-step.sh" "Name this Mac: make name NAME=retro|gloss|mat"
    return 0
  fi
  host="mac-$name"
  tailscale_name "$host"
  current=$(scutil --get ComputerName 2>/dev/null || true)
  if [[ "$current" == "$host" && "$(scutil --get LocalHostName 2>/dev/null || true)" == "$host" \
    && "$(scutil --get HostName 2>/dev/null || true)" == "$host" ]]; then
    echo "   This Mac is already called $host"
    return 0
  fi
  echo "==> Naming this Mac $host (was ${current:-unset})"
  sudo scutil --set ComputerName "$host"
  sudo scutil --set LocalHostName "$host"
  sudo scutil --set HostName "$host"
}

# Tailscale keeps the hostname it saw first, and a name edited in its admin
# console no longer follows the OS: set it explicitly. Offline or signed out,
# it is left for the next make install.
tailscale_name() {
  local cli=/Applications/Tailscale.app/Contents/MacOS/Tailscale
  [[ -x "$cli" ]] || cli=$(command -v tailscale || true)
  [[ -n "$cli" ]] || return 0
  if "$cli" set --hostname="$1" >/dev/null 2>&1; then
    echo "   Tailscale: $1"
  else
    "$here/manual-step.sh" "Tailscale: sign in, then run make name NAME=${1#mac-} again"
  fi
}

set_name() {
  local name=${1:-}
  valid "$name" || {
    echo "NAME must be retro, gloss or mat (old until the M1 Max is reinstalled)" >&2
    exit 1
  }
  mkdir -p "$config_dir"
  printf '%s\n' "$name" >"$name_file"
  if [[ "$name" == old || "$name" == retro ]]; then
    echo desktop >"$role_file"
  else
    echo laptop >"$role_file"
  fi
  echo "==> This Mac is $name ($(cat "$role_file") role)"
  apply
}

case "${1:-}" in
  set) set_name "${2:-}" ;;
  apply) apply ;;
  get) get ;;
  *)
    echo "usage: $0 set NAME | apply | get" >&2
    exit 1
    ;;
esac
