import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/delete_account_dialog.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<Future<bool?>> open(final WidgetTester tester, final TargetPlatform platform) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (final c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final result = DeleteAccountDialog.show(context, message: 'Cloud data is deleted.', confirmLabel: 'Delete');
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('an Apple account where deletion is unsupported gets only an explanation', (final tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (final c) {
            context = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final closed = DeleteAccountDialog.showAppleUnsupported(context);
    await tester.pumpAndSettle();

    expect(find.text(S.current.accountDeleteAppleWebMessage), findsOneWidget);
    expect(find.text(S.current.accountDeleteLocalHistoryOption), findsNothing);
    await tester.tap(find.text(S.current.ok));
    await tester.pumpAndSettle();

    await closed;
    expect(find.text(S.current.accountDeleteAppleWebMessage), findsNothing);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    group(platform.name, () {
      testWidgets('keeps the history unless the option is checked', (final tester) async {
        final result = await open(tester, platform);

        expect(find.text(S.current.accountDeleteLocalHistoryOption), findsOneWidget);
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(await result, isFalse);
      });

      testWidgets('tapping the option text checks it', (final tester) async {
        final result = await open(tester, platform);

        await tester.tap(find.text(S.current.accountDeleteLocalHistoryOption));
        await tester.pump();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(await result, isTrue);
      });

      testWidgets('canceling deletes nothing', (final tester) async {
        final result = await open(tester, platform);

        await tester.tap(find.text(S.current.accountDeleteLocalHistoryOption));
        await tester.pump();
        await tester.tap(find.text(S.current.historySessionDialogCancel));
        await tester.pumpAndSettle();

        expect(await result, isNull);
      });

      testWidgets('uses the platform dialog and checkbox', (final tester) async {
        await open(tester, platform);

        if (platform == TargetPlatform.iOS) {
          expect(find.byType(CupertinoAlertDialog), findsOneWidget);
          expect(find.byType(CupertinoCheckbox), findsOneWidget);
        } else {
          // AlertDialog.adaptive builds a Material dialog of its own type, so look for its parts.
          expect(find.byType(Dialog), findsOneWidget);
          expect(find.byType(CupertinoAlertDialog), findsNothing);
          expect(find.byType(CupertinoCheckbox), findsNothing);
          expect(find.byType(Checkbox), findsOneWidget);
        }
      });
    });
  }
}
