import 'dart:async';

import 'package:caesar_puzzle/application/contracts/race_room_repository.dart';
import 'package:caesar_puzzle/application/race/race_player.dart';
import 'package:caesar_puzzle/application/race/race_room.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/injection.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_failure_text.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_room_screen.dart';
import 'package:caesar_puzzle/presentation/theme/app_palette.dart';
import 'package:caesar_puzzle/presentation/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_race_room_repository.dart';

RacePlayer _player(final String uid) => RacePlayer(uid: uid, nickname: uid, colorIndex: 0, joinedAt: 1000);

final _roomWithGuest = RaceRoom(
  code: 'K7M4P',
  hostUid: 'host',
  status: RaceRoomStatus.lobby,
  maxPlayers: 2,
  graceSec: 60,
  hints: 0,
  round: 1,
  players: [_player('host'), _player('me')],
);

void main() {
  late FakeRaceRoomRepository repository;
  late StreamController<String> links;
  late bool hasSwitched;
  late bool hasReturned;
  String? result;

  tearDown(() async {
    getIt.unregister<RaceRoomRepository>();
    await links.close();
    await repository.dispose();
  });

  /// Opens the room and the question about another room over it.
  Future<void> askToSwitch(final WidgetTester tester) async {
    // Made inside the test, so that their events run on the test's clock.
    repository = FakeRaceRoomRepository();
    getIt.registerSingleton<RaceRoomRepository>(repository);
    links = StreamController<String>.broadcast();
    hasSwitched = false;
    hasReturned = false;
    result = null;
    tester.view.physicalSize = const Size(1180, 2000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppThemeData.of(AppPalette.classic, Brightness.light),
        localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.delegate.supportedLocales,
        home: Builder(
          builder: (final context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<String>(
                MaterialPageRoute(
                  builder: (_) => RaceRoomScreen(
                    profile: const RaceProfile(nickname: 'me', colorIndex: 0),
                    code: 'K7M4P',
                    linkCodes: links.stream,
                    onSwitchRoom: (_) => hasSwitched = true,
                  ),
                ),
              );
              hasReturned = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    repository.emit(_roomWithGuest);
    await tester.pump();
    links.add('ZX98Y');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(S.current.raceSwitchRoomMessage), findsOneWidget);
  }

  Future<void> expectBackInLobby(final WidgetTester tester, final String message) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.text(S.current.raceSwitchRoomMessage), findsNothing);
    expect(find.byType(RaceRoomScreen), findsNothing);
    expect(hasReturned, isTrue);
    expect(result, message);
    expect(hasSwitched, isFalse);
  }

  testWidgets('the host closing the room while the question is open takes the dialog and the room away', (
    final tester,
  ) async {
    await askToSwitch(tester);
    repository.emit(null);
    await expectBackInLobby(tester, S.current.raceRoomClosed);
  });

  testWidgets('a room error while the question is open takes the dialog and the room away', (final tester) async {
    await askToSwitch(tester);
    repository.emitError(const RaceRoomException(RaceRoomFailure.offline));
    await expectBackInLobby(tester, RaceRoomFailure.offline.text);
  });
}
