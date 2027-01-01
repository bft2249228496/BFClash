import 'dart:async';

import 'package:bfclash/core/core.dart';
import 'package:bfclash/core/interface.dart';
import 'package:bfclash/enum/enum.dart';
import 'package:bfclash/models/models.dart';
import 'package:bfclash/providers/providers.dart';
import 'package:bfclash/views/tailscale.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_app.dart';

class _TailnetCore extends CoreHandlerInterface {
  bool failStatus = false;
  bool signedOut = false;
  bool failLogout = false;
  String? authUrl;
  int calls = 0;
  bool failAdbStop = false;

  @override
  Future<CoreLifecycleResult> start() async => const CoreLifecycleResult(
    revision: 1,
    outcome: CoreLifecycleOutcome.applied,
  );

  @override
  Future<CoreLifecycleResult> restart() => start();

  @override
  Future<CoreLifecycleResult> stop() => start();

  @override
  Future<CoreLifecycleResult> close() => start();

  @override
  Future<T?> invokeMethod<T>({
    required CoreMethod method,
    Object? arguments,
    Duration? timeout,
  }) async {
    if (method == CoreMethod.startTailscaleLogin) return true as T;
    if (method == CoreMethod.startTailscaleADB ||
        method == CoreMethod.stopTailscaleADBPort) {
      return true as T;
    }
    if (method == CoreMethod.stopTailscaleADB) return (!failAdbStop) as T;
    if (method == CoreMethod.logoutTailscale) {
      signedOut = true;
      return (!failLogout) as T;
    }
    if (method == CoreMethod.getTailscaleStatus) {
      calls++;
      if (failStatus) {
        throw const CoreMethodException(code: 'failed', message: 'failed');
      }
      if (signedOut) {
        return {
              'state': failLogout ? 'Stopped' : 'NeedsLogin',
              'authUrl': ?authUrl,
            }
            as T;
      }
      return {
            'state': 'Running',
            'ips': ['100.64.0.1'],
            'peers': [
              {
                'hostname': 'nas',
                'dnsName': 'renamed-nas.example.ts.net.',
                'ips': ['100.64.0.2'],
                'online': true,
              },
            ],
          }
          as T;
    }
    return null;
  }
}

class _FailingSetup extends SetupAction {
  _FailingSetup({this.restoreFails = false});

  final bool restoreFails;
  int calls = 0;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) async {
    calls++;
    return calls > 1 && !restoreFails;
  }
}

class _DelayedFailingSetup extends SetupAction {
  final pending = Completer<bool>();
  int calls = 0;

  @override
  Future<bool> applyProfile({
    bool silence = false,
    bool force = false,
    Future<void> Function()? preloadInvoke,
  }) {
    calls++;
    return calls == 1 ? pending.future : Future.value(true);
  }
}

void main() {
  testWidgets('ADB status follows discovery, forwarding and stop', (
    tester,
  ) async {
    const channel = MethodChannel('com.bfclash.client/adb-discovery');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => true);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(TailscaleAdbSession.instance.resetForTesting);
    final core = _TailnetCore();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild(
          (_, _) => const AppSettingProps(tailscaleEnabled: true),
        ),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: TailscaleView(androidForTesting: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    final start = find.widgetWithText(TextButton, 'ADB debugging');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start ADB forwarding'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('On · Waiting for wireless debugging'),
      findsOneWidget,
    );
    expect(find.textContaining('\nrenamed-nas\n'), findsOneWidget);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('found', 45678),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 61));
    expect(TailscaleAdbSession.instance.isActive, isTrue);
    expect(find.textContaining('Open ports: 45678'), findsOneWidget);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('lost', 45678),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('On · Waiting for wireless debugging'),
      findsOneWidget,
    );
    final stop = find.text('Stop ADB forwarding').first;
    core.failAdbStop = true;
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(
      find.text('Unable to confirm closure; try stopping again'),
      findsOneWidget,
    );
    expect(find.text('Off'), findsNothing);
    core.failAdbStop = false;
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start ADB forwarding'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(hours: 24));
    await tester.pumpAndSettle();
    expect(TailscaleAdbSession.instance.isActive, isTrue);
    expect(find.textContaining('No time limit'), findsOneWidget);
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text('Off'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'ADB forwarding stays active when leaving and returning to TailscaleView',
    (tester) async {
      const channel = MethodChannel('com.bfclash.client/adb-discovery');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(TailscaleAdbSession.instance.resetForTesting);
      final core = _TailnetCore();
      final container = ProviderContainer(
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(tailscaleEnabled: true),
          ),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(
            locale: Locale('en'),
            child: TailscaleView(androidForTesting: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final start = find.widgetWithText(TextButton, 'ADB debugging');
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start ADB forwarding'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('On · Waiting for wireless debugging'),
        findsOneWidget,
      );

      // Leave the page completely
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(TailscaleAdbSession.instance.isActive, isTrue);

      // Return to TailscaleView
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const TestApp(
            locale: Locale('en'),
            child: TailscaleView(androidForTesting: true),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.textContaining('On · Waiting for wireless debugging'),
        findsOneWidget,
      );
      expect(find.textContaining('\nrenamed-nas\n'), findsOneWidget);

      final stop = find.text('Stop ADB forwarding').first;
      await tester.ensureVisible(stop);
      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(find.text('Off'), findsOneWidget);
      expect(TailscaleAdbSession.instance.isActive, isFalse);
    },
  );
  testWidgets('failed enable restores settings after leaving the page', (
    tester,
  ) async {
    final setup = _DelayedFailingSetup();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(
          CoreController.scoped(_TailnetCore()),
        ),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(container.read(appSettingProvider).tailscaleEnabled, isTrue);
    await tester.pumpWidget(const SizedBox());
    setup.pending.complete(false);
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).tailscaleEnabled, isFalse);
    expect(setup.calls, 2);
  });
  testWidgets('disabled Tailscale does not start a node', (tester) async {
    final fake = _TailnetCore();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Enable Tailscale to connect.'), findsOneWidget);
    expect(fake.calls, 0);
  });

  group('Tailscale sign-in', () {
    const link = 'https://login.tailscale.com/a/example';
    final launches = <String>[];
    late _TailnetCore fake;
    late bool rejectLaunch;

    Future<void> showPage(WidgetTester tester, {bool android = true}) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      fake = _TailnetCore()..signedOut = true;
      launches.clear();
      rejectLaunch = false;
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'launch') throw MissingPluginException();
        launches.add(call.arguments['url'] as String);
        if (rejectLaunch) throw PlatformException(code: 'blocked');
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final container = ProviderContainer(
        overrides: [
          appSettingProvider.overrideWithBuild(
            (_, _) => const AppSettingProps(tailscaleEnabled: true),
          ),
          coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
          coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: TestApp(
            locale: const Locale('en'),
            child: TailscaleView(androidForTesting: android),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Android opens the delayed link once on the first tap', (
      tester,
    ) async {
      await showPage(tester);
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      expect(launches, isEmpty);
      fake.authUrl = link;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(launches, [link]);
      await tester.tap(find.text('Refresh status'));
      await tester.pumpAndSettle();
      expect(launches, [link]);
      await tester.tap(find.text('Open sign-in page'));
      await tester.pumpAndSettle();
      expect(launches, [link, link]);
      expect(find.text('Copy link'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Copy link'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Android opens an immediately available link on sign-in', (
      tester,
    ) async {
      await showPage(tester);
      fake.authUrl = link;
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(launches, [link]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('Copy link'), findsNothing);
    });

    testWidgets('manual launch failure offers a link only copied on request', (
      tester,
    ) async {
      await showPage(tester);
      fake.authUrl = link;
      await tester.tap(find.text('Refresh status'));
      await tester.pumpAndSettle();
      rejectLaunch = true;
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.tap(find.text('Open sign-in page'));
      await tester.pumpAndSettle();
      expect(copied, isNull);
      await tester.tap(find.text('Copy link'));
      await tester.pump();
      expect(copied, link);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('a delayed link does not launch over another app', (
      tester,
    ) async {
      await showPage(tester);
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      fake.authUrl = link;
      await tester.pump(const Duration(seconds: 1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(launches, isEmpty);
      expect(find.text('Open sign-in page'), findsOneWidget);
    });

    testWidgets('Android rejects a lookalike login host', (tester) async {
      await showPage(tester);
      fake.authUrl = 'https://login.tailscale.com.example.org/a/test';
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(launches, isEmpty);
      expect(
        find.text('Unable to contact Tailscale. Check the core and try again.'),
        findsOneWidget,
      );
    });

    testWidgets('desktop still waits for manual browser launch', (
      tester,
    ) async {
      await showPage(tester, android: false);
      fake.authUrl = link;
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(launches, isEmpty);
      expect(find.text('Open sign-in page'), findsOneWidget);
    });
  });

  testWidgets('Android shows the browser confirmation tip with an auth link', (
    tester,
  ) async {
    final fake = _TailnetCore()..signedOut = true;
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild(
          (_, _) => const AppSettingProps(tailscaleEnabled: true),
        ),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(
          locale: Locale('en'),
          child: TailscaleView(androidForTesting: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tip = find.text(
      'If Android asks to open your browser, allow it to continue signing in.',
    );
    expect(tip, findsNothing);
    fake.authUrl = 'https://login.tailscale.com/example';
    await tester.tap(find.text('Refresh status'));
    await tester.pumpAndSettle();
    expect(find.text('Open sign-in page'), findsOneWidget);
    expect(tip, findsOneWidget);
  });

  testWidgets('signing out refreshes the backend status', (tester) async {
    final fake = _TailnetCore();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild(
          (_, _) => const AppSettingProps(tailscaleEnabled: true),
        ),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('renamed-nas'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(fake.signedOut, isTrue);
    expect(fake.calls, 2);
    expect(find.text('Sign-in required'), findsOneWidget);
    expect(find.text('renamed-nas'), findsNothing);
  });

  testWidgets('unconfirmed sign-out refreshes the disconnected state', (
    tester,
  ) async {
    final fake = _TailnetCore()..failLogout = true;
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild(
          (_, _) => const AppSettingProps(tailscaleEnabled: true),
        ),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connected'), findsOneWidget);
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(fake.calls, 2);
    expect(find.text('Connected'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    expect(
      find.text('Unable to contact Tailscale. Check the core and try again.'),
      findsOneWidget,
    );
  });

  testWidgets('failed refresh clears stale connected state', (tester) async {
    final fake = _TailnetCore();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild(
          (_, _) => const AppSettingProps(tailscaleEnabled: true),
        ),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('renamed-nas'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    fake.failStatus = true;
    await tester.tap(find.text('Refresh status'));
    await tester.pumpAndSettle();
    expect(find.text('renamed-nas'), findsNothing);
    expect(find.text('Connected'), findsNothing);
    expect(
      find.text('Unable to contact Tailscale. Check the core and try again.'),
      findsOneWidget,
    );
  });

  testWidgets('failed enable restores the previous setting', (tester) async {
    final fake = _TailnetCore();
    final setup = _FailingSetup();
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).tailscaleEnabled, isFalse);
    expect(setup.calls, 2);
    expect(
      find.text(
        'Could not apply the Tailscale setting. Check the active profile.',
      ),
      findsOneWidget,
    );
    expect(fake.calls, 0);
  });

  testWidgets('failed profile restoration is reported explicitly', (
    tester,
  ) async {
    final fake = _TailnetCore();
    final setup = _FailingSetup(restoreFails: true);
    final container = ProviderContainer(
      overrides: [
        appSettingProvider.overrideWithBuild((_, _) => const AppSettingProps()),
        coreStatusProvider.overrideWithBuild((_, _) => CoreStatus.connected),
        coreHandlerProvider.overrideWithValue(CoreController.scoped(fake)),
        setupActionProvider.overrideWith(() => setup),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TestApp(locale: Locale('en'), child: TailscaleView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(container.read(appSettingProvider).tailscaleEnabled, isFalse);
    expect(
      find.text(
        'Could not restore the previous profile. Check your connection and reapply the profile.',
      ),
      findsOneWidget,
    );
  });
}
