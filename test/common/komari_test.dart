import 'package:bfclash/common/vps_fallback.dart';
import 'package:bfclash/common/komari.dart';
import 'package:bfclash/common/proxy_provider_sort.dart';
import 'package:bfclash/enum/enum.dart';
import 'package:bfclash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only accepts HTTPS origins without secrets', () {
    expect(komariOrigin(' https://example.org:8443/ ').port, 8443);
    for (final bad in [
      'http://example.org',
      'https://a:b@example.org',
      'https://example.org/?token=x',
      'https://example.org/a',
      'https://example.org/#a',
    ]) {
      expect(() => komariOrigin(bad), throwsFormatException);
    }
  });
  test(
    'matches by id and applies monitor counters, excluding missing limits',
    () {
      final reports = {
        'a': {
          'time': '2026-12-01T00:00:00Z',
          'net_total_up': 15,
          'net_total_down': 20,
          'online': true,
        },
      };
      for (final e in {
        'sum': 35,
        'max': 20,
        'min': 15,
        'up': 15,
        'down': 20,
      }.entries) {
        final n = {
          'uuid': 'a',
          'name': 'A',
          'traffic_limit': 100,
          'traffic_limit_type': e.key,
        };
        final r = KomariUsage.parse([
          n,
          {...n, 'uuid': 'b'},
          {...n, 'hidden': true},
          {...n, 'traffic_limit': 0},
          {...n, 'traffic_limit_type': 'unknown'},
        ], reports);
        expect(r.single.used, e.value);
        expect(r.single.online, isTrue);
      }
      expect(() => KomariUsage.parse([], null), throwsFormatException);
    },
  );
  test('related fallback groups precede ordinary providers', () {
    Proxy node(String name) => Proxy(name: '[$name] test', type: 'VLESS');
    Group group(String name) => Group(
      name: name,
      type: GroupType.Fallback,
      all: [node('A'), node('B')],
    );
    final groups = [
      group('auto'),
      group('A first'),
      group('B first'),
      Group(name: 'all', type: GroupType.Selector, all: [node('P')]),
    ];
    expect(orderedProviders(groups, ['A', 'P', 'B']).toList(), ['A', 'B', 'P']);
    expect(orderedProviders(groups, ['B', 'A', 'P']).toList(), ['B', 'A', 'P']);
    expect(orderedProviders([groups.first, groups.last], ['P']).first, 'P');
  });

  test('expands within each host, never reorders original members', () {
    final auto = {
      'name': 'auto',
      'type': 'fallback',
      'proxies': ['[A] 2', '[A] 1', '[B] 1'],
    };
    final cfg = {
      'proxies': [
        for (final n in ['[A] 1', '[A] 2', '[B] 1', '[C] 1', '[A] 3', '[B] 2'])
          {'name': n},
      ],
      'proxy-groups': [
        auto,
        {...auto, 'name': 'A first'},
        {...auto, 'name': 'B first'},
        {...auto, 'type': 'select'},
      ],
    };
    final result = expandFallback(cfg);
    expect(result['proxy-groups'][0]['proxies'], [
      '[A] 2',
      '[A] 1',
      '[A] 3',
      '[B] 1',
      '[B] 2',
    ]);
    expect(result['proxy-groups'][3]['proxies'], auto['proxies']);
    expect(expandFallback(result), result);
  });
}
