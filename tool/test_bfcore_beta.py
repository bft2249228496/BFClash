import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import bfcore_beta as beta


class CorePinTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.archive = self.root / 'asset.zip'
        self.version = 'v1.2.3-dev.4'
        self.dest = self.root / 'out'

    def asset(self, platform, corrupt=False):
        target, binary = beta.TARGETS[platform]
        files = {binary: b'binary'}
        if platform == 'android':
            files.update({'include/bride.h': b'a', 'include/libclash.h': b'b'})
        meta = dict(version=self.version, target=target, binary=binary, profile='full',
                    sha256={k: hashlib.sha256(v).hexdigest() for k, v in files.items()})
        with ZipFile(self.archive, 'w') as archive:
            archive.writestr('manifest.json', json.dumps(meta))
            archive.writestr('../ignored', b'x')
            for name, data in files.items():
                archive.writestr(name, b'changed' if corrupt else data)
        return hashlib.sha256(self.archive.read_bytes()).hexdigest()

    def test_only_exact_version_with_checksum(self):
        for tag in ['main', 'latest', 'v1.2.3/other', 'v1.2']:
            with self.assertRaises(ValueError):
                beta.resolve(tag, 'macos', '0' * 64)
        with self.assertRaises(ValueError):
            beta.resolve(self.version, 'macos', None)
        self.assertEqual(beta.resolve(self.version, 'macos', 'a' * 64), 'a' * 64)

    def test_stable_rejected_before_network(self):
        with patch.object(beta, 'output', side_effect=['abc', 'version: 1.0.31+4324']):
            with self.assertRaisesRegex(ValueError, 'beta source'):
                beta.prepare(self.root, self.dest, self.version, 'windows', 'a' * 64)
        self.assertFalse(self.dest.exists())

    def test_targets_and_allowlist(self):
        for platform in beta.TARGETS:
            pin = self.asset(platform)
            config = beta.install(self.archive, self.version, platform, pin, self.dest)
            self.assertFalse((self.root / 'ignored').exists())
            self.assertEqual(config['BFCLASH_CORE_ENGINE'], 'bfcore')
            key = 'BFCLASH_BFCORE_BIN'
            if platform == 'android':
                key = 'BFCLASH_BFCORE_ANDROID_SO'
                headers = Path(config['BFCLASH_BFCORE_ANDROID_HEADERS_DIR'])
                self.assertTrue((headers / 'bride.h').is_file())
            self.assertEqual(Path(config[key]).read_bytes(), b'binary')

    def test_mismatch_fails_closed(self):
        pin = self.asset('macos')
        for target, version, digest in [('windows', self.version, pin),
                                        ('macos', 'v1.0.0', pin),
                                        ('macos', self.version, '0' * 64)]:
            with self.assertRaises(ValueError):
                beta.install(self.archive, version, target, digest, self.dest)
        pin = self.asset('macos', corrupt=True)
        with self.assertRaisesRegex(ValueError, 'file checksum'):
            beta.install(self.archive, self.version, 'macos', pin, self.dest)

    @patch.object(beta, 'verify_source', return_value='abc')
    @patch.object(beta, 'download', side_effect=OSError('offline'))
    def test_cleanup_preserves_existing_output(self, download, verify):
        with self.assertRaises(OSError):
            beta.prepare(self.root, self.dest, self.version, 'macos', '0' * 64)
        self.assertFalse(self.dest.exists())
        self.dest.mkdir()
        with self.assertRaises(FileExistsError):
            beta.prepare(self.root, self.dest, self.version, 'macos', '0' * 64)
        self.assertTrue(self.dest.exists())
        download.assert_called_once()


if __name__ == '__main__':
    unittest.main()
