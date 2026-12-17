import 'dart:convert';
import 'dart:io';
import 'dart:math';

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

class KomariUsage {
  final String name;
  final int used;
  final int limit;
  final bool online;
  final DateTime time;
  const KomariUsage(this.name, this.used, this.limit, this.online, this.time);

  static List<KomariUsage> parse(Object? nodes, Object? reports) {
    if (nodes is! List || reports is! Map) throw const FormatException();
    final result = <KomariUsage>[];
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
      final r = reports[id];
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
        result.add(
          KomariUsage(
            name.trim(),
            used,
            limit,
            r['online'] == true,
            time.toLocal(),
          ),
        );
      }
    }
    return result;
  }
}

Future<List<KomariUsage>> readKomari(Uri origin) async {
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
    return KomariUsage.parse(data.first, data.last);
  } finally {
    client.close(force: true);
  }
}
