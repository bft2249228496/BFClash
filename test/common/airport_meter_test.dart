import 'dart:async';
import 'dart:convert';

import 'package:bfclash/common/airport_meter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const url = 'https://usage.example.org/sub';
const header = 'Upload=120; Download = 30; total=360; expire=0';
Map<String, Object?> record(
  int used,
  int sampled, {
  String link = url,
  int edited = 1,
}) => AirportAccount(
  'Demo',
  link,
  edited,
  sampled: sampled,
  usage: (used: used, total: 360),
).toJson();

void main() {
  test('fresh official reading can be lower than the old reading', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final meter = AirportMeter(query: (_) async => (used: 2, total: 500));
    await meter.restore([record(80, 10)]);
    await meter.refresh(meter.accounts.single);
    expect(meter.accounts.single.usage, (used: 2, total: 500));
    final saved = await meter.export();
    await meter.restore([record(80, 10)]);
    expect(await meter.export(), saved);
  });
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  test('reads only full, positive-quota, non-overflowing counters', () {
    expect(parseAirportUsage(header), (used: 150, total: 360));
    expect(parseAirportUsage('upload=0,download=0,total=300'), (
      used: 0,
      total: 300,
    ));
    for (final bad in [
      null,
      '',
      'total=10',
      'upload=-1;download=4;total=10',
      'upload=0;download=1;total=0',
      'upload=1;download=9223372036854775807;total=1',
      'upload=2;upload=3;download=1;total=4',
    ]) {
      expect(parseAirportUsage(bad), isNull);
    }
  });
  test(
    'HEAD first, header-only GET on method mismatch, stop on access errors',
    () async {
      for (final code in [200, 403, 404, 405, 429, 501]) {
        final methods = <String>[];
        final result = await queryAirport(
          Uri.parse(url),
          read: (_, method) async {
            methods.add(method);
            return (
              status: method == 'HEAD' ? code : 200,
              header: method == 'GET' || code == 200 ? header : null,
            );
          },
        );
        expect(methods, [
          'HEAD',
          if ([404, 405, 501].contains(code)) 'GET',
        ]);
        expect(result?.used, [403, 429].contains(code) ? isNull : 150);
      }
    },
  );
  test('GET when HEAD omits metadata', () async {
    expect(
      await queryAirport(
        Uri.parse(url),
        read: (_, method) async =>
            (status: 200, header: method == 'GET' ? header : null),
      ),
      (used: 150, total: 360),
    );
  });
  test(
    'restore compares timestamps, never sums readings or undoes quota reset',
    () async {
      final meter = AirportMeter();
      await meter.restore([record(333, 10)]);
      await meter.restore([record(4, 20)]);
      await meter.restore([record(333, 10), record(4, 20)]);
      expect(meter.accounts.single.usage?.used, 4);
      await meter.saveLink('Demo', '$url/new');
      await meter.restore([record(333, 50)]);
      expect(meter.accounts.single.url, '$url/new');
      final copy = jsonDecode(jsonEncode(await meter.export()));
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final restored = AirportMeter();
      await restored.restore(copy);
      expect(await restored.export(), copy);
    },
  );
  test(
    'a failed refresh retains cached usage after restart and old backups',
    () async {
      final meter = AirportMeter(
        query: (_) async => throw const FormatException(),
      );
      await meter.restore([record(110, 5)]);
      await meter.refresh(meter.accounts.single);
      expect(meter.failed(meter.accounts.single), isTrue);
      final reopened = AirportMeter();
      await reopened.restore(null);
      await reopened.load();
      expect(reopened.accounts.single.usage, (used: 110, total: 360));
    },
  );
  test(
    'invalid imports are skipped and duplicate additions rejected',
    () async {
      final meter = AirportMeter();
      await meter.restore([
        null,
        record(0, 1, link: 'file:///etc'),
        record(0, 1, link: 'http://example.org'),
        record(0, 1, link: 'https://user:pw@example.org'),
        record(-1, 2),
      ]);
      expect(meter.accounts, isEmpty);
      await meter.saveLink('Demo', url, adding: true);
      await expectLater(
        meter.saveLink('demo', url, adding: true),
        throwsFormatException,
      );
      await meter.remove(meter.accounts.single);
      expect(await meter.export(), isEmpty);
    },
  );
  test('late responses cannot replace a newly edited link', () async {
    final pending = Completer<AirportUsage?>();
    final meter = AirportMeter(query: (_) => pending.future);
    await meter.saveLink('Demo', url);
    final loading = meter.refresh(meter.accounts.single);
    await meter.saveLink('Demo', '$url/new');
    pending.complete((used: 32, total: 100));
    await loading;
    expect(meter.accounts.single.url, '$url/new');
    expect(meter.accounts.single.usage, isNull);
  });
}
