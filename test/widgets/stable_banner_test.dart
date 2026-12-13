import 'package:bfclash/manager/app_manager.dart';
import 'package:bfclash/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('stable shell never renders a prerelease banner', (tester) async {
    globalState.appEnv = 'stable';
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: AppEnvManager(child: Text('BFClash')),
      ),
    );
    expect(find.text('BFClash'), findsOneWidget);
    expect(find.byType(Banner), findsNothing);
  });
}
