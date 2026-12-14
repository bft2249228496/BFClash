"""Compile the actual release constants and inspect AOT, with no Flutter mocks."""
import subprocess
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile, ZipInfo
from verify_build_channel import check

ROOT = Path(__file__).resolve().parents[1]


class BuildChannelTest(unittest.TestCase):
    def test_production_compilation(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / 'main.dart'
            binary = source.with_suffix('.exe')
            uri = (ROOT / 'lib/common/build_channel.dart').as_uri()
            source.write_text(f"import '{uri}';\nvoid main() => print(compiledAppEnvironment());\n")
            for env, beta in [(None, None), (None, 'false'), ('stable', None),
                              ('pre', 'false'), ('stable', 'true'), ('stable', '0'),
                              ('unknown', 'true'), ('pre', 'true'), ('stable', 'false')]:
                with self.subTest(env=env, beta=beta):
                    defines = [f'-D{k}={v}' for k, v in [('APP_ENV', env), ('APP_BETA', beta)] if v]
                    result = subprocess.run(['dart', 'compile', 'exe', *defines, str(source),
                                             '-o', str(binary)], capture_output=True, text=True)
                    if (env, beta) not in [('pre', 'true'), ('stable', 'false')]:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn('Release requires explicit', result.stderr + result.stdout)
                        continue
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(subprocess.check_output([binary], text=True).strip(), env)
                    check(binary, env)
                    with self.assertRaises(ValueError):
                        check(binary, 'pre' if env == 'stable' else 'stable')

    def test_macos_framework(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'mac.zip'
            base = 'BFClash.app/Contents/Frameworks/App.framework/'
            for current in ['A', '../wrong']:
                with ZipFile(path, 'w') as z:
                    for name, target in [('App', 'Versions/Current/App'), ('Versions/Current', current)]:
                        link = ZipInfo(base + name)
                        link.external_attr = 0o120755 << 16
                        z.writestr(link, target)
                    z.writestr(base + 'Versions/A/App', b'BFCLASH_CHANNEL_V1|stable|false|END')
                if current == 'A':
                    check(path, 'stable')
                else:
                    with self.assertRaises(ValueError):
                        check(path, 'stable')

    def test_final_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = Path(directory) / 'stable.apk'
            for raw in [b'missing', b'BFCLASH_CHANNEL_V1|pre|true|END',
                        b'BFCLASH_CHANNEL_V1|stable|false|ENDBFCLASH_CHANNEL_V1|pre|true|END']:
                with ZipFile(apk, 'w') as z:
                    z.writestr('lib/arm64-v8a/libapp.so', raw)
                    z.writestr('env.json', 'BFCLASH_CHANNEL_V1|stable|false|END')
                with self.assertRaises(ValueError):
                    check(apk, 'stable')


if __name__ == '__main__':
    unittest.main()
