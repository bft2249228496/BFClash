import 'package:shared_preferences/shared_preferences.dart';

String fallbackKey(int id) => 'expandFallback.v1.$id';

Future<bool> expandEnabled(int id) async {
  try {
    return await SharedPreferencesAsync().getBool(fallbackKey(id)) ?? false;
  } catch (_) {
    return false;
  }
}

final _prefix = RegExp(r'^(?:\[([^\[\]]+)\]|【([^【】]+)】)');
String? _label(String n) {
  final m = _prefix.firstMatch(n);
  return (m?.group(1) ?? m?.group(2))?.trim();
}

Map<String, dynamic> expandFallback(Map<String, dynamic> config) {
  final groups = config['proxy-groups'];
  final proxies = config['proxies'];
  if (groups is! List || proxies is! List) return config;
  final nodes = <String, List<String>>{};
  for (final p in proxies.whereType<Map>()) {
    final name = p['name'];
    if (name is! String) continue;
    final label = _label(name);
    if (label != null && label.isNotEmpty) {
      nodes.putIfAbsent(label, () => []).add(name);
    }
  }
  final family = groups
      .whereType<Map>()
      .where((g) => g['type'] == 'fallback')
      .toList();
  Object? expand(Object? group) {
    if (group is! Map ||
        group['type'] != 'fallback' ||
        group.containsKey('use') ||
        group['include-all'] == true) {
      return group;
    }
    final old = group['proxies'];
    if (old is! List) return group;
    final byHost = <String, List<String>>{};
    for (final name in old) {
      if (name is! String) return group;
      final label = _label(name);
      if (label == null || !(nodes[label]?.contains(name) ?? false)) {
        return group;
      }
      if (byHost.containsKey(label) && byHost.keys.last != label) return group;
      byHost.putIfAbsent(label, () => []).add(name);
    }
    if (byHost.length < 2 ||
        !byHost.keys.every(
          (label) =>
              family.any((g) => g['name'].toString().startsWith('$label ')),
        )) {
      return group;
    }
    return {
      ...group,
      'proxies': [
        for (final e in byHost.entries) ...{...e.value, ...nodes[e.key]!},
      ],
    };
  }

  return {...config, 'proxy-groups': groups.map(expand).toList()};
}
