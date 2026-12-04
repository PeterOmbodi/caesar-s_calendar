import 'package:caesar_puzzle/application/race/solver_level.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_lobby_screen.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_room_screen.dart';
import 'package:caesar_puzzle/presentation/pages/race/solver_level_name.dart';
import 'package:caesar_puzzle/presentation/theme/app_palette.dart';
import 'package:caesar_puzzle/presentation/theme/theme.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A player who never signed in.
class _GuestAuth extends Cubit<AuthState> implements AuthCubit {
  _GuestAuth() : super(AuthState.initial(isAvailable: true));

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> openLobby(final WidgetTester tester) async {
    tester.view.physicalSize = const Size(1180, 2000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      BlocProvider<AuthCubit>(
        create: (_) => _GuestAuth(),
        child: MaterialApp(
          theme: AppThemeData.of(AppPalette.classic, Brightness.light),
          localizationsDelegates: [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.delegate.supportedLocales,
          home: const RaceLobbyScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a guest can start a race against the bot without an account', (final tester) async {
    await openLobby(tester);
    expect(find.text(S.current.raceSignInRequired), findsOneWidget);

    await tester.tap(find.text(S.current.raceVsSolver));
    await tester.pumpAndSettle();
    final level = SolverLevel.values.first;
    await tester.tap(find.text(level.label));
    // One frame: the bot room is open. Waiting longer lets the bot race start and leave the lobby for the game.
    await tester.pump();

    final room = tester.widget<RaceRoomScreen>(find.byType(RaceRoomScreen, skipOffstage: false));
    expect(room.solverLevel, level);
    expect(room.code, isNull);

    // Close the room, then let the bot finish its search: it yields with zero timers and, finding the room left,
    // stops its clock on the first tick.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
