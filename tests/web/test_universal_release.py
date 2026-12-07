import importlib.util
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'server/linux/invites'))
with patch.dict(os.environ, {'ORG': 'testorg', 'REPO': 'cad'}):
    import invites
spec = importlib.util.spec_from_file_location('release_manifest', ROOT / '.github/scripts/r2_release_manifest.py')
manifest = importlib.util.module_from_spec(spec)
spec.loader.exec_module(manifest)

class UniversalConfigTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.config = Path(self.tmp.name) / 'client-team.json'
        self.data = {'name': 'Test', 'vaultUrl': 'https://vault.example.org/testorg/cad.git',
                     'localRoot': r'C:\SWVault\Test', 'downloadAllOnJoin': True,
                     'directR2Uploads': True, 'previousVaultUrl': 'https://old.example.org/testorg/cad.git',
                     'inviteCode': 'SECRET', 'password': 'SECRET', 'r2Secret': 'SECRET'}
    def load(self):
        self.config.write_text(json.dumps(self.data))
        with patch.object(invites, 'STATE_DIR', self.tmp.name):
            return invites.public_team_config()
    def test_allowlist(self):
        status, result = self.load()
        self.assertEqual(200, status)
        self.assertEqual(set(result), {'name', 'vaultUrl', 'localRoot', 'downloadAllOnJoin', 'directR2Uploads'})
        self.assertNotIn('SECRET', json.dumps(result))
    def test_nested_value_not_exposed(self):
        self.data['admin'] = {'secret': 'SECRET'}
        _, result = self.load()
        self.assertNotIn('admin', result)
    def test_wrong_repo_or_scheme(self):
        for url in ('http://vault.example.org/testorg/cad.git', 'https://vault.example.org/testorg/other.git', 'https://user:secret@vault.example.org/testorg/cad.git'):
            self.data['vaultUrl'] = url
            with self.assertRaises(invites.ApiError) as error:
                self.load()
            self.assertEqual(503, error.exception.status)
    def test_icon_bounds(self):
        import struct
        icon = Path(self.tmp.name) / 'client-team-icon.png'
        png = b'\x89PNG\r\n\x1a\n' + b'\x00\x00\x00\x0dIHDR' + struct.pack('>II', 128, 128)
        icon.write_bytes(png)
        with patch.object(invites, 'STATE_DIR', self.tmp.name):
            self.assertEqual(png, invites.public_team_icon())
            icon.write_bytes(png[:16] + struct.pack('>II', 99999, 99999))
            with self.assertRaises(invites.ApiError):
                invites.public_team_icon()
    def test_missing_config(self):
        with patch.object(invites, 'STATE_DIR', self.tmp.name):
            with self.assertRaises(invites.ApiError):
                invites.public_team_config()

class UniversalManifestTests(unittest.TestCase):
    def package(self, directory, version, extra=None):
        stem = 'SwVault-Universal-' + version
        with zipfile.ZipFile(directory / (stem + '.zip'), 'w') as z:
            z.writestr('swvault-package.json', json.dumps({'version': version}))
            if extra:
                z.writestr(extra, 'private')
        (directory / (stem + '-Setup.exe')).write_bytes(b'MZfake-test-only')
    def test_universal_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp); self.package(p, '1.5.2')
            result = manifest.build_manifest(p, '1.5.2')
            self.assertEqual('SwVault-Universal-1.5.2.zip', result['zip']['file'])
            self.assertEqual(64, len(result['zip']['sha256']))
    def test_reject_embedded_team(self):
        for entry in ('bin/team.json', 'bin/team-icon.png', 'team.json'):
            with tempfile.TemporaryDirectory() as tmp:
                p = Path(tmp); self.package(p, '1.5.2', entry)
                with self.assertRaises(ValueError):
                    manifest.build_manifest(p, '1.5.2')

if __name__ == '__main__':
    unittest.main()
