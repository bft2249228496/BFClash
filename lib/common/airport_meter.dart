import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AirportUsage = ({int used, int total});

AirportUsage? parseAirportUsage(String? header) {
  if (header == null) return null;
  final values = <String, int>{};
  for (final part in header.split(RegExp('[;,]'))) {
    final pair = part.split('=');
    final key = pair.first.trim().toLowerCase();
    if (!const {'upload', 'download', 'total'}.contains(key)) continue;
    if (pair.length != 2 || values.containsKey(key)) return null;
    final digits = pair.last.trim();
    if (!RegExp(r'^[0-9]+$').hasMatch(digits)) return null;
    final bytes = int.tryParse(digits);
    if (bytes == null) return null;
    values[key] = bytes;
  }
  if (values.length != 3 || values['total'] == 0) return null;
  final used = values['upload']! + values['download']!;
  return used < 0 ? null : (used: used, total: values['total']!);
}

Uri? airportAddress(String input) {
  if (input.length > 4096 || RegExp(r'[\s\\]').hasMatch(input)) return null;
  final uri = Uri.tryParse(input);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment) {
    return null;
  }
  return uri;
}

typedef HeaderReader =
    Future<({int status, String? header})> Function(Uri, String);

Future<({int status, String? header})> _readHeader(
  Uri uri,
  String method,
) async {
  final client = HttpClient()
    ..userAgent = 'clash.meta'
    ..badCertificateCallback = null
    ..connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 10));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final response = await request.close().timeout(const Duration(seconds: 10));
    return (
      status: response.statusCode,
      header: response.headers['subscription-userinfo']?.join(';'),
    );
  } finally {
    // Never buffer a subscription body or send it to the profile importer.
    client.close(force: true);
  }
}

Future<AirportUsage?> queryAirport(
  Uri uri, {
  HeaderReader read = _readHeader,
}) async {
  if (airportAddress(uri.toString()) == null) return null;
  for (final method in ['HEAD', 'GET']) {
    final result = await read(uri, method);
    final ok = result.status >= 200 && result.status < 300;
    if (ok) {
      final usage = parseAirportUsage(result.header);
      if (usage != null) return usage;
    } else if (!const {404, 405, 501}.contains(result.status)) {
      return null;
    }
  }
  return null;
}

class AirportAccount {
  const AirportAccount(
    this.name,
    this.url,
    this.edited, {
    this.usage,
    this.sampled = 0,
  });
  final String name, url;
  final int edited, sampled;
  final AirportUsage? usage;
  String get key => name.toLowerCase();

  Map<String, Object?> toJson() => {
    'name': name,
    'url': url,
    'edited': edited,
    'sampled': sampled,
    'used': usage?.used,
    'total': usage?.total,
  };

  static AirportAccount? decode(Object? row) {
    if (row is! Map) return null;
    final name = row['name'],
        url = row['url'],
        edited = row['edited'],
        sampled = row['sampled'];
    final used = row['used'], total = row['total'];
    final max = DateTime.now().millisecondsSinceEpoch + 86400000;
    if (name is! String ||
        name.trim() != name ||
        name.isEmpty ||
        name.length > 100 ||
        url is! String ||
        airportAddress(url) == null ||
        edited is! int ||
        edited <= 0 ||
        edited > max ||
        sampled is! int ||
        sampled < 0 ||
        sampled > max) {
      return null;
    }
    if (used == null && total == null && sampled == 0) {
      return AirportAccount(name, url, edited);
    }
    if (used is! int ||
        total is! int ||
        used < 0 ||
        total <= 0 ||
        sampled == 0) {
      return null;
    }
    return AirportAccount(
      name,
      url,
      edited,
      usage: (used: used, total: total),
      sampled: sampled,
    );
  }
}

class AirportMeter extends ChangeNotifier {
  AirportMeter({Future<AirportUsage?> Function(Uri)? query})
    : _query = query ?? queryAirport;
  static const backupKey = 'bfAirportUsageV1';
  static final shared = AirportMeter();
  final Future<AirportUsage?> Function(Uri) _query;
  final _prefs = SharedPreferencesAsync();
  final _rows = <String, AirportAccount>{};
  final _busy = <String>{};
  final _failed = <String>{};
  Future<void> _queue = Future.value();
  bool _loaded = false;
  Iterable<AirportAccount> get accounts => _rows.values;
  bool busy(AirportAccount account) => _busy.contains(account.key);
  bool failed(AirportAccount account) => _failed.contains(account.key);

  Future<void> _serial(Future<void> Function() operation) {
    final work = _queue.then((_) => operation());
    _queue = work.catchError((Object _) {});
    return work;
  }

  Future<void> load() => _serial(() async {
    if (_loaded) return;
    final text = await _prefs.getString(backupKey);
    if (text != null) {
      final rows = jsonDecode(text) as List;
      for (final raw in rows) {
        final account = AirportAccount.decode(raw);
        if (account != null) _rows[account.key] = account;
      }
    }
    _loaded = true;
  });

  Future<void> _commit(Map<String, AirportAccount> next) async {
    await _prefs.setString(backupKey, jsonEncode(next.values.toList()));
    _rows
      ..clear()
      ..addAll(next);
    notifyListeners();
  }

  Future<List<Map<String, Object?>>> export() async {
    await load();
    return accounts.map((row) => row.toJson()).toList();
  }

  Future<void> restore(Object? input) async {
    if (input is! List || input.length > 100) return;
    await load();
    await _serial(() async {
      final next = {..._rows};
      for (final raw in input) {
        final remote = AirportAccount.decode(raw);
        if (remote == null) continue;
        final local = next[remote.key];
        if (local == null) {
          if (next.length < 100) next[remote.key] = remote;
          continue;
        }
        // Link changes and usage samples have independent clocks. Never sum devices.
        if (local.url != remote.url) {
          if (remote.edited > local.edited) next[remote.key] = remote;
          continue;
        }
        final latest = remote.sampled > local.sampled ? remote : local;
        next[remote.key] = AirportAccount(
          local.name,
          local.url,
          remote.edited > local.edited ? remote.edited : local.edited,
          sampled: latest.sampled,
          usage: latest.usage,
        );
      }
      await _commit(next);
    });
  }

  Future<void> saveLink(String name, String url, {bool adding = false}) async {
    await load();
    await _serial(() async {
      final old = _rows[name.trim().toLowerCase()];
      final account = AirportAccount(
        name.trim(),
        url.trim(),
        DateTime.now().millisecondsSinceEpoch,
        usage: old?.usage,
        sampled: old?.sampled ?? 0,
      );
      if (AirportAccount.decode(account.toJson()) == null ||
          adding && old != null ||
          old == null && _rows.length >= 100) {
        throw const FormatException();
      }
      if (old?.url == account.url) return;
      await _commit({..._rows, account.key: account});
      _failed.remove(account.key);
    });
  }

  Future<void> remove(AirportAccount account) => _serial(() async {
    if (_rows[account.key] != account) return;
    await _commit({..._rows}..remove(account.key));
    _failed.remove(account.key);
  });

  Future<void> refresh(AirportAccount account) async {
    final key = account.key;
    if (_rows[key] != account || !_busy.add(key)) return;
    notifyListeners();
    try {
      final usage = await _query(Uri.parse(account.url));
      if (usage == null) throw const FormatException();
      await _serial(() async {
        if (_rows[key] != account) return;
        await _commit({
          ..._rows,
          key: AirportAccount(
            account.name,
            account.url,
            account.edited,
            usage: usage,
            sampled: DateTime.now().millisecondsSinceEpoch,
          ),
        });
        _failed.remove(key);
      });
    } catch (_) {
      if (_rows[key] == account) _failed.add(key);
    } finally {
      _busy.remove(key);
      notifyListeners();
    }
  }
}
