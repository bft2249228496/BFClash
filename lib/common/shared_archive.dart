import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:bfclash/models/models.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart';

const gateEntry = 'bfgate.json';
const _limit = 32 * 1024 * 1024;

void _checkSize(Archive archive) {
  if (archive.length > 256 ||
      archive.fold<int>(0, (n, file) => n + file.size) > _limit) {
    throw const FormatException('Shared backup exceeds archive limits');
  }
}

Map<String, dynamic>? gateData(Archive archive) {
  final file = archive.findFile(gateEntry);
  if (file == null) return null;
  _checkSize(archive);
  final data = jsonDecode(utf8.decode(file.content));
  if (data is! Map<String, dynamic> || data['schema'] != 2) {
    throw const FormatException('Unsupported BFGate backup');
  }
  return data;
}

Uint8List preserveGateSettings(Uint8List local, Uint8List? previous) {
  if (local.length > _limit || (previous?.length ?? 0) > _limit) {
    throw const FormatException('Shared backup exceeds 32 MiB');
  }
  final archive = ZipDecoder().decodeBytes(local);
  _checkSize(archive);
  if (archive.findFile('config.json') == null ||
      archive.findFile('database.sqlite') == null) {
    throw const FormatException('Incomplete BFClash backup');
  }
  if (previous == null) return local;
  final old = ZipDecoder().decodeBytes(previous);
  _checkSize(old);
  final gate = gateData(old);
  if (gate == null) {
    if (old.findFile('config.json') == null) {
      throw const FormatException('Unknown remote archive');
    }
    return local;
  }
  if (!archive.files.any(
    (file) => file.name.startsWith('profiles/') && file.name.endsWith('.yaml'),
  )) {
    throw const FormatException(
      'Cannot replace shared subscriptions with an empty backup',
    );
  }
  final rows = gate.remove('profiles');
  if (rows is List) {
    gate['scheduledIds'] = [
      for (final row in rows.cast<Map<String, dynamic>>())
        if (row['gateScheduled'] == true && row['profileId'] is String)
          row['profileId'],
    ];
    gate['scheduledSources'] = [
      for (final row in rows.cast<Map<String, dynamic>>())
        if (row['gateScheduled'] == true &&
            row['profileId'] == null &&
            row['sourceUrl'] is String)
          row['sourceUrl'],
    ];
  }
  archive.addFile(ArchiveFile.string(gateEntry, jsonEncode(gate)));
  _checkSize(archive);
  final result = ZipEncoder().encode(archive);
  if (result.length > _limit) throw const FormatException('Backup too large');
  return Uint8List.fromList(result);
}

Future<MigrationData> applyGateProfiles(
  Map<String, dynamic> gate,
  MigrationData native,
  String directory,
) async {
  final rows = gate['profiles'];
  if (rows is! List || rows.isEmpty || rows.length > 128) {
    throw const FormatException('Invalid BFGate profile list');
  }
  final profiles = <Profile>[];
  final files = <int, String>{};
  final remaining = [...native.profiles];
  int? active;
  final items = rows.cast<Map<String, dynamic>>();
  final ids = <int>{};
  for (final row in items) {
    final value = row['profileId'];
    if (value == null) continue;
    final id = value is String ? int.tryParse(value) : null;
    if (id == null || id <= 0 || id.toString() != value || !ids.add(id)) {
      throw const FormatException('Invalid or duplicate profileId');
    }
  }
  for (final row in items) {
    final sharedId = int.tryParse(row['profileId'] as String? ?? '');
    final name = (row['name'] as String).trim();
    final url = row['sourceUrl'] as String? ?? '';
    final uri = Uri.tryParse(url);
    final yaml = row['yaml'] as String;
    if (name.isEmpty ||
        name.length > 512 ||
        yaml.trim().isEmpty ||
        yaml.length > 10000000 ||
        (url.isNotEmpty &&
            (uri == null ||
                uri.host.isEmpty ||
                !const {'http', 'https'}.contains(uri.scheme)))) {
      throw const FormatException('Invalid BFGate profile');
    }
    final index = remaining.indexWhere(
      (p) => sharedId != null
          ? p.id == sharedId
          : !ids.contains(p.id) &&
                p.url == url &&
                (url.isNotEmpty || p.label == name),
    );
    final key = url.isEmpty ? 'local:$name' : url;
    var id = int.parse(
      sha256.convert(utf8.encode(key)).toString().substring(0, 15),
      radix: 16,
    );
    while (ids.contains(id) ||
        files.containsKey(id) ||
        native.profiles.any((p) => p.id == id)) {
      id++;
    }
    final original = index < 0
        ? Profile.normal(label: name, url: url).copyWith(id: sharedId ?? id)
        : remaining.removeAt(index);
    final selected = row['selectedMap'];
    final profile = original.copyWith(
      label: name,
      url: url,
      order: profiles.length,
      selectedMap: selected == null
          ? original.selectedMap
          : Map<String, String>.from(selected as Map),
      lastUpdateDate: DateTime.fromMillisecondsSinceEpoch(
        row['updatedAtMs'] as int? ?? 0,
      ),
    );
    profiles.add(profile);
    files[profile.id] = yaml;
    if (row['active'] == true) active ??= profile.id;
  }
  await Directory(join(directory, 'profiles')).create(recursive: true);
  for (final entry in files.entries) {
    await File(
      join(directory, 'profiles', '${entry.key}.yaml'),
    ).writeAsString(entry.value);
  }
  return native.copyWith(
    configMap: {
      ...?native.configMap,
      if (native.configMap == null) 'gateProfilesOnly': true,
      'currentProfileId': active ?? profiles.first.id,
    },
    profiles: profiles,
    links: native.links
        .where((e) => e.profileId == null || files.containsKey(e.profileId))
        .toList(),
    proxyGroups: native.proxyGroups
        .where((e) => e.profileId == null || files.containsKey(e.profileId))
        .toList(),
  );
}
