echo "==> Configuring DNS"
# mac-gloss only: Wi-Fi asks Cloudflare instead of the home router, whose DNS
# answers 127.0.0.1 for some sites opened every day (trackers-daily), so they
# never loaded (Florion's choice, 2026-12-26). Tailscale keeps answering for
# *.ts.net. Back to the router's DNS: remove this block, then
# `networksetup -setdnsservers Wi-Fi Empty`.
if [[ "$(cat "$HOME/.config/mac-setup/name" 2>/dev/null || true)" == "gloss" ]] \
  && networksetup -getinfo Wi-Fi >/dev/null 2>&1; then
  if [[ "$(networksetup -getdnsservers Wi-Fi)" != $'1.1.1.1\n1.0.0.1' ]]; then
    networksetup -setdnsservers Wi-Fi 1.1.1.1 1.0.0.1 \
      || manual_step "Set this Mac's DNS servers" "sudo networksetup -setdnsservers Wi-Fi 1.1.1.1 1.0.0.1"
  fi
fi
