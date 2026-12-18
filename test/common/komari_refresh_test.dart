import 'package:bfclash/common/komari.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'explicit links reserve providers before exact and unique similar names',
    () {
      final links = komariLinks(
        {
          '1': 'DMIT',
          '2': 'dmit',
          '3': 'CC',
          '4': 'CCS',
          '5': 'VMISS - 洛杉矶',
          '6': 'NL',
          '7': 'AK',
        },
        ['DMIT', 'CCS 纽约', 'VMISS洛杉矶', 'NL 美国', 'NL 欧洲', 'AK'],
        {
          '7': {'label': 'NL 美国'},
        },
      );
      expect(links, {
        '1': 'DMIT',
        '4': 'CCS 纽约',
        '5': 'VMISS洛杉矶',
        '6': 'NL 欧洲',
        '7': 'NL 美国',
      });
    },
  );
  test('ambiguous, duplicate and partial vendor names do not link', () {
    expect(
      komariLinks(
        {
          '1': 'CC',
          '2': 'NL',
          '3': 'AK',
          '4': 'AK',
          '5': 'RN 圣何塞',
          '6': 'RN 洛杉矶',
        },
        ['CCS', 'NL A', 'NL B', 'AK', 'RN'],
        {},
      ),
      isEmpty,
    );
  });
  test(
    'full refresh reuses unchanged rows and reconciles additions, changes and removals',
    () {
      Map<String, dynamic> node(String id) => {
        'uuid': id,
        'name': id,
        'traffic_limit': 100,
        'traffic_limit_type': 'sum',
      };
      final report = {
        'net_total_up': 2,
        'net_total_down': 3,
        'time': '2026-12-01T00:00:00Z',
        'online': true,
      };
      final nodes = [node('a'), node('b'), node('c')];
      final reports = {'a': report, 'b': report, 'c': report};
      final old = KomariUsage.parse(nodes, reports);
      expect(KomariUsage.parse(nodes, reports, cached: old), same(old));
      final next = KomariUsage.parse(
        [
          node('a'),
          {
            ...node('b'),
            'tags': 'reset=2@00:00Z',
            'traffic_limit': 200,
            'expired_at': '2027-01-01T00:00:00Z',
          },
          node('d'),
        ],
        {...reports, 'd': report},
        cached: old,
      );
      expect(next.first, same(old.first));
      expect(next.map((r) => r.id), ['a', 'b', 'd']);
      expect(next[1].limit, 200);
      expect(next[1].expiry!.year, 2027);
      expect(next[1].rule(null)!.$1.day, 2);
      expect(next[1].rule('3@00:00Z')!.$1.day, 3);
      final partial = KomariUsage.parse(nodes, {'a': report}, cached: old);
      expect(partial[1].online, isFalse);
      expect(partial[1].used, 5);
      expect(
        () => KomariUsage.parse(nodes, {}, cached: old),
        throwsFormatException,
      );
    },
  );
}
