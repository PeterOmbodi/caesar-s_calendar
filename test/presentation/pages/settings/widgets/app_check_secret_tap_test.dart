import 'package:caesar_puzzle/presentation/pages/settings/widgets/app_check_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<int> tapVersion(final WidgetTester tester, {required final bool isEnabled, final int times = 7}) async {
    var unlocked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: AppCheckSecretTap(
            isEnabled: isEnabled,
            onUnlocked: (_) async => unlocked++,
            child: const Text('Version 1.0.0+1'),
          ),
        ),
      ),
    );
    for (var i = 0; i < times; i++) {
      await tester.tap(find.text('Version 1.0.0+1'));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return unlocked;
  }

  testWidgets('public release: seven taps on the version open nothing', (final tester) async {
    expect(await tapVersion(tester, isEnabled: false), 0);
    expect(find.ancestor(of: find.text('Version 1.0.0+1'), matching: find.byType(GestureDetector)), findsNothing);
  });

  testWidgets('debug or internal build: seven quick taps open the diagnostics', (final tester) async {
    expect(await tapVersion(tester, isEnabled: true), 1);
  });

  testWidgets('fewer taps open nothing', (final tester) async {
    expect(await tapVersion(tester, isEnabled: true, times: 6), 0);
  });
}
