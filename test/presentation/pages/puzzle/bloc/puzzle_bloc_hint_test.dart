import 'dart:async';

import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/contracts/settings_query.dart';
import 'package:caesar_puzzle/application/models/calendar_day_stats.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_data.dart';
import 'package:caesar_puzzle/application/models/solved_solution_record.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/application/solve_puzzle_use_case.dart';
import 'package:caesar_puzzle/core/models/piece_type.dart';
import 'package:caesar_puzzle/core/models/place_zone.dart';
import 'package:caesar_puzzle/core/models/placement.dart';
import 'package:caesar_puzzle/core/models/position.dart';
import 'package:caesar_puzzle/domain/algorithms/dancing_links/solver_service.dart';
import 'package:caesar_puzzle/domain/entities/puzzle_board_entity.dart';
import 'package:caesar_puzzle/domain/entities/puzzle_grid_entity.dart';
import 'package:caesar_puzzle/domain/entities/puzzle_piece_entity.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/injection.dart';
import 'package:caesar_puzzle/presentation/models/puzzle_piece_ui.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/bloc/puzzle_bloc.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_piece_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSettingsQuery implements SettingsQuery {
  @override
  bool get preventOverlap => false;

  @override
  bool get requireSolutions => false;

  @override
  bool get showSolutionCount => false;

  @override
  bool get separateMoveColors => false;

  @override
  bool get snapToGridOnTransform => false;
}

class _FakeSolverService implements PuzzleSolverService {
  @override
  Future<Iterable<List<String>>> solve({
    required final Iterable<PuzzlePieceEntity> pieces,
    required final PuzzleGridEntity grid,
    final bool keepUserMoves = false,
    final DateTime? date,
  }) async => const <List<String>>[];
}

class _FakePuzzleHistoryRepository implements PuzzleHistoryRepository {
  @override
  Future<void> clearLocalData() async {}

  @override
  Future<void> markAllLocalDataForUpload() async {}

  @override
  Future<String> createSession(final PuzzleSessionData session) async => 'session-id';

  @override
  Future<PuzzleSessionData?> getLatestUnsolvedSession({
    required final DateTime puzzleDate,
  }) async => null;

  @override
  Future<bool> hasAnyLocalSessions() async => false;

  @override
  Future<List<PuzzleSessionData>> getSolvedStandardSessions({
    required final DateTime from,
    required final DateTime to,
  }) async => const [];

  final assistedDates = <DateTime>[];

  @override
  Future<void> markPuzzleAssisted({required final DateTime puzzleDate, required final String configId}) async =>
      assistedDates.add(puzzleDate);

  @override
  Future<bool> isPuzzleAssisted({required final DateTime puzzleDate, required final String configId}) async => false;

  @override
  Stream<int> watchSolvedSolutionCount() => Stream.value(0);

  @override
  Future<List<SolvedSolutionRecord>> getSolvedSolutions({
    required final DateTime from,
    required final DateTime to,
  }) async => const [];

  @override
  Future<String?> getConfigJson(final String configId) async => null;

  @override
  Future<void> markSessionSolved({
    required final String sessionId,
    required final DateTime puzzleDate,
    required final String configId,
    required final Iterable<String> solutionSignatures,
    final DateTime? completedAt,
  }) async {}

  @override
  Future<void> updateSession(final PuzzleSessionData session) async {}

  @override
  Future<void> upsertSolutionCount({
    required final DateTime puzzleDate,
    required final String configId,
    required final int totalSolutions,
    final DateTime? computedAt,
  }) async {}

  @override
  Future<String> upsertConfig({
    required final String configJson,
    final DateTime? createdAt,
  }) async => 'cfg';

  @override
  Stream<List<CalendarDayStats>> watchCalendarStats({
    required final DateTime from,
    required final DateTime to,
  }) => const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsByDate({
    required final DateTime puzzleDate,
  }) => const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsByMonthDay({
    required final DateTime puzzleDate,
  }) => const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsInPuzzleDateRange({
    required final DateTime from,
    required final DateTime to,
  }) => const Stream.empty();
}

class _FakeSyncRunner implements SyncRunner {
  @override
  Future<void> dispose() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> runExclusiveSync() async {}

  @override
  void publishProfileNow() {}

  @override
  void requestSync() {}

  @override
  void resume({final bool requestImmediateSync = true}) {}

  @override
  void start({final bool requestImmediateSync = true}) {}

  @override
  void stop() {}
}

class _TestPuzzleBloc extends PuzzleBloc {
  _TestPuzzleBloc({
    required super.settings,
    required super.solvePuzzleUseCase,
    required super.sessionRecorder,
  });

  void emitForTest(final PuzzleState state) => emit(state);
}

PuzzlePieceUI _piece({
  required final String id,
  required final PieceType type,
  required final Offset position,
  required final PlaceZone zone,
  final bool isConfigItem = false,
  final bool isUsersItem = true,
}) => PuzzlePieceUI(
  id: id,
  position: position,
  placeZone: zone,
  type: type,
  originalPath: generatePathForType(type, 10),
  color: () => Colors.blue,
  centerPoint: const Offset(5, 5),
  isConfigItem: isConfigItem,
  isUsersItem: isUsersItem,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    if (!getIt.isRegistered<SyncRunner>()) {
      getIt.registerSingleton<SyncRunner>(_FakeSyncRunner());
    }
  });

  tearDown(() async {
    if (getIt.isRegistered<SyncRunner>()) {
      await getIt.unregister<SyncRunner>();
    }
  });

  test(
    'showHint marks state solved when hint places final board piece to valid grid position',
    () async {
      final repository = _FakePuzzleHistoryRepository();
      final bloc = _TestPuzzleBloc(
        settings: _FakeSettingsQuery(),
        solvePuzzleUseCase: SolvePuzzleUseCase(_FakeSolverService()),
        sessionRecorder: PuzzleHistoryUseCase(repository),
      );

      const grid = PuzzleGridEntity(
        cellSize: 10,
        rows: 7,
        columns: 7,
        origin: Position(dx: 0, dy: 0),
      );
      const board = PuzzleBoardEntity(
        cellSize: 10,
        rows: 7,
        columns: 7,
        origin: Position(dx: 100, dy: 0),
      );

      final config = _piece(
        id: 'zone1',
        type: PieceType.zone1,
        position: const Offset(0, 0),
        zone: PlaceZone.grid,
        isConfigItem: true,
        isUsersItem: true,
      );
      final square = _piece(
        id: 'Square',
        type: PieceType.square,
        position: const Offset(110, 10),
        zone: PlaceZone.board,
        isConfigItem: false,
        isUsersItem: true,
      );

      final solution = <String, PlacementParams>{
        'Square': PlacementParams('Square', 2, 2, 0, false),
      };

      bloc.emitForTest(
        PuzzleState.initial().copyWith(
          status: GameStatus.playing,
          gridConfig: grid,
          boardConfig: board,
          pieces: [config, square],
          solutions: [solution],
          applicableSolutions: [solution],
          moveHistory: const [],
          moveIndex: 0,
          firstMoveAt: DateTime.now().millisecondsSinceEpoch - 3000,
          lastResumedAt: DateTime.now().millisecondsSinceEpoch - 1000,
        ),
      );

      bloc.add(const PuzzleEvent.showHint());
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(bloc.state.status, GameStatus.solvedByUser);
      expect(bloc.state.lastResumedAt, isNull);
      expect(bloc.state.gridPieces.any((final p) => p.id == 'Square'), isTrue);
      expect(repository.assistedDates, [bloc.state.selectedDate]);

      await bloc.close();
    },
  );

  test('hinted piece keeps the hint mark only while it is at the hinted cells', () async {
    final bloc = _TestPuzzleBloc(
      settings: _FakeSettingsQuery(),
      solvePuzzleUseCase: SolvePuzzleUseCase(_FakeSolverService()),
      sessionRecorder: PuzzleHistoryUseCase(_FakePuzzleHistoryRepository()),
    );
    const grid = PuzzleGridEntity(cellSize: 10, rows: 7, columns: 7, origin: Position(dx: 0, dy: 0));
    const board = PuzzleBoardEntity(cellSize: 10, rows: 7, columns: 7, origin: Position(dx: 100, dy: 0));
    final square = _piece(id: 'Square', type: PieceType.square, position: const Offset(110, 10), zone: PlaceZone.board);
    final v = _piece(id: 'V-Shape', type: PieceType.vShape, position: const Offset(140, 40), zone: PlaceZone.board);
    final solution = <String, PlacementParams>{'Square': PlacementParams('Square', 2, 2, 0, false)};
    bloc.emitForTest(
      PuzzleState.initial().copyWith(
        status: GameStatus.playing,
        gridConfig: grid,
        boardConfig: board,
        pieces: [square, v],
        solutions: [solution],
        applicableSolutions: [solution],
      ),
    );

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));
    Future<void> drag(final Offset from, final Offset to) async {
      bloc.add(PuzzleEvent.onPanStart(from));
      await settle();
      bloc.add(PuzzleEvent.onPanUpdate(to));
      await settle();
      bloc.add(PuzzleEvent.onPanEnd(to));
      await settle();
    }

    bool isHinted() => !bloc.state.pieces.firstWhere((final p) => p.id == 'Square').isUsersItem;

    bloc.add(const PuzzleEvent.showHint());
    await settle();
    expect(isHinted(), isTrue);

    await drag(const Offset(25, 25), const Offset(45, 45));
    expect(isHinted(), isFalse);

    await drag(const Offset(45, 45), const Offset(25, 25));
    expect(isHinted(), isTrue);

    bloc.add(const PuzzleEvent.undo());
    await settle();
    expect(isHinted(), isFalse);

    bloc.add(const PuzzleEvent.redo());
    await settle();
    expect(isHinted(), isTrue);

    await bloc.close();
  });

  test('a piece put back at a hinted place is hinted even after the hint was undone', () async {
    final bloc = _TestPuzzleBloc(
      settings: _FakeSettingsQuery(),
      solvePuzzleUseCase: SolvePuzzleUseCase(_FakeSolverService()),
      sessionRecorder: PuzzleHistoryUseCase(_FakePuzzleHistoryRepository()),
    );
    const grid = PuzzleGridEntity(cellSize: 10, rows: 7, columns: 7, origin: Position(dx: 0, dy: 0));
    const board = PuzzleBoardEntity(cellSize: 10, rows: 7, columns: 7, origin: Position(dx: 100, dy: 0));
    final square = _piece(id: 'Square', type: PieceType.square, position: const Offset(110, 10), zone: PlaceZone.board);
    final solution = <String, PlacementParams>{'Square': PlacementParams('Square', 2, 2, 0, false)};
    bloc.emitForTest(
      PuzzleState.initial().copyWith(
        status: GameStatus.playing,
        gridConfig: grid,
        boardConfig: board,
        pieces: [square],
        solutions: [solution],
        applicableSolutions: [solution],
      ),
    );

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 50));
    PuzzlePieceUI current() => bloc.state.pieces.firstWhere((final p) => p.id == 'Square');

    bloc.add(const PuzzleEvent.showHint());
    await settle();
    bloc.add(const PuzzleEvent.undo());
    await settle();
    expect(current().placeZone, PlaceZone.board);
    expect(bloc.state.selectedPieceId, isNull, reason: 'a piece undone back to the tray is not selected');

    const grab = Offset(112, 12);
    bloc.add(const PuzzleEvent.onPanStart(grab));
    await settle();
    final target = const Offset(20, 20) + bloc.state.dragStartOffset!;
    bloc.add(PuzzleEvent.onPanUpdate(target));
    await settle();
    bloc.add(PuzzleEvent.onPanEnd(target));
    await settle();

    expect(current().placeZone, PlaceZone.grid);
    expect(current().position, const Offset(20, 20));
    expect(current().isUsersItem, isFalse);

    await bloc.close();
  });
}
