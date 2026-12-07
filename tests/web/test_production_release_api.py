"""Offline tests for the actual Bash production selector with a fake GitHub API."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / 'server/linux/production-release.sh'
REPO = 'example/swvault'
SHA = 'a' * 40
DIGEST = 'b' * 64


def release(version='1.5.2'):
    names = [f'SwVault-Universal-{version}.zip',
             f'SwVault-Universal-{version}-Setup.exe', 'swvault-server.tar.gz']
    return dict(tag_name=f'v{version}', target_commitish=SHA, draft=False, prerelease=False,
                assets=[dict(name=n, state='uploaded', size=123, digest='sha256:' + DIGEST,
                             browser_download_url=f'https://github.com/{REPO}/releases/download/v{version}/{n}')
                        for n in names])


class ProductionReleaseApiTests(unittest.TestCase):
    def select(self, releases, status='ahead', tag=SHA):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / 'fixture-releases').write_text(json.dumps(releases))
            (root / 'fixture-tag').write_text(json.dumps({'sha': tag}))
            (root / 'fixture-compare').write_text(json.dumps({'status': status}))
            # No network: only the three expected GitHub API requests are allowed.
            command = r'''
set -euo pipefail
die() { echo "$*" >&2; exit 2; }
curl() {
  local url='' out=''
  while (($#)); do
    case "$1" in
      https://*) url="$1" ;;
      -o) shift; out="$1" ;;
    esac
    shift
  done
  case "$url" in
    "https://api.github.com/repos/example/swvault/releases?per_page=30") cp "$WORK/fixture-releases" "$out" ;;
    https://api.github.com/repos/example/swvault/commits/v*) cp "$WORK/fixture-tag" "$out" ;;
    https://api.github.com/repos/example/swvault/compare/*...prod) cp "$WORK/fixture-compare" "$out" ;;
    *) echo "Unexpected URL: $url" >&2; return 1 ;;
  esac
}
source "$SCRIPT"
select_production_release example/swvault "$WORK" || exit 3
'''
            result = subprocess.run(['bash', '-c', command], env={**os.environ, 'WORK': temp, 'SCRIPT': str(SCRIPT)}, capture_output=True, text=True)
            outputs = {p.stem: json.loads(p.read_text()) for p in (root / 'manifest.json', root / 'production.json') if p.exists()}
            return result, outputs

    def test_three_assets(self):
        result, outputs = self.select([release()])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(outputs['manifest'], {'schema': 1, 'version': '1.5.2',
            'zip': {'file': 'SwVault-Universal-1.5.2.zip', 'size': 123, 'sha256': DIGEST},
            'setup': {'file': 'SwVault-Universal-1.5.2-Setup.exe', 'size': 123, 'sha256': DIGEST}})
        self.assertEqual(outputs['production']['serverSha256'], DIGEST)
        self.assertEqual(outputs['production']['serverSize'], 123)

    def test_old_universal_json_ignored(self):
        item = release(); item['assets'] += [{'name': 'manifest.json'}, {'name': 'production.json'}]
        self.assertEqual(self.select([item])[0].returncode, 0)

    def test_numeric_order_and_ignore_preview(self):
        draft = release('9.0.0'); draft['draft'] = True
        preview = release('8.0.0'); preview['prerelease'] = True
        _, outputs = self.select([release('1.5.9'), draft, preview, release('1.5.10')])
        self.assertEqual(outputs['manifest']['version'], '1.5.10')

    def test_legacy_team_package_skipped(self):
        item = release(); item['assets'][0]['name'] = 'SwVault-LYNXFSAE-1.5.2.zip'; item['assets'][1]['name'] = 'SwVault-LYNXFSAE-1.5.2-Setup.exe'
        self.assertEqual(self.select([item])[0].returncode, 3)

    def test_invalid_assets_fail_closed(self):
        for field, value in [('digest', None), ('digest', 'md5:123'), ('size', 0), ('size', 1.5), ('state', 'new'), ('browser_download_url', 'https://other.example/file')]:
            with self.subTest(field=field, value=value):
                item = release(); item['assets'][0][field] = value
                result, outputs = self.select([release('1.5.1'), item]); self.assertEqual(result.returncode, 2, result.stderr); self.assertFalse(outputs)
        for assets in [release()['assets'][:2], release()['assets'] + [release()['assets'][0]]]:
            item = release(); item['assets'] = assets
            self.assertEqual(self.select([item])[0].returncode, 2)

    def test_production_checks(self):
        for status in ['behind', 'diverged', None]:
            self.assertEqual(self.select([release()], status=status)[0].returncode, 2)
        self.assertEqual(self.select([release()], tag='c'*40)[0].returncode, 2)
        item = release(); item['target_commitish'] = 'main'
        self.assertEqual(self.select([item])[0].returncode, 2)
        self.assertEqual(self.select([release()], status='identical')[0].returncode, 0)


if __name__ == '__main__':
    unittest.main()
