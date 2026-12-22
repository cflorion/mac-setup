#!/usr/bin/env bash
#
# install-vm.sh - Try the whole installation in a brand new virtual Mac (tart),
# without touching this one: bootstrap.sh from start to end, then checks.
#
#   install-vm.sh setup         download macOS and prepare the model VM (once, ~31 GB)
#   install-vm.sh run [REF]     install in a fresh copy of it; REF is a commit or
#                               a branch (default: this folder as it is now)
#   install-vm.sh again [REF]   the same in the VM of the last run, which already
#                               has the apps: quick, to try a fix
#   install-vm.sh ssh [CMD]     look around in the VM of the last run (left on
#                               after a failure, or with KEEP=1)
#   install-vm.sh status | stop | destroy
#
# VM_NAME=retro|gloss|mat chooses which Mac to play (default retro). The VM
# holds every job of posts.txt except somneo, which drives a real lamp.
#
# No secret of Florion's enters the VM: payload.py makes a vault with a
# throwaway key and stand-ins for the private projects, and stubs/ replaces the
# commands that need an account (gh, tailscale). Not tried here: the App Store,
# the permissions a person gives (Accessibility, Karabiner's driver), FileVault,
# the signing keys.
#
# Everything is under ~/.local/share/mac-setup/vm. The VM has no window, takes
# 4 CPUs at low priority and is removed after a run that passed (KEEP=1 keeps
# it): ~38 GB for the model, as much again during a run. macOS runs two virtual
# Macs at most at a time: KissMail's journeys may be the other one.
#
set -euo pipefail
export PATH="$PATH:/opt/homebrew/bin"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
base="$HOME/.local/share/mac-setup/vm"
export TART_HOME="$base/tart"
model=mac-setup-model
vm=mac-setup-run
image="${VM_IMAGE:-ghcr.io/cirruslabs/macos-golden-gate-vanilla:latest}"
name="${VM_NAME:-retro}"
key="$base/ssh_key"
lock="$base/lock.d"

die() { echo "install-vm: $*" >&2; exit 2; }
say() { echo "install-vm: $*"; }

[[ "$(uname -sm)" == "Darwin arm64" ]] || die "needs an Apple silicon Mac"
[[ "$(sysctl -n kern.hv_vmm_present)" == 0 ]] || die "run this on a real Mac, not in a VM"
command -v tart >/dev/null || die "tart is missing: make brew"
case "$name" in retro | gloss | mat) ;; *) die "VM_NAME must be retro, gloss or mat" ;; esac
# Two Macs with one name on the same network: macOS would rename this one.
[[ "$(scutil --get LocalHostName)" != "mac-$name" ]] || die "this Mac is mac-$name: choose another VM_NAME"
mkdir -p "$base/results"

exists() { [[ -d "$TART_HOME/vms/$1" ]]; }
running() { tart list --format json | /usr/bin/python3 -c '
import json, sys
sys.exit(not any(v["Name"] == sys.argv[1] and v.get("State") == "running" for v in json.load(sys.stdin)))' "$1"; }

ssh_opts=(-F /dev/null -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no
  -o LogLevel=ERROR -o ConnectTimeout=10 -o ServerAliveInterval=30)
guest() { ssh "${ssh_opts[@]}" -i "$key" -o IdentitiesOnly=yes "admin@$(tart ip "$running_vm" --wait 60)" "$@"; }

running_vm=$vm
boot() { # VM
  running_vm=$1
  if ! running "$1"; then
    say "starting $1"
    nohup nice -n 15 tart run "$1" --no-graphics >"$base/$1.log" 2>&1 &
  fi
  local i
  for i in $(seq 60); do
    if tart ip "$1" >/dev/null 2>&1 && nc -z -G 2 "$(tart ip "$1")" 22 >/dev/null 2>&1; then return 0; fi
    sleep 5
  done
  # macOS answers this for every local address, VMs included, when the app this
  # runs from may not use the local network.
  local why
  why=$(nc -zv -G 2 "$(tart ip "$1" 2>/dev/null)" 22 2>&1 || true)
  if [[ "$why" == *"No route to host"* ]]; then
    die "cannot reach $1: allow the app you run this from in System Settings > Privacy & Security > Local Network"
  fi
  die "$1 did not answer within 5 minutes: $(tail -n 3 "$base/$1.log")"
}
halt() { if exists "$1" && running "$1"; then say "stopping $1"; tart stop "$1" --timeout 60 || true; fi; }

need_space() { # GB
  local free
  free=$(df -g "$base" | awk 'NR == 2 { print $4 }')
  (( free >= $1 )) || die "only $free GB free, $1 needed"
}

take_lock() {
  if ! mkdir "$lock" 2>/dev/null; then
    ! kill -0 "$(cat "$lock/pid" 2>/dev/null || echo 0)" 2>/dev/null || die "a run is already in progress"
  fi
  echo $$ >"$lock/pid"
  trap 'rm -rf "$lock"' EXIT
  caffeinate -i -w $$ &
}

setup() {
  if exists "$model"; then say "$model is ready"; return 0; fi
  need_space 100
  take_lock
  local new="$model-new" askpass
  # A clone only appears once complete: after a failure further down, go on from
  # it rather than download it all again.
  if exists "$new"; then
    say "going on with the macOS already downloaded"
    halt "$new"
  else
    say "downloading $image (~31 GB)"
    nice -n 15 tart clone "$image" "$new"
  fi
  # The model is a copy: the download itself is no longer needed.
  tart prune --entries=caches --older-than=0 || true
  tart set "$new" --cpu 4 --memory 8192 --disk-size 120
  [[ -f "$key" ]] || ssh-keygen -q -t ed25519 -N '' -C mac-setup-vm -f "$key"
  boot "$new"
  # The image's public account, admin/admin, lets our key in once.
  askpass="$(mktemp)"
  printf '#!/bin/sh\necho admin\n' >"$askpass"
  chmod 700 "$askpass"
  DISPLAY=:0 SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force ssh "${ssh_opts[@]}" -o PubkeyAuthentication=no \
    "admin@$(tart ip "$new")" 'mkdir -p -m 700 ~/.ssh && cat >>~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys' <"$key.pub"
  rm -f "$askpass"
  guest 'bash -s' <"$here/prepare.sh"
  guest 'sudo shutdown -h now' || true
  local i
  for i in $(seq 24); do running "$new" || break; sleep 5; done
  halt "$new"
  tart rename "$new" "$model"
  say "ready"
}

# The commit to test. Without REF, a commit of the folder as it is, changes and
# new files included, that no branch of the repo sees.
snapshot() {
  if [[ -n "${1:-}" ]]; then git -C "$repo" rev-parse --verify "$1^{commit}"; return; fi
  local index tree
  index="$(mktemp -d)/index"
  GIT_INDEX_FILE="$index" git -C "$repo" read-tree HEAD
  GIT_INDEX_FILE="$index" git -C "$repo" add -A
  tree=$(GIT_INDEX_FILE="$index" git -C "$repo" write-tree)
  git -C "$repo" -c user.name=vm-test -c user.email=vm-test@localhost commit-tree "$tree" -p HEAD -m "vm test"
}

run() { # fresh|again [REF]
  exists "$model" || die "no VM yet: install-vm.sh setup"
  command -v age-keygen >/dev/null || die "age is missing: make brew"
  need_space 60
  take_lock
  local commit out payload status=0
  commit=$(snapshot "${2:-}")
  out="$base/results/$(date +%Y%m%d-%H%M%S)-$name-${commit:0:8}"
  payload="$(mktemp -d)"
  mkdir -p "$out"
  ln -sfn "$out" "$base/last"
  /usr/bin/python3 "$here/payload.py" "$repo" "$commit" "$name" "$payload"
  if [[ "$1" == fresh ]]; then
    if exists "$vm"; then halt "$vm"; tart delete "$vm"; fi
    tart clone "$model" "$vm"
  else
    exists "$vm" || die "no earlier run: install-vm.sh run"
  fi
  boot "$vm"
  tar -C "$payload" -cf - . | guest 'rm -rf ~/vm-test && mkdir ~/vm-test && tar -C ~/vm-test -xf -'
  rm -rf "$payload"
  say "installing mac-$name (${commit:0:8}); log: $out/install.log"
  guest "MODE=$1 bash vm-test/guest.sh" </dev/null >"$out/install.log" 2>&1 || status=$?
  guest 'tar -C "$HOME" -cf - Library/Logs .config/mac-setup/name .config/mac-setup/role 2>/dev/null' >"$out/guest-logs.tar" || true
  sed -n '/^==== Result/,$p' "$out/install.log"
  if (( status )); then
    say "FAILED: $out/install.log"
    say "the VM stays on to look inside: install-vm.sh ssh, then stop"
  else
    say "PASSED: $out/install.log"
    if [[ "${KEEP:-0}" != 1 ]]; then
      halt "$vm"
      tart delete "$vm"
      say "the VM is removed (KEEP=1 keeps it); the model stays for the next run"
    fi
  fi
  return "$status"
}

case "${1:-}" in
  setup) setup ;;
  run) run fresh "${2:-}" ;;
  again) run again "${2:-}" ;;
  ssh) shift; boot "$vm"; guest "$@" ;;
  status) tart list; du -sh "$base"; if [[ -f "$base/last/install.log" ]]; then tail -n 15 "$base/last/install.log"; fi ;;
  stop) halt "$vm" ;;
  destroy)
    halt "$vm"
    for v in "$vm" "$model" "$model-new"; do if exists "$v"; then tart delete "$v"; fi; done
    say "VMs removed; logs kept in $base/results"
    ;;
  *) sed -n '3,18p' "$0"; exit 2 ;;
esac
