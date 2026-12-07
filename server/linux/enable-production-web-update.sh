#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
[[ $EUID == 0 ]] || die 'Run with sudo'
[[ -f "$DATA_DIR/installer-r2-sync.env" ]] || die 'Configure installer-r2-sync.env first'
cat >/etc/systemd/system/swvault-production-web.service <<UNIT
[Unit]
Description=SWVault verified prod web update
After=network-online.target docker.service
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/bin/bash $SWVAULT_DIR/production-web-update.sh
TimeoutStartSec=15min
UNIT
cat >/etc/systemd/system/swvault-production-web.timer <<'UNIT'
[Unit]
Description=Check production web releases hourly
[Timer]
OnCalendar=hourly
Persistent=true
RandomizedDelaySec=10m
[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now swvault-production-web.timer
systemctl list-timers swvault-production-web.timer --no-pager
