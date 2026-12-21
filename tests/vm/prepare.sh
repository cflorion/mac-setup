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

# Use the whole disk. The recovery partition sits right behind macOS's and
# would keep it from growing.
container=$(diskutil info -plist / | plutil -extract APFSPhysicalStores.0.APFSPhysicalStore raw -)
disk=$(echo "$container" | sed -E 's/s[0-9]+$//')
recovery=$(diskutil list "$disk" | awk '/Apple_APFS_Recovery/ { print $NF }')
yes | sudo diskutil repairDisk "$disk" || true
[ -z "$recovery" ] || sudo diskutil eraseVolume free free "$recovery" || true
sudo diskutil apfs resizeContainer "$container" 0
free=$(df -g / | awk 'NR == 2 { print $4 }')
[ "$free" -ge 60 ] || { echo "the disk did not grow: $free GB free" >&2; exit 1; }
