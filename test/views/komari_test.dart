import 'package:bfclash/common/komari.dart';
import 'package:bfclash/common/komari_settings.dart';
import 'package:bfclash/views/proxies/komari.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../helpers/test_app.dart';

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  const origin = 'https://monitor.example.org';
  const names = [
    'DMIT 洛杉矶',
    'NL 洛杉矶',
    'Oracle 圣何塞',
    'Google 俄勒冈',
    'VMISS 东京',
    'BitsFlow 香港',
  ];
  Future<void> seed() async {
    final now = DateTime.now();
    await MonitorSettings().remember(origin, [
      for (var i = 0; i < names.length; i++)
        KomariUsage(
          names[i],
          [901, 8, 133, 82, 470, 192][i] * 1073741824,
          [1024, 500, 10240, 1000, 500, 1000][i] * 1073741824,
          i != 5,
          now,
          'id$i',
          i.isOdd ? 'reset=12@12:30Z' : '',
          'sum',
          (i + 1) * 457820,
          i == 2 ? DateTime.utc(2100) : now.add(Duration(days: 202 - i * 17)),
        ),
    ]);
  }

  for (final width in [320, 800, 1440]) {
    testWidgets(
      'Komari $width respects available width and retains saved address',
      (tester) async {
        await seed();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width.toDouble(), 900);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          TestApp(
            locale: const Locale('zh', 'CN'),
            child: MediaQuery(
              data: MediaQueryData(
                size: tester.view.physicalSize,
                textScaler: TextScaler.linear(width == 320 ? 1.5 : 1),
              ),
              child: const KomariPage(providers: names),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(origin), findsOneWidget);
        final first = tester.getTopLeft(find.byKey(const ValueKey('id0')));
        final second = tester.getTopLeft(find.byKey(const ValueKey('id1')));
        expect(second.dy == first.dy, width >= 800);
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'https://changed.example.org',
        );
        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(find.text(origin), findsOneWidget);
        expect(await MonitorSettings().address(), origin);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
