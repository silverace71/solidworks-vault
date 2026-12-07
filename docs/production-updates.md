# Universal production releases and 1.4 to 1.5 migration

Use `main` for development and `prod` for production. Do not run the legacy `auto-update on` command on Cloudflare. Paths assume `/opt/swvault/server/linux`; verify your actual install path. This is a software update, not a CAD migration.

## GitHub (official maintainer only)

Keep `.git` and local deployment secrets out of commits. Push to `main`, run CI, test the mock browser (`python tools/web-preview.py`, http://127.0.0.1:8765), and use an isolated Linux staging vault plus a Windows VM for real tests. Run **Build main preview (artifact only)** from main; no team variables are required. Use the staging hostname on first launch. Never install the preview on a production PC or publish it to a live vault. After tests, protect `prod`, merge main into prod and check **Publish SwVault release**. The job explicitly requests `contents: write` using GitHub's built-in token. Choose an exact `MAJOR.MINOR.PATCH` commit title on prod or manually run the workflow on prod with that version. Ordinary commits do not publish. Check that the release has `SwVault-Universal-<version>.zip`, its Setup EXE, and `swvault-server.tar.gz`. GitHub computes the SHA-256 digests; the server verifies those, the tag and prod ancestry. The R2 manifest is generated locally, not attached to the GitHub release. Do not reuse a published version. Remove old `TEAM_JSON` / icon / preview variables only after the new workflow passes and production no longer needs old builds. Rotate any accidentally committed secret immediately.

## Existing 1.5 installations: three-asset releases

Before publishing a three-asset release, pause both update timers, wait for any running update services to finish, and back up the three scripts `production-release.sh`, `installer-r2-sync.sh`, and `production-web-update.sh` in your live Linux directory. Copy the replacement versions of all three scripts from reviewed source together (root-owned, mode 755). The web updater only updates web assets; it cannot install its own replacement. No Cloudflare Worker, local secrets, R2 bucket, or database changes are needed. Run the dry runs below against the next universal release and only then re-enable your chosen timers. Do not delete JSON assets from old releases; old clients and servers may depend on them. The new scripts can also read earlier universal releases with GitHub asset digests and exact commit targets; team-branded packages are not eligible. If GitHub omits a digest or verification fails, the updater stops without publishing new installer metadata. Protect prod and release tags; API checksums are integrity checks, not independent code signatures.

## One-time migration from 1.4

Take verified independent backups of Gitea, configuration, data, R2 CAD objects, and local Windows work. Finish check-ins, pause new uploads, and preserve `.env`, team.json, custom logos, Cloudflare Tunnel and all live state. Verify the real server path. Do not run setup.sh, install.sh, or legacy `auto-update on` on this working deployment.

Upload/extract the reviewed 1.5 source ZIP separately, then from its root:

```bash
sudo bash server/linux/bootstrap-universal-update.sh /opt/swvault/server/linux
cd /opt/swvault/server/linux
```

The bootstrap pauses old timers, backs up the updater scripts and publishes the existing public-safe local team config. It does not overwrite Compose or CAD data. New fresh setups already publish client config via `write_team_json`; after editing team.json run `sudo bash ./swvault-admin.sh publish-client-config`. Place an optional local `team-icon.png` (PNG <=512x512 and <=128 KiB) beside team.json before publishing; new clients download it after confirming the host. Existing web logos are not replaced. Keep any legacy `previousVaultUrl` only in local team.json for existing clients, not public discovery. Confirm the advertised repository URL and workspace match your existing vault.

Set or preserve root-owned `data/installer-r2-sync.env`. Default official repo is `silverace71/solidworks-vault`. For public installer R2 delivery see [R2 setup](INSTALLER-R2-NO-GITHUB-SECRETS.md). To serve installers locally instead, set `INSTALLER_DELIVERY=local`, `GITHUB_RELEASE_REPO=silverace71/solidworks-vault`, `INSTALLER_REQUIRED=false` (no installer bucket required). CAD storage is independent. Use `sudo chown root:root data/installer-r2-sync.env && sudo chmod 600 data/installer-r2-sync.env`. Enable no timers until the pilot succeeds.

```bash
sudo bash ./production-web-update.sh --dry-run
sudo bash ./production-web-update.sh
curl -fsS http://127.0.0.1:3100/team-config | jq .
```

Verify web login, themes, search, permissions, and the HTTPS discovery endpoint `/swvault-invites/team-config`. Existing sessions may need sign-in again. Before advertising the installer, test an official release EXE on a backed-up existing 1.4 PC, plus a fresh Windows VM. Confirm existing workspace, account, locks and R2 uploads work; fresh users enter the vault hostname, then sign in or redeem invite. The installer preserves existing machine-local team settings and existing user data. Do not uninstall first. For a new vault, sign in as admin first to initialize the repository.

```bash
sudo bash ./installer-r2-sync.sh --dry-run
sudo bash ./installer-r2-sync.sh
curl -fsS http://127.0.0.1:3100/installer/latest | jq .
```

Confirm `DRY RUN PASS` for the intended new release, then successful publication and R2 delivery if configured. The installer sync verifies the universal package and checks onboarding before publishing. To enable hourly automatic checking after the pilot:

```bash
sudo bash ./enable-installer-r2-sync.sh
sudo bash ./enable-production-web-update.sh
systemctl list-timers 'swvault-*' --no-pager
```

The web updater copies only `browser.py`, `invites.py`, and standard web assets, preserving local logos, `.env`, database, data and storage configuration. It backs up the old files, restarts invites and checks health and discovery. It does not automatically update the transfer-service image, Compose, or deployment scripts. Both timers check hourly with jitter; no build requests to GitHub. Use `--repair` to reverify and republish an equal version when R2 delivery is broken. Disable timers for manual mode. Do not run the legacy auto-updater.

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

Each independent deployment uses the same official public release repository, its own local team configuration, and optionally its own public installer bucket and local rclone credentials. No fork required. n8n is optional for monitoring GitHub releases or Actions failures, Slack/email notifications, or creating review tasks. Do not put R2 or admin credentials in a public workflow. Native GitHub Actions and systemd provide the actual release/update engine; n8n must not bypass prod approvals or directly deploy unreviewed changes.
