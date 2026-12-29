import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bfclash/common/shared_archive.dart';
import 'package:bfclash/common/task.dart';
import 'package:bfclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('dav-test'));
  tearDown(() => root.deleteSync(recursive: true));
  final gate = {
    'schema': 2,
    'mode': 'dark',
    'meters': [
      {'name': 'onlyGate'},
    ],
    'profiles': [
      {
        'name': 'renamed',
        'sourceUrl': 'https://example.org/sub',
        'yaml': 'proxies: []',
        'active': true,
        'updatedAtMs': 1000,
      },
    ],
  };
  Uint8List encode(Archive a) => Uint8List.fromList(ZipEncoder().encode(a));
  final first = encode(
    Archive()..addFile(ArchiveFile.string(gateEntry, jsonEncode(gate))),
  );
  test(
    'Gate-first ZIP restores profiles without injecting app settings',
    () async {
      final file = File('${root.path}/backup.zip')..writeAsBytesSync(first);
      final data = await readBackupArchive(
        backupFilePath: file.path,
        restoreDirPath: '${root.path}/temp',
        homeDirPath: root.path,
      );
      expect(data.configMap?['gateProfilesOnly'], true);
      expect(data.configMap?['currentProfileId'], data.profiles.single.id);
      expect(
        File(
          '${root.path}/profiles/${data.profiles.single.id}.yaml',
        ).readAsStringSync(),
        'proxies: []',
      );
    },
  );
  test(
    'profiles-only restore uses local BFClash options and ignores embedded private files',
    () async {
      final bundle = encode(
        Archive()
          ..addFile(ArchiveFile.string(gateEntry, jsonEncode(gate)))
          ..addFile(ArchiveFile.string('config.json', '{"version":1}'))
          ..addFile(ArchiveFile.string('scripts/2.js', 'old')),
      );
      final file = File('${root.path}/backup.zip')..writeAsBytesSync(bundle);
      final data = await readBackupArchive(
        backupFilePath: file.path,
        restoreDirPath: '${root.path}/temp',
        homeDirPath: root.path,
        onlyProfiles: true,
        localProfiles: [
          Profile.normal(
            url: 'https://example.org/sub',
          ).copyWith(id: 73, autoUpdate: false, scriptId: 2),
        ],
      );
      expect(data.profiles.single.autoUpdate, false);
      expect(data.profiles.single.scriptId, 2);
      expect(data.configMap?['currentProfileId'], 73);
      expect(File('${root.path}/scripts/2.js').existsSync(), false);
    },
  );
  test(
    'native upload preserves Gate settings without stale subscription overlay',
    () {
      final local = encode(
        Archive()
          ..addFile(ArchiveFile.string('config.json', '{}'))
          ..addFile(ArchiveFile.string('profiles/1.yaml', 'proxies: []'))
          ..addFile(ArchiveFile.string('database.sqlite', 'private db')),
      );
      final result = ZipDecoder().decodeBytes(
        preserveGateSettings(local, first),
      );
      final settings = gateData(result)!;
      expect(settings['mode'], 'dark');
      expect(settings['meters'], gate['meters']);
      expect(settings.containsKey('profiles'), false);
      expect(
        utf8.decode(result.findFile('database.sqlite')!.content),
        'private db',
      );
      expect(
        () => preserveGateSettings(local, Uint8List.fromList([1, 2, 3])),
        throwsA(anything),
      );
    },
  );
  test(
    'shared profile keeps native id, selection, rules and automation',
    () async {
      final native = MigrationData(
        configMap: const {'version': 1},
        profiles: [
          Profile.normal(
            url: 'https://example.org/sub',
          ).copyWith(id: 42, autoUpdate: false, selectedMap: const {'g': 'n'}),
        ],
      );
      final result = await applyGateProfiles(gate, native, root.path);
      expect(result.profiles.single.id, 42);
      expect(result.profiles.single.selectedMap, {'g': 'n'});
      expect(result.profiles.single.autoUpdate, false);
      expect(result.profiles.single.label, 'renamed');
      expect(result.configMap?['currentProfileId'], 42);
    },
  );

  test(
    'shared IDs survive rename, URL rotation and ordering beyond JS precision',
    () async {
      const a = 341087993429233664, b = 341087993429233665;
      final native = MigrationData(
        profiles: [
          Profile.normal(
            url: 'https://example.org/old',
          ).copyWith(id: a, scriptId: 9, order: 0),
          Profile.normal(
            url: 'https://example.org/b',
          ).copyWith(id: b, order: 1),
        ],
      );
      final rows = [
        for (final id in [b, a])
          {
            'profileId': id.toString(),
            'name': 'renamed $id',
            'sourceUrl': 'https://example.org/$id',
            'yaml': 'proxies: []',
            'active': id == a,
          },
      ];
      final out = await applyGateProfiles(
        {'profiles': rows},
        native,
        root.path,
      );
      expect(out.profiles.map((p) => p.id), [b, a]);
      expect(out.profiles.map((p) => p.order), [0, 1]);
      expect(out.profiles.last.scriptId, 9);
      expect(out.profiles.last.url, 'https://example.org/$a');
      expect(out.configMap?['currentProfileId'], a);
      for (final bad in [
        a.toString(),
        a,
        '../1',
        '-1',
        '01',
        '9223372036854775808',
      ]) {
        await expectLater(
          applyGateProfiles(
            {
              'profiles': [
                rows.last,
                {...rows.first, 'profileId': bad},
              ],
            },
            native,
            root.path,
          ),
          throwsFormatException,
        );
      }
    },
  );
}
