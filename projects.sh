#!/usr/bin/env bash
#
# projects.sh - Clone Florion's active projects into ~/code and install the
# background jobs each project owns, on the Mac that holds them. Run by `make projects`
# (part of make install and make update).
#
# A job's code and its installer live in the project's own repository: this
# list only says which Mac runs which installer. An installer runs when its
# LaunchAgent is missing (a new Mac, or a job removed by hand); the project
# updates a running job itself. FORCE=1 runs every installer of this Mac.
# A job this Mac no longer holds (posts.txt) is removed.
# Machine-specific secrets an installer needs (keys, tokens) come from the
# secrets backup first: an installer that fails is reported as a manual step.
#
set -euo pipefail

repo="$(cd "$(dirname "$0")" && pwd)"
manual() { "$repo/manual-step.sh" "$@"; }
code="$HOME/code"

# Active projects, cloned on every Mac: GitHub repository [folder in ~/code].
CLONES=(
  "cflorion/flot"
  "cflorion/ioniontv"
  "cflorion/popina-payment-terminal"
  "cflorion/epaper-frame"
  "cflorion/popina-tips"
  "cflorion/ionCode ioncode"
  "kissapps-studio/kissmail"
  "kissapps-studio/boox-linux"
  "kissapps-studio/kissapps-site"
  "popina/pragma-pos-flutter"
)

# Big tools a project needs on the Mac that holds a post ("-": every Mac):
# post | folder in ~/code | what exists once installed (from ~) | installer,
# run in the folder when that path is missing [| free disk space it needs, in GB].
# Every Mac gets the tools of every project whose jobs any Mac may run
# (Florion, 2026-12-28); sizes are told in the comment.
TOOLS=(
  # Android SDK, Java and the two emulators (~16 GB): the payment terminals' tests,
  # and KissMail's APK on the Mac that publishes.
  # The last emulator is made last: an install cut short is taken up again.
  "-|kissmail|.local/share/kissmail/android/avd/kissmail-28.ini|bash mail/android/install-tools.sh"
  # Apple's container tool, which runs ioniontv's runners: its service, and the
  # Linux kernel it needs (30 MB), which cannot be installed without the service.
  "ioniontv-runners|ioniontv|Library/Application Support/com.apple.container/kernels/default.kernel-arm64|container system start --enable-kernel-install"
  # The macOS VM of KissMail's Mac journeys (~90 GB, about an hour to download).
  "-|kissmail|.local/share/kissmail/mac-journeys/tart/vms/kissmail-journeys|bash mail/apple/mac-journeys-vm.sh setup|200"
)

# Background jobs: post in posts.txt | folder in ~/code | LaunchAgent label |
# installer | uninstaller (both run in the folder; - just removes the LaunchAgent).
JOBS=(
  "tpe|popina-payment-terminal|com.popina.tpe-remote|tools/tpe-remote/install.sh|tools/tpe-remote/install.sh uninstall"
  "tpe|popina-payment-terminal|com.popina.fault-drill|tools/fault-drill.sh night-on|tools/fault-drill.sh night-off"
  "boox|boox-linux|io.github.cflorion.boox-clip|/usr/bin/python3 tools/mac-clipboard/boox-clip.py install|/usr/bin/python3 tools/mac-clipboard/boox-clip.py uninstall"
  "boox|boox-linux|studio.kissapps.os-switch.palma|/usr/bin/python3 scripts/install-os-switch-mac.py|-"
  "boox|boox-linux|studio.kissapps.os-switch.tab|/usr/bin/python3 scripts/install-os-switch-mac.py|-"
  "ioniontv-runners|ioniontv|com.chezion.mac-runners|scripts/mac-runners.sh install|scripts/mac-runners.sh uninstall"
  # Merges ready pull requests and schedules the 4 am install (ioniontv, decision 0331).
  "ioniontv-runners|ioniontv|tv.ionion.livraison-auto|/usr/bin/python3 scripts/livraison-auto.py installer|/usr/bin/python3 scripts/livraison-auto.py desinstaller"
)

if gh auth status >/dev/null 2>&1; then
  for entry in "${CLONES[@]}"; do
    read -r slug dir <<<"$entry"
    dir="${dir:-${slug##*/}}"
    [[ -e "$code/$dir/.git" ]] && continue
    if gh repo clone "$slug" "$code/$dir" -- --quiet 2>/dev/null; then
      echo "  Cloned $slug into ~/code/$dir"
    else
      manual "Could not clone $slug" "Check access, then run: make projects"
    fi
  done
else
  manual "Projects not cloned (GitHub not signed in)" "Run: gh auth login, then: make projects"
fi

# Secrets that live inside a project folder (keys in boox-linux/artifacts…)
# could only be restored once the project was cloned.
bash "$repo/secrets/vault.sh" pull >/dev/null 2>&1 || true

# The Flutter each Flutter project pins (.fvmrc), ~1.5 GB a version, in ~/fvm.
if command -v fvm >/dev/null; then
  for rc in "$code"/*/.fvmrc; do
    [[ -f "$rc" ]] || continue
    version=$(/usr/bin/python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["flutter"])' "$rc" 2>/dev/null) || continue
    [[ -d "$HOME/fvm/versions/$version" ]] && continue
    echo "  $(basename "$(dirname "$rc")"): installing Flutter $version"
    fvm install "$version" >>"$HOME/Library/Logs/mac-setup-projects.log" 2>&1 ||
      manual "Flutter $version did not install" "See ~/Library/Logs/mac-setup-projects.log, then run: make projects"
  done
fi

for tool in "${TOOLS[@]}"; do
  IFS='|' read -r post dir done_path cmd space <<<"$tool"
  [[ "$post" == - ]] || "$repo/posts.sh" holds "$post" || continue
  [[ -d "$code/$dir" && ! -e "$HOME/$done_path" ]] || continue
  free=$(df -g "$HOME" | awk 'NR == 2 { print $4 }')
  if ((free < ${space:-0})); then
    manual "A big tool of $dir is not installed: $free GB free, it needs $space" \
      "Free some space, then run: make projects"
    continue
  fi
  echo "  $dir: installing its tools ($cmd)"
  # In the terminal, not the log: an installer may show licences to accept.
  if ! ( cd "$code/$dir" && eval "$cmd" ); then
    manual "The tools of $dir did not install" "Run in ~/code/$dir: $cmd"
  fi
done

for job in "${JOBS[@]}"; do
  IFS='|' read -r post dir label cmd undo <<<"$job"
  plist="$HOME/Library/LaunchAgents/$label.plist"
  if ! "$repo/posts.sh" holds "$post"; then
    [[ -f "$plist" ]] || continue
    echo "  $dir: removing $label (mac-$("$repo/posts.sh" holder "$post") holds $post)"
    if [[ "$undo" != - ]]; then
      ( cd "$code/$dir" && eval "$undo" ) >>"$HOME/Library/Logs/mac-setup-projects.log" 2>&1 || true
    fi
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    /bin/rm -f "$plist"
    continue
  fi
  [[ -d "$code/$dir" ]] || continue
  [[ -f "$plist" && "${FORCE:-0}" != 1 ]] && continue
  echo "  $dir: installing $label"
  if ! ( cd "$code/$dir" && eval "$cmd" ) >>"$HOME/Library/Logs/mac-setup-projects.log" 2>&1; then
    manual "$label (from $dir) did not install" \
      "See ~/Library/Logs/mac-setup-projects.log, then run: make projects"
  fi
done
