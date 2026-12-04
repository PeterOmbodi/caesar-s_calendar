import 'dart:async';

import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/race_intro.dart';
import 'package:caesar_puzzle/presentation/theme/app_palette.dart';
import 'package:caesar_puzzle/presentation/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late GlobalKey anchorKey;

  /// One launch of the screen: [hasAnchor] false when the race button is not laid out.
  Future<void> launch(final WidgetTester tester, {required final bool isFirstRun, final bool hasAnchor = true}) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemeData.of(AppPalette.classic, Brightness.light),
        localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.delegate.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (final c) {
              context = c;
              return Align(
                alignment: Alignment.topLeft,
                child: hasAnchor ? SizedBox(key: anchorKey, width: 44, height: 61) : const SizedBox.shrink(),
              );
            },
          ),
        ),
      ),
    );
    unawaited(RaceIntro.show(context: context, anchorKey: anchorKey, isFirstRun: isFirstRun));
    await tester.pumpAndSettle();
  }

  Future<void> tapOk(final WidgetTester tester) async {
    await tester.tap(find.text(S.current.ok));
    await tester.pumpAndSettle();
  }

  Future<bool> seen() async => (await SharedPreferences.getInstance()).getBool(RaceIntro.storageKey) ?? false;

  setUp(() => anchorKey = GlobalKey());

  testWidgets('clean install: after the first-run card the note tells about the bot without an account', (
    final tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, isFirstRun: true);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsOneWidget);
    expect(find.text(S.current.raceIntroMessage), findsNothing);
    await tapOk(tester);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsNothing);
    expect(await seen(), isTrue);
  });

  testWidgets('second launch: the note is not shown again', (final tester) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, isFirstRun: true);
    await tapOk(tester);
    await launch(tester, isFirstRun: false);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsNothing);
    expect(find.text(S.current.raceIntroMessage), findsNothing);
  });

  testWidgets('a tap beside the note also counts as seen, so it does not come back', (final tester) async {
    SharedPreferences.setMockInitialValues({});
    await launch(tester, isFirstRun: true);
    await tester.tapAt(const Offset(400, 500));
    await tester.pumpAndSettle();
    expect(find.text(S.current.raceIntroFirstRunMessage), findsNothing);
    expect(await seen(), isTrue);
  });

  testWidgets('existing player who has not seen it: the note about what is new', (final tester) async {
    SharedPreferences.setMockInitialValues({'tip_seen_selected_piece': true});
    await launch(tester, isFirstRun: false);
    expect(find.text(S.current.raceIntroTitle), findsOneWidget);
    expect(find.text(S.current.raceIntroMessage), findsOneWidget);
    await tapOk(tester);
    expect(await seen(), isTrue);
  });

  testWidgets('existing player who saw it in the race release: nothing', (final tester) async {
    SharedPreferences.setMockInitialValues({RaceIntro.storageKey: true});
    await launch(tester, isFirstRun: false);
    expect(find.text(S.current.raceIntroMessage), findsNothing);
  });

  testWidgets('new player whose first launch went to a room link gets the new-player note later', (
    final tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await RaceIntro.markNewPlayer();
    await launch(tester, isFirstRun: false);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsOneWidget);
    expect(find.text(S.current.raceIntroMessage), findsNothing);
  });

  testWidgets('without a laid out race button nothing is shown and the note waits for a later launch', (
    final tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    // As the screen does on the launch with the first-run card.
    await RaceIntro.markNewPlayer();
    await launch(tester, isFirstRun: true, hasAnchor: false);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsNothing);
    expect(await seen(), isFalse);

    await launch(tester, isFirstRun: false);
    expect(find.text(S.current.raceIntroFirstRunMessage), findsOneWidget);
  });

  testWidgets('anchorRect is null for a key that is not on screen', (final tester) async {
    expect(RaceIntro.anchorRect(GlobalKey()), isNull);
  });
}
