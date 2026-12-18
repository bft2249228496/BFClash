import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals, listEquals;

Uri komariOrigin(String input) {
  final uri = Uri.parse(input.trim());
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/'].contains(uri.path)) {
    throw const FormatException();
  }
  return uri;
}

class ResetRule {
  const ResetRule(this.day, this.minute, this.offset);
  final int day;
  final int minute;
  final int offset;
  static ResetRule? parse(String value) {
    final m = RegExp(
      r'^(\d{1,2})@(\d\d):(\d\d)(Z|[+-]\d\d:\d\d)$',
    ).firstMatch(value.trim());
    if (m == null) return null;
    final d = int.parse(m[1]!);
    final h = int.parse(m[2]!);
    final min = int.parse(m[3]!);
    final zone = m[4]!;
    final z = zone == 'Z' ? 0 : int.parse(zone.substring(1, 3));
    final zm = zone == 'Z' ? 0 : int.parse(zone.substring(4));
    if (d < 1 || d > 31 || h > 23 || min > 59 || zm > 59 || z * 60 + zm > 840) {
      return null;
    }
    return ResetRule(
      d,
      h * 60 + min,
      (zone.startsWith('-') ? -1 : 1) * (z * 60 + zm),
    );
  }

  static String two(int n) => n.toString().padLeft(2, '0');
  static String clock(int n) => '${two(n ~/ 60)}:${two(n % 60)}';
  String get zone =>
      offset == 0 ? 'Z' : '${offset < 0 ? '-' : '+'}${clock(offset.abs())}';
  String get value => '$day@${clock(minute)}$zone';
  DateTime next(DateTime now) {
    final local = now.toUtc().add(Duration(minutes: offset));
    DateTime at(int month) {
      final end = DateTime.utc(local.year, month + 1, 0).day;
      return DateTime.utc(local.year, month, min(day, end), 0, minute - offset);
    }

    final next = at(local.month);
    return next.isAfter(now) ? next : at(local.month + 1);
  }
}

class KomariUsage {
  final String name;
  final int used;
  final int limit;
  final bool online;
  final DateTime time;
  final String id, tags, type;
  final int? uptime;
  final DateTime? expiry;
  const KomariUsage(
    this.name,
    this.used,
    this.limit,
    this.online,
    this.time,
    this.id,
    this.tags,
    this.type,
    this.uptime,
    this.expiry,
  );

  bool get longTerm => (expiry?.year ?? 0) >= 2100;
  (ResetRule, String)? rule(String? manual) {
    final override = ResetRule.parse(manual ?? '');
    if (override != null) return (override, 'manual');
    for (final prefix in ['reset=', 'reset-est=']) {
      for (final tag in tags.split(';').map((s) => s.trim())) {
        if (!tag.startsWith(prefix)) continue;
        final r = ResetRule.parse(tag.substring(prefix.length));
        if (r != null) return (r, prefix == 'reset=' ? 'tag' : 'estimate');
      }
    }
    final e = expiry?.toLocal();
    if (e == null || longTerm || e.year < 2000) return null;
    return (
      ResetRule(e.day, e.hour * 60 + e.minute, e.timeZoneOffset.inMinutes),
      'estimate',
    );
  }

  Map<String, dynamic> get node => {
    'uuid': id,
    'name': name,
    'traffic_limit': limit,
    'traffic_limit_type': type,
    'tags': tags,
    'expired_at': expiry?.toUtc().toIso8601String(),
  };
  Map<String, dynamic> get snapshot => {
    ...node,
    'used': used,
    'online': online,
    'time': time.toUtc().toIso8601String(),
    'uptime': uptime,
  };
  static KomariUsage fromSnapshot(Map n) => KomariUsage(
    n['name'],
    n['used'],
    n['traffic_limit'],
    n['online'],
    DateTime.parse(n['time']).toLocal(),
    n['uuid'],
    n['tags'],
    n['traffic_limit_type'],
    n['uptime'],
    DateTime.tryParse(n['expired_at'].toString()),
  );

  static List<KomariUsage> parse(
    Object? nodes,
    Object? reports, {
    List<KomariUsage> cached = const [],
  }) {
    if (nodes is! List || reports is! Map) throw const FormatException();
    final old = {for (final row in cached) row.id: row};
    final result = <KomariUsage>[];
    var samples = 0;
    for (final n in nodes.whereType<Map>()) {
      final name = n['name'];
      final limit = n['traffic_limit'];
      final id = n['uuid'];
      if (name is! String ||
          name.trim().isEmpty ||
          limit is! int ||
          limit <= 0 ||
          id is! String ||
          id.isEmpty ||
          n['hidden'] == true) {
        continue;
      }
      final prior = old.remove(id);
      final r = reports[id];
      if (r == null && prior != null && prior.type == n['traffic_limit_type']) {
        final offline = KomariUsage(
          name.trim(),
          prior.used,
          limit,
          false,
          prior.time,
          id,
          n['tags']?.toString() ?? '',
          prior.type,
          prior.uptime,
          DateTime.tryParse(n['expired_at'].toString()),
        );
        result.add(
          mapEquals(prior.snapshot, offline.snapshot) ? prior : offline,
        );
        continue;
      }
      if (r is! Map) continue;
      final up = r['net_total_up'];
      final down = r['net_total_down'];
      final time = DateTime.tryParse(r['time'].toString());
      if (time == null || up is! int || down is! int || up < 0 || down < 0) {
        continue;
      }
      final used = switch (n['traffic_limit_type']) {
        'sum' => up + down,
        'max' => max(up, down),
        'min' => min(up, down),
        'up' => up,
        'down' => down,
        _ => null,
      };
      if (used != null) {
        samples++;
        final update = KomariUsage(
          name.trim(),
          used,
          limit,
          r['online'] == true,
          time.toLocal(),
          id,
          n['tags']?.toString() ?? '',
          n['traffic_limit_type'],
          r['uptime'] is int && r['uptime'] >= 0 ? r['uptime'] : null,
          DateTime.tryParse(n['expired_at'].toString()),
        );
        result.add(
          prior != null && mapEquals(prior.snapshot, update.snapshot)
              ? prior
              : update,
        );
      }
    }
    if (samples == 0 &&
        (result.isNotEmpty || (cached.isNotEmpty && nodes.isNotEmpty)))
      throw const FormatException();
    return listEquals(result, cached) ? cached : result;
  }
}

Future<List<KomariUsage>> readKomari(
  Uri origin, {
  List<KomariUsage> cached = const [],
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  Future<Object?> request(String path, {bool rpc = false}) async {
    final req = await client.openUrl(
      rpc ? 'POST' : 'GET',
      origin.resolve(path),
    );
    req.followRedirects = false;
    if (rpc) {
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'common:getNodesLatestStatus',
          'params': {},
        }),
      );
    }
    final response = await req.close();
    if (response.statusCode != 200) throw const HttpException('Komari');
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 4194304) throw const FormatException();
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map) throw const FormatException();
    return data[rpc ? 'result' : 'data'];
  }

  try {
    final data = await Future.wait([
      request('/api/nodes'),
      request('/api/rpc2', rpc: true),
    ]).timeout(const Duration(seconds: 15));
    return KomariUsage.parse(data.first, data.last, cached: cached);
  } finally {
    client.close(force: true);
  }
}

Map<String, String> komariLinks(
  Map<String, String> names,
  List<String> providers,
  Map<String, dynamic> settings,
) {
  final links = <String, String>{};
  final available = providers.toSet();
  for (final id in names.keys) {
    final label = settings[id]?['label'];
    if (label is String && label.isNotEmpty) {
      links[id] = label;
      available.remove(label);
    }
  }
  void match(bool Function(String, String) accepts) {
    final choices = <String, List<String>>{};
    final counts = <String, int>{};
    for (final entry in names.entries) {
      if (links.containsKey(entry.key)) continue;
      final options = available.where((p) => accepts(entry.value, p)).toList();
      choices[entry.key] = options;
      for (final p in options) {
        counts[p] = (counts[p] ?? 0) + 1;
      }
    }
    for (final e in choices.entries) {
      if (e.value.length == 1 && counts[e.value.single] == 1) {
        links[e.key] = e.value.single;
        available.remove(e.value.single);
      }
    }
  }

  match((a, b) => a == b);
  final words = RegExp(r'[a-z]+|[0-9]+|[^\x00-\x7F]+', unicode: true);
  String key(String name) => words
      .allMatches(
        name.toLowerCase().replaceAll(
          RegExp(r'[^\p{L}\p{N}]+', unicode: true),
          ' ',
        ),
      )
      .map((m) => m[0])
      .join(' ');
  final keys = {
    for (final name in {...names.values, ...available}) name: key(name),
  };
  match((a, b) => keys[a]!.isNotEmpty && keys[a] == keys[b]);
  match((a, b) {
    final x = keys[a]!, y = keys[b]!;
    final short = x.length < y.length ? x : y;
    final long = x.length < y.length ? y : x;
    return short.length >= 2 &&
        RegExp(r'^[a-z]{2,}').hasMatch(short) &&
        long.startsWith('$short ');
  });
  return links;
}
