import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'komari.dart';

class MonitorSettings {
  static const originKey = 'komari.publicOrigin';
  static const backupKey = 'bfMonitorV2';
  static final _expand = RegExp(r'^expandFallback\.v1\.\d+$');
  final prefs = SharedPreferencesAsync();
  String key(String origin) => 'komari.v2.$origin';
  Future<String> address() async => await prefs.getString(originKey) ?? '';
  Future<Map<String, dynamic>> _read(String name) async {
    final data = await prefs.getString(name);
    if (data == null) return {};
    return jsonDecode(data) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> settings(String origin) => _read(key(origin));
  Future<void> save(String origin, Map<String, dynamic> settings) =>
      prefs.setString(key(origin), jsonEncode(settings));
  Future<List<KomariUsage>> snapshot(String origin) async {
    final raw = await prefs.getString('snapshot.${key(origin)}');
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .whereType<Map>()
        .map(KomariUsage.fromSnapshot)
        .toList();
  }

  Future<void> remember(String origin, List<KomariUsage> rows) async {
    await prefs.setString(
      'snapshot.${key(origin)}',
      jsonEncode(rows.map((r) => r.snapshot).toList()),
    );
    await prefs.setString(originKey, origin);
  }

  Future<void> forget(String origin) async {
    await prefs.remove('snapshot.${key(origin)}');
    await prefs.remove(key(origin));
    await prefs.remove(originKey);
  }

  Future<Map<String, dynamic>> export() async {
    final origin = await address();
    final flags = <String, bool>{};
    for (final k in (await prefs.getKeys()).where(_expand.hasMatch)) {
      flags[k] = await prefs.getBool(k) ?? false;
    }
    return {
      'origin': origin,
      'flags': flags,
      'settings': origin.isEmpty ? {} : await settings(origin),
    };
  }

  Future<void> restore(Object? raw, {required bool replace}) async {
    if (raw is! Map) return;
    final origin = raw['origin'];
    if (origin is String && origin.isNotEmpty && origin.length <= 2048) {
      final valid = komariOrigin(origin).origin;
      final incoming = <String, dynamic>{};
      final entries = raw['settings'];
      if (entries is Map) {
        for (final entry in entries.entries) {
          final v = entry.value;
          if (v is! Map || entry.key is! String || entry.key.length > 256) {
            continue;
          }
          final rule = ResetRule.parse(v['rule']?.toString() ?? '');
          final label = v['label'];
          incoming[entry.key] = <String, dynamic>{
            if (rule != null) 'rule': rule.value,
            if (label is String && label.isNotEmpty && label.length <= 256)
              'label': label,
          };
        }
      }
      final current = await settings(valid);
      await save(valid, replace ? incoming : {...incoming, ...current});
      if (replace || (await address()).isEmpty) {
        await prefs.setString(originKey, valid);
      }
    } else if (replace && origin == '') {
      await prefs.remove(originKey);
    }
    final flags = raw['flags'];
    if (flags is Map) {
      final existing = (await prefs.getKeys()).where(_expand.hasMatch).toSet();
      if (replace) {
        for (final k in existing.where((k) => !flags.containsKey(k))) {
          await prefs.remove(k);
        }
      }
      for (final e in flags.entries) {
        if (e.key is String &&
            _expand.hasMatch(e.key) &&
            e.value is bool &&
            (replace || !existing.contains(e.key))) {
          await prefs.setBool(e.key, e.value);
        }
      }
    }
  }
}
