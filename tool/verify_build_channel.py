#!/usr/bin/env python3
"""Check the Dart environment inside a release binary, not an adjacent file."""
import argparse
import re
import stat
import zipfile
from pathlib import Path

STAMP = re.compile(rb'BFCLASH_CHANNEL_V1\|([^|\0]{0,32})\|([^|\0]{0,12})\|END')
PAYLOAD = re.compile(r'(?:lib/[^/]+/libapp\.so|(?:.*/)?data/app\.so|'
                     r'(?:.*/)?App\.framework/(?:Versions/A/)?App)$')


def verify(data, expected):
    stamps = set(STAMP.findall(data))
    required = (expected.encode(), b'false' if expected == 'stable' else b'true')
    if stamps != {required}:
        raise ValueError(f'expected {required}, found {stamps or "no compiled channel"}')


def check(path, expected):
    if path.suffix.lower() in {'.apk', '.zip'}:
        with zipfile.ZipFile(path) as archive:
            files = [f for f in archive.infolist() if PAYLOAD.fullmatch(f.filename)]
            if not files or len({f.filename for f in files}) != len(files):
                raise ValueError('missing or duplicate Dart AOT payload')
            names = {f.filename for f in files}
            for entry in files:
                if stat.S_ISLNK(entry.external_attr >> 16):
                    # ditto preserves the two standard macOS framework links.
                    prefix = entry.filename.removesuffix('/App')
                    current = prefix + '/Versions/Current'
                    if not (prefix.endswith('/App.framework') and
                            archive.read(entry) == b'Versions/Current/App' and
                            prefix + '/Versions/A/App' in names and
                            archive.namelist().count(current) == 1 and
                            stat.S_ISLNK(archive.getinfo(current).external_attr >> 16) and
                            archive.read(current) == b'A'):
                        raise ValueError('unexpected AOT symlink')
                    continue
                verify(archive.read(entry), expected)
    else:
        verify(path.read_bytes(), expected)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('channel', choices=['stable', 'pre', 'dev'])
    parser.add_argument('paths', type=Path, nargs='+')
    args = parser.parse_args()
    for artifact in args.paths:
        try:
            check(artifact, args.channel)
        except (OSError, ValueError, zipfile.BadZipFile) as exc:
            parser.error(f'{artifact.name}: {exc}')
        print(f'{artifact.name}: verified compiled {args.channel} channel')
