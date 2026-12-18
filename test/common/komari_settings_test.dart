import 'dart:convert';
import 'package:bfclash/common/komari.dart';
import 'package:bfclash/common/komari_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  test('monthly time respects offsets, exact boundary and short months', () {
    expect(
      ResetRule.parse('31@08:30+08:00')!.next(DateTime.utc(2028, 1, 31, 0, 30)),
      DateTime.utc(2028, 2, 29, 0, 30),
    );
    expect(
      ResetRule.parse('12@12:18-05:00')!.next(DateTime.utc(2026, 12, 18)),
      DateTime.utc(2027, 1, 12, 17, 18),
    );
    expect(ResetRule.parse('0@00:00Z'), isNull);
    expect(ResetRule.parse('2@24:00Z'), isNull);
  });
  final r = KomariUsage(
    'A',
    11,
    100,
    true,
    DateTime.utc(2026),
    'id',
    'x;reset=9@00:00Z',
    'sum',
    100,
    DateTime(2027, 2, 2),
  );
  test('manual beats tag, tag beats expiry, no placeholder projection', () {
    expect(r.rule('21@10:00Z')!.$1.day, 21);
    expect(r.rule(null)!.$1.day, 9);
    expect(
      KomariUsage.fromSnapshot({...r.snapshot, 'tags': ''}).rule(null)!.$1.day,
      2,
    );
    expect(
      KomariUsage.fromSnapshot({
        ...r.snapshot,
        'tags': '',
        'expired_at': '2226-11-10',
      }).rule(null),
      isNull,
    );
  });
  test(
    'stored overrides survive snapshots, export and restore without samples',
    () async {
      const url = 'https://example.org';
      final s = MonitorSettings();
      await s.remember(url, [r]);
      await s.save(url, {
        'id': {'rule': '2@00:00Z', 'label': 'X'},
      });
      await s.prefs.setBool('expandFallback.v1.13', true);
      await s.remember(url, [r]);
      expect((await s.snapshot(url)).single.uptime, 100);
      final data = jsonDecode(jsonEncode(await s.export()));
      expect(data.toString(), isNot(contains('uptime')));
      await s.prefs.clear();
      expect(data, isNot(contains('flags')));
      data['flags'] = {'expandFallback.v1.13': true};
      await s.restore(data, replace: true);
      expect(await s.address(), url);
      expect((await s.settings(url))['id'], {'rule': '2@00:00Z', 'label': 'X'});
      expect(await s.prefs.getBool('expandFallback.v1.13'), isNull);
      expect(await s.snapshot(url), isEmpty);
      await s.save(url, {
        'id': {'rule': '3@00:00Z'},
      });
      await s.restore(data, replace: false);
      expect((await s.settings(url))['id']['rule'], '3@00:00Z');
    },
  );
}
