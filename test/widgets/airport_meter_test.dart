import 'package:bfclash/common/airport_meter.dart';
import 'package:bfclash/l10n/l10n.dart';
import 'package:bfclash/views/proxies/airport_meter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  setUp(
    () => SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty(),
  );
  for (final mobile in [true, false]) {
    testWidgets(
      'usage cards and link-only editor on ${mobile ? 'mobile' : 'desktop'}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = mobile
            ? const Size(390, 844)
            : const Size(1216, 568);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final meter = AirportMeter(query: (url) async => null);
        final now = DateTime.now().millisecondsSinceEpoch;
        const names = [
          'Northwind',
          'Blue Coast',
          'Cascade',
          'Forest',
          'Cloud Nine',
          'Horizon',
        ];
        await meter.restore([
          for (final (i, name) in names.indexed)
            AirportAccount(
              name,
              'https://example.org/secret$i',
              now - 1000,
              usage: (
                used: [38, 92, 15, 512, 77, 25][i] << 30,
                total: [100, 100, 80, 1024, 200, 50][i] << 30,
              ),
              sampled: now,
            ).toJson(),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xff006d69),
                brightness: mobile ? Brightness.light : Brightness.dark,
              ),
            ),
            locale: const Locale('zh', 'CN'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.delegate.supportedLocales,
            home: AirportPage(meter: meter),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('38.00 GiB'), findsOneWidget);
        expect(find.textContaining('secret'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.edit_outlined).first);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).obscureText,
          isTrue,
        );
        await tester.enterText(
          find.byType(TextField),
          'https://example.org/replacement',
        );
        await tester.tap(find.byType(FilledButton).last);
        await tester.pumpAndSettle();
        expect(meter.accounts.first.url, 'https://example.org/replacement');
        expect(find.text('38.00 GiB'), findsOneWidget);
        expect(find.textContaining('查询失败 · 上次记录'), findsOneWidget);
        expect(meter.accounts.last.url, 'https://example.org/secret5');
        expect(tester.takeException(), isNull);
      },
    );
  }
}
