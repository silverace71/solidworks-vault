#!/usr/bin/env bash
# Run from a reviewed, extracted 1.5 source archive, never from the running installation.
# Installs only the update engine and publishes the existing public client settings.
set -euo pipefail
[[ $EUID == 0 && $# == 1 ]] || { echo 'Usage: sudo bash bootstrap-universal-update.sh /opt/swvault/server/linux' >&2; exit 1; }
src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
live="$(cd "$1" && pwd)"
[[ "$src" != "$live" && -f "$live/.env" && -f "$live/team.json" && -d "$live/data/invites" ]] || { echo 'Expected separate extracted source and existing live vault with team.json; no changes made' >&2; exit 1; }
command -v jq >/dev/null
# Pause scheduled writers first; never cancel an in-progress transfer or change production data.
for unit in swvault-installer-r2-sync.service swvault-production-web.service swvault-autoupdate.service; do
    if systemctl is-active --quiet "$unit"; then echo "Wait for $unit to finish before bootstrap" >&2; exit 1; fi
done
for unit in swvault-installer-r2-sync.timer swvault-production-web.timer swvault-autoupdate.timer swvault-autoupdate.path; do
    if systemctl cat "$unit" >/dev/null 2>&1; then systemctl disable --now "$unit"; fi
done
for unit in swvault-installer-r2-sync.service swvault-production-web.service swvault-autoupdate.service; do
    if systemctl is-active --quiet "$unit"; then echo "Wait for $unit to finish; timers are paused" >&2; exit 1; fi
done
files=(lib.sh swvault-admin.sh installer-r2-sync.sh enable-installer-r2-sync.sh production-release.sh production-web-update.sh enable-production-web-update.sh)
for f in "${files[@]}"; do [[ -f "$src/$f" ]]; bash -n "$src/$f"; done
backup="$(mktemp -d "$live/data/updater-before-1.5.XXXXXX")"
chmod 700 "$backup"
for f in "${files[@]}"; do [[ ! -e "$live/$f" ]] || cp -p "$live/$f" "$backup/$f"; done
cp -p "$live/team.json" "$backup/team.json"
if [[ -f "$live/data/invites/client-team.json" ]]; then cp -p "$live/data/invites/client-team.json" "$backup/client-team.json"; fi
for f in "${files[@]}"; do install -m 755 "$src/$f" "$live/$f"; done
# shellcheck disable=SC1091
source "$live/lib.sh"
publish_client_config
# New consumers default to the official public repo. Preserve existing config/credentials.
if [[ ! -e "$DATA_DIR/installer-r2-sync.env" ]]; then
    (umask 077; printf '%s\n' 'GITHUB_RELEASE_REPO=silverace71/solidworks-vault' 'INSTALLER_DELIVERY=local' 'INSTALLER_REQUIRED=false' > "$DATA_DIR/installer-r2-sync.env")
fi
printf 'Updater scripts installed. Backup: %s\n' "$backup"
printf 'Timers are paused. Follow migration guide: configure delivery, web dry-run, web update, pilot Windows, installer sync, then timers.\n'
