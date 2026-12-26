"""Prepare an isolated BFClash beta source tree with a pinned BFCore."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZipFile

REPO = 'bft2249228496/BFCore'
TARGETS = {
    'android': ('android-arm64-v8a', 'libclash.so'),
    'macos': ('macos-arm64', 'bfcore'),
    'windows': ('windows-amd64', 'bfcore.exe'),
}
PINS = {
    ('v0.11.0-dev.1', 'android'): '4b3c887c69b8c5e50d752f2b83be9675af5313eb030851af138ca6cc73f15f72',
    ('v0.11.0-dev.1', 'macos'): '50c8fe0dc29b7fbd5ec67847d9ffca574450c0fa4cc471d69310ce83eae20134',
    ('v0.11.0-dev.1', 'windows'): '60b9e90d1aa5aad56b5a454992724ffcbc03bcc7bb5bb954d6d5421d01032370',
}


def output(*cmd):
    return subprocess.check_output(cmd, encoding='utf-8').strip()


def verify_source(source):
    def git(*args):
        return output('git', '-C', source, *args)

    commit = git('rev-parse', 'HEAD')
    pubspec = git('show', f'{commit}:pubspec.yaml')
    if not re.search(r'^version: \d+\.\d+\.\d+-beta\.\d+\+\d+$', pubspec, re.M):
        raise ValueError('Only BFClash beta source is supported')
    hook = git('show', f'{commit}:plugins/setup/setup_hooks/lib/src/bfcore_builder.dart')
    if '.dart_tool/bfcore_override.json' not in hook:
        raise ValueError('Missing BFCore build hook')
    return commit


def resolve(version, platform, checksum):
    if not re.fullmatch(r'v\d+\.\d+\.\d+(?:-[a-z]+\.\d+)?', version):
        raise ValueError('Specify an exact BFCore tag')
    pin = PINS.get((version, platform), checksum)
    if not re.fullmatch('[0-9a-f]{64}', pin or '') or (checksum and checksum != pin):
        raise ValueError('A matching trusted SHA-256 is required')
    return pin


def download(version, target, pin, folder):
    name = f'BFCore-{version}-{target}.zip'
    release = json.loads(output('gh', 'api', '--hostname', 'github.com',
                                f'repos/{REPO}/releases/tags/{version}'))
    if release['draft'] or release['tag_name'] != version:
        raise ValueError('Unexpected release')
    asset, = [a for a in release['assets'] if a['name'] == name]
    if asset['digest'] != f'sha256:{pin}':
        raise ValueError('GitHub digest differs from pin')
    path = folder / name
    with path.open('xb') as stream:
        subprocess.run(['gh', 'api', '--hostname', 'github.com', '-H',
                        'Accept: application/octet-stream',
                        f"repos/{REPO}/releases/assets/{int(asset['id'])}"],
                       stdout=stream, check=True)
    return path


def install(path, version, platform, pin, dest):
    if hashlib.sha256(path.read_bytes()).hexdigest() != pin:
        raise ValueError('Invalid archive checksum')
    target, binary = TARGETS[platform]
    files = [binary]
    if platform == 'android':
        files.extend(['include/bride.h', 'include/libclash.h'])
    with ZipFile(path) as archive:
        meta = json.loads(archive.read('manifest.json'))
        if (meta['version'], meta['target'], meta['profile'], meta['binary']) != (
                version, target, 'full', binary):
            raise ValueError('Incompatible BFCore manifest')
        for name in files:
            data = archive.read(name)
            if hashlib.sha256(data).hexdigest() != meta['sha256'][name]:
                raise ValueError(f'Invalid file checksum for {name}')
            item = dest / name
            item.parent.mkdir(parents=True, exist_ok=True)
            item.write_bytes(data)
        (dest / 'manifest.json').write_bytes(archive.read('manifest.json'))
    config = {'BFCLASH_CORE_ENGINE': 'bfcore'}
    if platform == 'android':
        config['BFCLASH_BFCORE_ANDROID_SO'] = str(dest / binary)
        config['BFCLASH_BFCORE_ANDROID_HEADERS_DIR'] = str(dest / 'include')
    else:
        (dest / binary).chmod(0o755)
        config['BFCLASH_BFCORE_BIN'] = str(dest / binary)
    return config


def prepare(source, dest, version, platform, checksum):
    pin = resolve(version, platform, checksum)
    commit = verify_source(source)
    if any(k.startswith('BFCLASH_BFCORE_') or k == 'BFCLASH_CORE_ENGINE'
           for k in os.environ):
        raise ValueError('Clear conflicting core environment overrides')
    dest.mkdir()
    try:
        with tempfile.TemporaryDirectory(dir=dest) as tmp:
            path = download(version, TARGETS[platform][0], pin, Path(tmp))
            config = install(path, version, platform, pin, dest / 'core')
            snapshot = Path(tmp) / 'source.zip'
            subprocess.run(['git', '-C', source, 'archive', '--format=zip',
                            '-o', snapshot, commit], check=True)
            with ZipFile(snapshot) as archive:
                archive.extractall(dest / 'src')
                for entry in archive.infolist():
                    if entry.external_attr >> 16 & 0o111 and not entry.is_dir():
                        (dest / 'src' / entry.filename).chmod(0o755)
        override = dest / 'src/.dart_tool/bfcore_override.json'
        override.parent.mkdir(exist_ok=True)
        with override.open('x', encoding='utf-8') as stream:
            json.dump(config, stream)
        (dest / 'source.txt').write_text(f'{commit}\n{version}\n{pin}\n')
    except BaseException:
        shutil.rmtree(dest)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--version', required=True)
    parser.add_argument('--platform', choices=TARGETS, required=True)
    parser.add_argument('--sha256')
    args = parser.parse_args()
    if args.out.is_symlink():
        parser.error('Output must be a new directory')
    try:
        prepare(args.source.resolve(), args.out.resolve(), args.version,
                args.platform, args.sha256)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    print(args.out.resolve() / 'src')


if __name__ == '__main__':
    main()
