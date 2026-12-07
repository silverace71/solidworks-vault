# SwVault

Self-hosted product data management for SOLIDWORKS teams. SwVault connects a Windows add-in and background agent to a Gitea vault, a lightweight web file browser, and private Cloudflare R2 storage. File checkout locks, explicit check-ins, version history, reviews, roles and subsystem folders help keep shared engineering work organized.

## 1.5 changes

- Three web appearances: Dark (default), Blackout and Light. The folder tree, file cards and details panel remain familiar. Search supports fuzzy names, properties, filter shortcuts, keyboard navigation, sorting, list/grid views and manual refresh.
- Background Git checks default to 120 seconds; locks are checked every other tick. Review and team checks default to five minutes with jitter and bounded error backoff. Regular members skip admin approval queries on updated servers. Older servers are supported with an hourly retry after a denied approval check.
- The browser polls files and locks every two minutes while visible, refreshes folders less often, avoids unchanged DOM redraws and uses content-keyed private thumbnail caching. Optional private R2 preview mirroring is available after a reviewed transfer-service rebuild.
- `main` runs CI and can build preview artifacts. Only `prod` publishes production releases. The release workflow builds the Windows installer, ZIP, checksums, production marker and server archive; all assets must exist before publication.
- Linux can mirror verified universal production installers to public R2 download storage (or deliver locally) and optionally deploys allowlisted web service files with health checks and rollback. It never automatically overwrites live Compose, Cloudflare, Gitea or R2 credentials/configuration.
- Installed Windows agents check for updates automatically. User-confirmed installation remains the default; optional `SWVAULT_AUTO_INSTALL=1` starts installation when SOLIDWORKS is not running (Windows elevation may still be required).

## Install and use

1. Close SOLIDWORKS. Ask your vault administrator for an invite link and run the provided setup installer. Keep its filename, since an invite code may be embedded in it. Only install packages from a trusted team administrator.
2. On a fresh install, enter the HTTPS vault server address supplied by your admin, confirm the discovered settings, and sign in or redeem your invite. Existing installs retain their team config and workspace. The vault normally appears at `C:\SWVault\<Team>`. In SOLIDWORKS, enable SwVault in Tools > Add-Ins if needed.
3. Use Check Out before editing, Check In to publish a new version, and Get Latest to download newer files. Do not place the workspace in OneDrive or another sync provider. Background sync updates metadata and notifications; it does not silently overwrite open or edited CAD files.
4. Open your team's `/swvault/` page to search files, inspect versions and references, download CAD, and launch supported actions on your PC. Accounts administrators can generate replacement passwords; email self-service password recovery is not included by default.

See [user guide](docs/user-guide.md) and [admin guide](docs/admin-guide.md).

## Hosting and storage

For a new Ubuntu/Debian Cloudflare vault, review the official `prod` branch installer and run it on a fresh machine (not on a live vault):

```bash
curl -fsSLo /tmp/swvault-install.sh https://raw.githubusercontent.com/silverace71/solidworks-vault/prod/install.sh
# Review the downloaded script before running it.
sudo bash /tmp/swvault-install.sh
```

The wizard configures the server locally and fetches `prod`, not `main`. It prepares a local-delivery update configuration; opt into automatic timers after successful testing. For a working 1.4 vault, use the non-destructive bootstrap and migration guide instead. No need to rebuild or fork the repository.

- [Cloudflare setup](CLOUDFLARE-SETUP.md) and [fresh VM setup](docs/1.4-FRESH-VM-SETUP.md) describe a fresh deployment. Do not rerun setup or migration commands on a working production vault merely to update its website.
- Keep Gitea, repository metadata, roles and locks at the origin. Keep CAD objects and previews private in R2; public installer assets belong in a separate public bucket/custom domain. Direct LFS transfers use short-lived signed URLs. The existing local verification/cold storage pipeline still matters for uploads and backups.
- Never use a blanket Cloudflare Cache Everything rule on the vault. Only public JS/CSS/icons and versioned public installers may be shared-cache candidates. Private thumbnails, locks, downloads and account APIs must not be cached publicly.
- Read [production updates](docs/production-updates.md) before enabling timers. For migration/recovery only, retain the [1.2.9 to 1.4 migration](docs/1.2.9-TO-1.4-MIGRATION.md) and [backup guide](docs/1.4-CONFIGURATION-AND-BACKUPS.md). Legacy documents describe earlier versions and are not current routine update instructions.

## Development and releases

Windows: .NET 10 SDK, Git for Windows, Inno Setup 6 for EXE packaging, and SOLIDWORKS for actual add-in integration testing.

```powershell
dotnet build SwVault.slnx -c Release
dotnet test SwVault.slnx -c Release
.\scripts\package.ps1 -Version 1.5.0
```

Choose an exact `MAJOR.MINOR.PATCH` commit title on `prod`, or manually run the release workflow on `prod` with the version. Ordinary commits do not release. Only three software assets are attached to GitHub releases; Linux verifies GitHub API SHA-256 digests and generates the R2 manifest locally. The official release and preview builds are universal: no `TEAM_JSON`, `TEAM_ICON_PNG_B64`, `PREVIEW_TEAM_JSON`, GitHub PAT or custom repository secrets required. All teams use the same official public releases from `silverace71/solidworks-vault`, without forks or GitHub accounts. Each server publishes only allowlisted onboarding settings via `/swvault-invites/team-config`; the existing local `team.json`, private credentials and migration hints stay on the server. Existing Windows machine-local settings are preserved across updates; fresh clients store discovered settings in their Windows user profile. Optional server-local `team-icon.png` (PNG, up to 512 x 512 and 128 KiB) is published alongside public client configuration and fetched after first-run confirmation. Use a separate staging VM and HTTPS vault for testing. Do not commit credentials, `.env`, live data, invite codes or locally customized packages. The current Cloudflare server setup still needs its own local R2 and Tunnel credentials.

Local read-only mock browser preview (no server or vault credentials):

```bash
python tools/web-preview.py
```

Open `http://127.0.0.1:8765`. For real operations, use an isolated staging deployment. Run `python -m unittest discover -s tests/web` and `python -m unittest discover -s tests/r2-transfer` (install boto3 and requests), `node tests/web/fuzzy.test.js`, and `node .github/cloudflare/worker.test.mjs` for offline tests. GitHub Actions handles Windows build and integration tests; actual SOLIDWORKS, Cloudflare, SMTP and R2 require staging validation.

## Updates

Use `main` for testing, then open a pull request to protected `prod`. The production workflow publishes tagged releases only on `prod`; Linux verifies a production marker, exact tag commit, and prod ancestry before downloading. Follow [production updates](docs/production-updates.md) for initial migration, timer commands, worker deployment, safe caching, and rollback. Existing legacy `auto-update.sh` is not the Cloudflare updater.

## TODO

- [ ] Validate live R2 preview redirects and bandwidth; choose retention policy for derived preview objects.
- [ ] Add safe opt-in automatic CAD content hydration for clean, closed, previously downloaded files; never overwrite local changes.
- [ ] Add authenticated change notifications to reduce idle polling further.
- [ ] Validate account reset, revoke access tokens when appropriate, and design secure self-service recovery.
- [ ] Add real SOLIDWORKS integration and production smoke tests; review signed Windows installers.
- [ ] Improve automated rollback and independent R2 restore drills.
- [ ] Add optional n8n failure notifications and release approvals.
- [ ] Add native uptime/traffic analytics and optional read-only Cloudflare metrics.
- [ ] Add administrator-controlled web updates and server settings UI.
- [ ] Add live refresh of team settings and branding for already-connected clients.
- [ ] Add your own items here.

## License

[MIT](LICENSE) for original SwVault code and documentation, subject to the contributors' authority to license it. Third-party assemblies, tools and trademarks are not relicensed; see [third-party notices](THIRD-PARTY-NOTICES.md).
