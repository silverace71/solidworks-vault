# Production releases and updating a Cloudflare vault (1.5)

Use `main` for development and `prod` for release. Do not run the legacy `auto-update on` command on Cloudflare. These instructions assume a working Cloudflare 1.4 deployment and public GitHub repo; a fresh vault should follow the fresh-VM guide first. Paths below assume `/opt/swvault/server/linux` (adjust if different).

## GitHub

Keep the repository's `.git` directory when replacing files in GitHub Desktop. Commit on main, push, run CI and test the read-only web preview (`python tools/web-preview.py`, http://127.0.0.1:8765). For functional testing use a separate Linux vault, tunnel hostname, private R2 bucket, test users and Windows VM. Configure repository variable `PREVIEW_TEAM_JSON` with staging's public-safe team config; run **Build main preview (artifact only)** on main, download its Actions artifact, and install only in the test VM. Do not publish that installer. Set `TEAM_JSON` to production team config (no password, PAT or invite code), and optional `TEAM_ICON_PNG_B64`. Set Actions permissions to allow the production workflow `contents: write`. Create `prod` from the known-good production branch if missing, then merge reviewed main changes via PR. Protect `prod` against force pushes/direct pushes, require CI checks, and restrict tag/release modification to maintainers. `version.txt` is now 1.5; calculated patch is commit count since that change. Only prod push/manual dispatch publishes a numbered release containing ZIP, EXE, `manifest.json`, `production.json`, and `swvault-server.tar.gz`. Check all are present. Do not reuse an already published version.

## One-time installation of updater scripts

Take verified backups of `.env`, team.json, custom logos, data, Gitea database and independent R2 CAD storage first. Ensure there are no active uploads. Upload the source ZIP to Linux and extract it into a temporary directory; never overwrite the live server wholesale. In the extracted repository root:

```bash
LIVE=/opt/swvault/server/linux
sudo cp server/linux/{installer-r2-sync,enable-installer-r2-sync,production-release,production-web-update,enable-production-web-update}.sh "$LIVE/"
cd "$LIVE"
sudo chmod 755 {installer-r2-sync,enable-installer-r2-sync,production-release,production-web-update,enable-production-web-update}.sh
```

Keep or create `data/installer-r2-sync.env` (root owned, mode 600), following [installer R2 setup](INSTALLER-R2-NO-GITHUB-SECRETS.md). It must point to **your own trusted public GitHub repo** and **your own public installer bucket**. No GitHub PAT required. Credentials for the public installer R2 bucket stay in the root-owned local rclone config. The public releases must contain the correct team's installer. Use `sudo systemctl disable --now swvault-autoupdate.timer swvault-autoupdate.path` only if the old units exist; never enable that legacy updater on Cloudflare.

```bash
sudo bash ./production-web-update.sh --dry-run
sudo bash ./production-web-update.sh
sudo bash ./installer-r2-sync.sh --dry-run
sudo bash ./installer-r2-sync.sh
sudo bash ./enable-installer-r2-sync.sh
sudo bash ./enable-production-web-update.sh
systemctl list-timers 'swvault-*' --no-pager
```

The web updater copies only `browser.py`, `invites.py`, and the standard web assets, preserving custom logos, `.env`, database, data and storage configuration. It backs up the old files, restarts invites and checks health. A restart invalidates web sessions; users sign in again. It does not update transfer-service image, compose or deployment scripts. Review and deploy those manually. Both timers check hourly with jitter; no rebuild request is sent to GitHub. The installer script verifies hashes, R2 readback, public URLs and range requests before advertising. If equal version is already published but missing in R2, use `sudo bash ./installer-r2-sync.sh --repair`; do not downgrade. Verify `X-SwVault-Installer-Source: r2` with a HEAD request (see PDF). If origin fallback occurs, check Worker route and env. The legacy Accounts update control may remain unavailable; manage these timers with systemd.

## Optional private preview offload

The normal browser cache is private, stable by thumbnail content, and needs no R2 changes. To enable optional signed preview downloads after staging tests, copy the new `server/linux/r2-transfer/service.py` from reviewed source into `$LIVE/r2-transfer/`, preserving the old copy. In a maintenance window when uploads are idle: `sudo docker compose build r2-transfer` then `sudo docker compose up -d --no-deps r2-transfer` from live directory (use your actual compose config). The preview route is internal only; Caddy must not expose `/internal/*`. Keep the CAD bucket private. Enable by `sudo touch data/invites/enable-r2-previews`; disable by removing that marker. The coordinator uses its existing scoped R2 credential, stores small JPEGs under `previews/v1/` by SHA-256, and returns 15-minute signed URLs; the browser falls back to its authorized origin preview if signing fails. Origin auth is still required on cache misses. Optional offload may increase Class A/B operations; a private lifecycle on `previews/v1/` only can delete derived previews (Git regenerates them). Never expire `lfs/` objects. Do not publish CAD previews to the public installer bucket.

## Cloudflare cache rules

For public assets only, eligible for cache at most 5 minutes: `/swvault/app.css`, `/swvault/app.js`, `/swvault/fuzzy.js`, `/swvault/icon.svg` (and equivalent `/swvault-invites/` paths if used). Respect query strings (version parameter), origin cache headers, and exclude all other vault paths. On the download hostname, cache versioned `/releases/` public artifacts where supported, not an invite-code URL or changing latest metadata; large installer assets can be delivered directly from R2 even if they exceed CDN cache limits. Deploy `.github/cloudflare/swvault-installer-r2-worker.js` to your existing installer Worker with `R2_PUBLIC_BASE=https://downloads.yourdomain` and `TEAM_SLUG=YOURTEAM`. Keep route `vault.yourdomain/swvault-invites/download*`. Verify range support and signed preview separation. No public caching of CAD, `/api/`, login, account, lock, review, or Git/LFS API traffic.

## Windows updates

Installed default-profile clients already check automatically after one minute then every four hours. Tray > Check for updates > Install update. To opt into automatic initiation in 1.5, set user environment variable `SWVAULT_AUTO_INSTALL=1` with PowerShell, exit the tray agent and sign out/in. Set to `0` to return to user-confirmed updates. Auto initiation only occurs when no SOLIDWORKS process is detected; Windows elevation may still require user approval. Keep production and test PCs/VMs separate. `SWVAULT_SYNC_SECONDS` can override 120 seconds (5 to 3600); remove an old override to use new defaults. Metadata sync is not automatic content hydration. Check In and Get Latest remain explicit.

## Diagnostics and rollback

```bash
sudo journalctl -u swvault-installer-r2-sync.service -n 80 --no-pager
sudo journalctl -u swvault-production-web.service -n 80 --no-pager
curl -fsS http://127.0.0.1:3100/health
curl -fsS http://127.0.0.1:3100/installer/latest
```

If web update is unhealthy, automatic rollback restores allowlisted files. If you find a functional issue later, disable the web timer, restore only the files from the printed `data/web-rollback-*` folder into `invites/`, and restart invites; leave version marker intact to avoid reapplying the same broken version. Fix main and publish a newer prod version. For installer issues pause sync and publish a higher-version corrected release; never rewrite an existing version or delete CAD objects. Confirm account password reset on a disposable test user, sign out and test old/new passwords and existing tokens. SMTP/self-service recovery and token revocation are not guaranteed by this release.

## Multi-vault and n8n

Each fork or deployment has its own team config and public release repo, local installer bucket and rclone credentials. The same scripts work with those values; do not send every team a LYNXFSAE-specific installer. n8n is optional for monitoring GitHub releases or Actions failures, Slack/email notifications, or creating review tasks. Do not put R2 or admin credentials in a public workflow. Native GitHub Actions and systemd provide the actual release/update engine; n8n must not bypass prod approvals or directly deploy unsigned changes.
