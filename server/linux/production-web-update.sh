#!/usr/bin/env bash
# Optional production web updater. Intentionally never touches compose, R2, data,
# credentials, Gitea, the transfer service, or arbitrary paths in a release tar.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
source "$SWVAULT_DIR/production-release.sh"
[[ $EUID == 0 ]] || die 'Run with sudo'
[[ $# -le 1 && ( $# == 0 || "$1" == --dry-run ) ]] || die 'Usage: production-web-update.sh [--dry-run]'
config="$DATA_DIR/installer-r2-sync.env"
[[ -f "$config" && "$(stat -c %u "$config")" == 0 && -z "$(find "$config" -perm /022 -print)" ]] || die 'Configure root-owned installer-r2-sync.env first'
source "$config"
repo="${GITHUB_RELEASE_REPO:-silverace71/solidworks-vault}"
mkdir -p "$DATA_DIR"
exec 9>"$DATA_DIR/production-deploy.lock"
flock -n 9 || exit 0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
select_production_release "$repo" "$work" || { say 'No production release yet'; exit 0; }
version="$(jq -r .version "$work/production.json")"
marker="$DATA_DIR/production-web-version"
current="$(cat "$marker" 2>/dev/null || echo 0.0.0)"
[[ "$current" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'Invalid installed version marker'
if [[ "$version" == "$current" || "$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -1)" != "$version" ]]; then say "Web already at $current"; exit 0; fi
url="$(jq -r '.assets[] | select(.name == "swvault-server.tar.gz") | .browser_download_url' "$work/release.json")"
[[ "$url" == "https://github.com/$repo/releases/download/v$version/swvault-server.tar.gz" ]] || die 'Missing production server archive'
curl -fSsL --retry 2 --max-time 300 "$url" -o "$work/server.tar.gz"
[[ "$(stat -c %s "$work/server.tar.gz")" == "$(jq -r .serverSize "$work/production.json")" ]] || die 'Server archive size mismatch'
[[ "$(sha256sum "$work/server.tar.gz" | cut -d' ' -f1)" == "$(jq -r .serverSha256 "$work/production.json")" ]] || die 'Server archive checksum mismatch'
# Only extract explicitly known regular files; no traversal, symlink or permissions from archive.
python3 - "$work/server.tar.gz" "$work/stage" <<'PY'
import pathlib, sys, tarfile
names = ['browser.py','invites.py','web/index.html','web/app.css','web/app.js','web/fuzzy.js','web/icon.svg']
root = pathlib.Path(sys.argv[2]); root.mkdir()
with tarfile.open(sys.argv[1], 'r:gz') as t:
    for name in names:
        path = 'server/linux/invites/' + name
        matches = [m for m in t.getmembers() if m.name == path]
        if len(matches) != 1 or not matches[0].isfile() or matches[0].size > 4*1024*1024:
            raise SystemExit('Missing/unsafe web asset: ' + path)
        dest = root / name; dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(t.extractfile(matches[0]).read())
PY
python3 -m py_compile "$work/stage/"*.py
[[ -s "$DATA_DIR/invites/client-team.json" ]] || die "Publish local client configuration before deploying universal web release"
if [[ "${1:-}" == --dry-run ]]; then say "Verified prod $version; no live changes"; exit 0; fi
files=(browser.py invites.py web/index.html web/app.css web/app.js web/fuzzy.js web/icon.svg)
backup="$DATA_DIR/web-rollback-$(date -u +%Y%m%dT%H%M%SZ)"
mkdir -p -m 700 "$backup"
for f in "${files[@]}"; do [[ -f "$SWVAULT_DIR/invites/$f" && ! -L "$SWVAULT_DIR/invites/$f" ]] || die "Missing live file $f"; mkdir -p "$backup/$(dirname "$f")"; cp -p "$SWVAULT_DIR/invites/$f" "$backup/$f"; done
rollback() {
    echo "Web update failed; restoring $backup" >&2
    for f in "${files[@]}"; do cp -p "$backup/$f" "$SWVAULT_DIR/invites/$f"; done
    compose restart invites || true
}
trap 'rollback; rm -rf "$work"' ERR
for f in "${files[@]}"; do install -m 644 "$work/stage/$f" "$SWVAULT_DIR/invites/$f.new"; mv -f "$SWVAULT_DIR/invites/$f.new" "$SWVAULT_DIR/invites/$f"; done
compose restart invites
healthy=false
for i in $(seq 1 30); do
    if curl -fsS -m 5 http://127.0.0.1:3100/health | jq -e '.ok == true' >/dev/null && curl -fsS -m 5 http://127.0.0.1:3100/swvault/ | grep -q 'SwVault Files' && curl -fsS -m 5 http://127.0.0.1:3100/team-config | jq -e '.vaultUrl and .name and .localRoot' >/dev/null; then healthy=true; break; fi
    sleep 3
done
if [[ "$healthy" != true ]]; then rollback; die 'New web service failed health check'; fi
printf '%s\n' "$version" > "$marker.new"; mv -f "$marker.new" "$marker"
trap - ERR
say "Web updated to prod $version; rollback files: $backup"
