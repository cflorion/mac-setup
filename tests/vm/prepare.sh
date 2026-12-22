#!/usr/bin/env bash
#
# prepare.sh - Run once in the model VM by install-vm.sh setup: what lets a
# script drive it. Nothing the installation is meant to do itself.
set -eu
[ "$(sysctl -n kern.hv_vmm_present)" = 1 ] || { echo "not a VM" >&2; exit 2; }

# Nobody is there to type a password. Plain NOPASSWD would not do: sudo -v
# still asks when another rule of the user wants one.
echo 'Defaults:admin !authenticate' | sudo -n tee /etc/sudoers.d/vm-test >/dev/null
sudo chmod 440 /etc/sudoers.d/vm-test
sudo -v

sudo pmset -a sleep 0 displaysleep 0 disksleep 0 || true
defaults -currentHost write com.apple.screensaver idleTime 0

# The image's disk already has 120 GB, nearly all of it macOS's. Nothing to grow:
# SIP protects the recovery partition behind it, here as on a real Mac.
free=$(df -g /System/Volumes/Data | awk 'NR == 2 { print $4 }')
[ "$free" -ge 60 ] || { echo "only $free GB free in the VM, 60 needed" >&2; exit 1; }
