import 'package:caesar_puzzle/application/race/race_board.dart';
import 'package:caesar_puzzle/application/race/race_player.dart';
import 'package:caesar_puzzle/application/race/race_result.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/pages/race/widgets/race_header.dart';
import 'package:caesar_puzzle/presentation/pages/race/widgets/race_result_sheet.dart';
import 'package:caesar_puzzle/presentation/theme/app_palette.dart';
import 'package:caesar_puzzle/presentation/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _narrowTray(final Widget child) => MaterialApp(
  theme: AppThemeData.of(AppPalette.classic, Brightness.light),
  localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.delegate.supportedLocales,
  home: Scaffold(
    body: Center(child: SizedBox(width: 230, child: child)),
  ),
);

void main() {
  testWidgets('the date gets enough room for the month in a narrow race header', (final tester) async {
    await tester.pumpWidget(
      _narrowTray(
        RaceHeader(
          date: DateTime(2026, 2, 9),
          isStarted: true,
          startAtMs: 0,
          stoppedAtMs: 135000,
          now: DateTime.now,
          onLeave: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.text('February 9')).width, greaterThanOrEqualTo(160));
    expect(find.text('2:15'), findsOneWidget);
  });

  testWidgets('unfinished result fits the landscape tray and opens the player board', (final tester) async {
    String? selected;
    await tester.pumpWidget(
      _narrowTray(
        RaceResultSheet(
          standings: const [
            RaceStanding(
              player: RacePlayer(uid: 'other', nickname: 'Legionary', colorIndex: 1, joinedAt: 0, durationMs: 120000),
              outcome: RaceOutcome.finished,
              place: 1,
            ),
            RaceStanding(
              player: RacePlayer(uid: 'me', nickname: 'You', colorIndex: 0, joinedAt: 0),
              outcome: RaceOutcome.notFinished,
            ),
          ],
          myUid: 'me',
          myBoard: RaceBoard([]),
          startAtMs: 0,
          totalPieces: 8,
          shownUid: null,
          onShowBoard: (final uid) => selected = uid,
          solverLevel: null,
          graceEndsAtMs: null,
          now: DateTime.now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text(S.current.raceResultNotFinished), findsNWidgets(2));
    await tester.tap(find.text('You'));
    expect(selected, 'me');
  });
}
