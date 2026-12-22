#!/usr/bin/env bash
#
# guest.sh - Run in the test VM by install-vm.sh: bootstrap.sh, then a second
# pass (make sync, which must have nothing left to break), then the checks.
# MODE=again only updates the repo and installs over what is there.
#
set -uo pipefail
[[ "$(sysctl -n kern.hv_vmm_present)" == 1 ]] || { echo "guest.sh: not a VM" >&2; exit 2; }

t="$HOME/vm-test"
name="$(cat "$t/name")"
repo="$HOME/code/mac-setup"
export LANG=en_US.UTF-8
export MAC_NAME="$name" POSTS_FILE="$t/posts.txt"
export MAC_SETUP_REPO_URL="$t/repos/mac-setup.git" MAC_SETUP_TEST_BIN="$t/stubs"
chmod +x "$t"/stubs/*

mkdir -p "$HOME/.config/mac-setup"
# The key changes at every run, so the vault made with the last one goes too.
install -m 600 "$t/age-key" "$HOME/.config/mac-setup/age-key.txt"
rm -rf "$HOME/code/mac-secrets"
rm -f "$HOME"/.config/mac-setup/vm-test-* "$HOME/code/popina-tips/vm-test.env"
if [[ "${MODE:-fresh}" == again && -d "$repo/.git" ]]; then
  git -C "$repo" fetch -q "$MAC_SETUP_REPO_URL" main && git -C "$repo" reset -q --hard FETCH_HEAD
fi

stamp() { /usr/bin/perl -MPOSIX -ne 'BEGIN { $| = 1 } print strftime("%H:%M:%S ", localtime), $_'; }

echo "==== bootstrap.sh"
bash "$t/bootstrap.sh" 2>&1 | tee "$t/bootstrap.log" | stamp
bootstrap=${PIPESTATUS[0]}

eval "$(/opt/homebrew/bin/brew shellenv)"
export PATH="$MAC_SETUP_TEST_BIN:$PATH"
echo "==== make sync"
make -C "$repo" sync 2>&1 | tee "$t/sync.log" | stamp
sync=${PIPESTATUS[0]}

bad=0
check() { # DESCRIPTION COMMAND...
  local what=$1
  shift
  if "$@" >/dev/null 2>&1; then echo "  ✓ $what"; else echo "  ✗ $what"; bad=$((bad + 1)); fi
}
not() { ! "$@"; }
failures() { sed -n 's/.*finished with failures: //p' "$1"; }
# The steps left to a person that expected-manual-steps.txt does not know.
surprises() {
  grep -h '^  • ' "$t/bootstrap.log" "$t/sync.log" | sed 's/^  • //' | sort -u |
    grep -v -E -f <(grep -v -E '^(#|$)' "$t/expected-manual-steps.txt")
}
agent() { launchctl print "gui/$(id -u)/$1"; }
same() { [[ "$(cat "$1")" == "$2" ]]; }

echo "==== Result"
check "bootstrap.sh reached its end" test "$bootstrap" -eq 0
check "make install: no failed step ($(failures "$t/bootstrap.log"))" test -z "$(failures "$t/bootstrap.log")"
check "make install ran" grep -q "Setup complete!" "$t/bootstrap.log"
check "make sync: no failed step ($(failures "$t/sync.log"))" test "$sync" -eq 0
check "everything in the Brewfile is installed" brew bundle check --no-upgrade --file "$repo/Brewfile"
check "Open PDF Studio is installed" test -d "/Applications/Open PDF Studio.app/Contents/MacOS"
check "the wallpaper is ours" grep -q "code/mac-setup/wallpapers/" "$HOME/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
check "the Mac is called mac-$name" same <(scutil --get ComputerName) "mac-$name"
check ".zshrc is linked" test "$(readlink "$HOME/.zshrc")" = "$repo/dotfiles/.zshrc"
check "a new shell opens without an error" test -z "$(zsh -lic true 2>&1 >/dev/null </dev/null)"
check "secrets: the one for every Mac" same "$HOME/.config/mac-setup/vm-test-all" "for every Mac"
check "secrets: the one inside a project" same "$HOME/code/popina-tips/vm-test.env" "inside a project"
if [[ "$(cat "$HOME/.config/mac-setup/role")" == desktop ]]; then
  check "secrets: the desktop one" test -f "$HOME/.config/mac-setup/vm-test-desktop"
else
  check "secrets: not the desktop one" not test -f "$HOME/.config/mac-setup/vm-test-desktop"
fi
for a in io.github.cflorion.agent-memory-sync io.github.cflorion.automations io.github.cflorion.runner-pool com.user.mac-cleanup; do
  check "$a is loaded" agent "$a"
done
if [[ "$name" == mat ]]; then
  check "EyeBreak is loaded" agent com.user.eye-break
else
  check "EyeBreak is not on this Mac" not test -e "$HOME/Applications/EyeBreak.app"
fi
check "Tailscale's service is running" pgrep -x tailscaled
new="$(surprises)"
check "no new step to do by hand" test -z "$new"
if [[ -n "$new" ]]; then sed 's/^/      /' <<<"$new"; fi
echo ""
if (( bad )); then echo "$bad check(s) failed"; exit 1; fi
echo "All good"
