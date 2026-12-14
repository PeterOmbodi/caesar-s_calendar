import 'dart:async';

import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/contracts/settings_query.dart';
import 'package:caesar_puzzle/application/models/calendar_day_stats.dart';
import 'package:caesar_puzzle/application/models/puzzle_piece_snapshot.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_data.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_status.dart';
import 'package:caesar_puzzle/application/models/solved_solution_record.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/application/solve_puzzle_use_case.dart';
import 'package:caesar_puzzle/core/models/cell.dart';
import 'package:caesar_puzzle/core/models/move.dart';
import 'package:caesar_puzzle/core/models/place_zone.dart';
import 'package:caesar_puzzle/core/models/position.dart';
import 'package:caesar_puzzle/domain/algorithms/dancing_links/solver_service.dart';
import 'package:caesar_puzzle/domain/entities/puzzle_grid_entity.dart';
import 'package:caesar_puzzle/domain/entities/puzzle_piece_entity.dart';
import 'package:caesar_puzzle/presentation/layout/screen_spec.dart';
import 'package:caesar_puzzle/presentation/models/drawn_group.dart';
import 'package:caesar_puzzle/presentation/models/puzzle_piece_ui.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/bloc/puzzle_bloc.dart';
import 'package:caesar_puzzle/presentation/services/layout_service.dart';
import 'package:caesar_puzzle/presentation/utils/calendar_cells.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_entity_extension.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_grid_extension.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_piece_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeSettingsQuery implements SettingsQuery {
  _FakeSettingsQuery({this.preventOverlap = false, this.snapToGridOnTransform = false});

  @override
  final bool preventOverlap;

  @override
  bool get requireSolutions => false;

  @override
  bool get showSolutionCount => false;

  @override
  bool get separateMoveColors => false;

  @override
  final bool snapToGridOnTransform;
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
  Future<PuzzleSessionData?> getLatestUnsolvedSession({required final DateTime puzzleDate}) async => null;

  @override
  Future<bool> hasAnyLocalSessions() async => false;

  @override
  Future<List<PuzzleSessionData>> getSolvedStandardSessions({
    required final DateTime from,
    required final DateTime to,
  }) async => const [];

  @override
  Future<void> markPuzzleAssisted({required final DateTime puzzleDate, required final String configId}) async {}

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
  Future<String> upsertConfig({required final String configJson, final DateTime? createdAt}) async => 'cfg';

  @override
  Stream<List<CalendarDayStats>> watchCalendarStats({required final DateTime from, required final DateTime to}) =>
      const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsByDate({required final DateTime puzzleDate}) => const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsByMonthDay({required final DateTime puzzleDate}) => const Stream.empty();

  @override
  Stream<List<PuzzleSessionData>> watchSessionsInPuzzleDateRange({
    required final DateTime from,
    required final DateTime to,
  }) => const Stream.empty();
}

Future<void> _drain() async {
  await Future<void>.delayed(const Duration(milliseconds: 60));
}

Future<void> _tap(final PuzzleBloc bloc, final Offset position) async {
  bloc.add(PuzzleEvent.onTapDown(position));
  await _drain();
  bloc.add(PuzzleEvent.onTapUp(position));
  await _drain();
}

// Flutter delivers a double tap as tap down of the first tap, then double tap down (the tap itself is cancelled).
Future<void> _doubleTap(final PuzzleBloc bloc, final Offset position) async {
  bloc.add(PuzzleEvent.onTapDown(position));
  await _drain();
  bloc.add(PuzzleEvent.onDoubleTapDown(position));
  await _drain();
}

PuzzlePieceUI _piece(final PuzzleBloc bloc, final String id) => bloc.state.pieces.firstWhere((final p) => p.id == id);

Offset _pieceAnchor(final PuzzleBloc bloc, final String id) {
  final piece = _piece(bloc, id);
  return piece.transformLocalPoint(piece.centerPoint);
}

Offset _cellCenter(final PuzzleBloc bloc, final int row, final int col) {
  final grid = bloc.state.gridConfig;
  return grid.cellTopLeft(Cell(row, col)) + Offset(grid.cellSize / 2, grid.cellSize / 2);
}

Future<void> _dragOver(final PuzzleBloc bloc, final String id, final List<Cell> cells) async {
  bloc.add(PuzzleEvent.onPanStart(_pieceAnchor(bloc, id)));
  await _drain();
  final offset = bloc.state.dragStartOffset!;
  var pointer = Offset.zero;
  for (final cell in cells) {
    pointer = bloc.state.gridConfig.cellTopLeft(cell) + offset;
    bloc.add(PuzzleEvent.onPanUpdate(pointer));
    await _drain();
  }
  bloc.add(PuzzleEvent.onPanEnd(pointer));
  await _drain();
}

// A fixed date keeps the month and day cells, which cannot be drawn, away from the cells the tests draw.
Future<void> _readyToDraw(final PuzzleBloc bloc) async {
  bloc.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
  await Future<void>.delayed(const Duration(milliseconds: 250));
  bloc.add(PuzzleEvent.setPuzzleDate(DateTime(2026, 12, 31)));
  await Future<void>.delayed(const Duration(milliseconds: 250));
}

List<Cell> _dateCells(final PuzzleBloc bloc) =>
    dateCells(grid: bloc.state.gridConfig, pieces: bloc.state.pieces, date: bloc.state.selectedDate).toList();

Future<void> _drawCells(final PuzzleBloc bloc, final List<Cell> cells) async {
  bloc.add(PuzzleEvent.onPanStart(_cellCenter(bloc, cells.first.row, cells.first.col)));
  await _drain();
  for (final cell in cells.skip(1)) {
    bloc.add(PuzzleEvent.onPanUpdate(_cellCenter(bloc, cell.row, cell.col)));
    await _drain();
  }
  bloc.add(PuzzleEvent.onPanEnd(_cellCenter(bloc, cells.last.row, cells.last.col)));
  await _drain();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PuzzleBloc? bloc;

  setUp(() {
    final solveUseCase = SolvePuzzleUseCase(_FakeSolverService());
    final historyUseCase = PuzzleHistoryUseCase(_FakePuzzleHistoryRepository());
    bloc = PuzzleBloc(
      settings: _FakeSettingsQuery(),
      solvePuzzleUseCase: solveUseCase,
      sessionRecorder: historyUseCase,
    );
  });

  tearDown(() async {
    await bloc?.close();
  });

  test('difficulty change before first move replaces stale easy value', () {
    bloc!.markCurrentSessionDifficulty(PuzzleSessionDifficulty.easy);
    expect(bloc!.currentSessionDifficulty, PuzzleSessionDifficulty.easy);

    bloc!.markCurrentSessionDifficulty(PuzzleSessionDifficulty.medium);

    expect(bloc!.currentSessionDifficulty, PuzzleSessionDifficulty.medium);
  });

  test('onPanUpdate over grid enables preview with snapped position', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final boardPiece = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final panStartPoint = boardPiece.position + boardPiece.centerPoint;
    bloc!.add(PuzzleEvent.onPanStart(panStartPoint));
    await _drain();
    expect(bloc!.state.dragStartOffset, isNotNull);

    final targetPosition = Offset(
      bloc!.state.gridConfig.origin.dx + bloc!.state.gridConfig.cellSize * 2,
      bloc!.state.gridConfig.origin.dy + bloc!.state.gridConfig.cellSize * 2,
    );
    final local = targetPosition + bloc!.state.dragStartOffset!;
    bloc!.add(PuzzleEvent.onPanUpdate(local));
    await _drain();

    expect(bloc!.state.showPreview, isTrue);
    expect(bloc!.state.previewPosition, bloc!.state.gridConfig.snapToGrid(targetPosition));
  });

  test('move then rotate then undo returns the piece to its centered tray slot', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(393, 640), maxCell: ScreenSpec.compactMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    bloc!.add(PuzzleEvent.onPanStart(_pieceAnchor(bloc!, 'Square')));
    await _drain();
    final target = bloc!.state.gridConfig.cellTopLeft(Cell(2, 2));
    final pointer = target + bloc!.state.dragStartOffset!;
    bloc!.add(PuzzleEvent.onPanUpdate(pointer));
    await _drain();
    bloc!.add(PuzzleEvent.onPanEnd(pointer));
    await _drain();
    expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);

    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final expected = const LayoutService()
        .buildInitialLayout(Offset.zero & const Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell)
        .pieces
        .firstWhere((final piece) => piece.id == 'Square');
    bloc!.add(const PuzzleEvent.undo());
    await _drain();
    expect(_piece(bloc!, 'Square').placeZone, PlaceZone.board);
    expect((_piece(bloc!, 'Square').position - expected.position).distance, closeTo(0, 0.001));

    bloc!.add(const PuzzleEvent.redo());
    await _drain();
    expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);
    expect(_piece(bloc!, 'Square').position, bloc!.state.gridConfig.cellTopLeft(Cell(2, 2)));

    final state = bloc!.state;
    final session = PuzzleSessionData(
      id: 'rotation-regression',
      puzzleDate: state.selectedDate,
      configId: 'standard',
      difficulty: PuzzleSessionDifficulty.hard,
      status: PuzzleSessionStatus.unsolved,
      startedAt: 1000,
      firstMoveAt: 1000,
      lastResumedAt: null,
      activeElapsedMs: 0,
      updatedAt: 1000,
      completedAt: null,
      moveIndex: state.moveIndex,
      moveHistoryVersion: 1,
      pieces: [
        for (final piece in state.pieces)
          PuzzlePieceSnapshot(
            id: piece.id,
            placeZone: piece.placeZone,
            position: Position(dx: piece.position.dx, dy: piece.position.dy),
            rotation: piece.rotation,
            isFlipped: piece.isFlipped,
            isUsersItem: piece.isUsersItem,
            isConfigItem: piece.isConfigItem,
          ),
      ],
      moveHistory: state.moveHistory,
    );
    bloc!.add(const PuzzleEvent.setViewSize(Size(393, 640), maxCell: ScreenSpec.compactMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    bloc!.add(PuzzleEvent.restoreSession(session));
    await _drain();
    expect(_piece(bloc!, 'Square').position, bloc!.state.gridConfig.cellTopLeft(Cell(2, 2)));
    bloc!.add(const PuzzleEvent.undo());
    await _drain();
    final portraitSlot = const LayoutService()
        .buildInitialLayout(Offset.zero & const Size(393, 640), maxCell: ScreenSpec.compactMaxCell)
        .pieces
        .firstWhere((final piece) => piece.id == 'Square');
    expect((_piece(bloc!, 'Square').position - portraitSlot.position).distance, closeTo(0, 0.001));
  });

  test('pan from free grid cell creates and extends drawn group', () async {
    await _readyToDraw(bloc!);

    await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1), Cell(1, 1)]);

    expect(bloc!.state.isDrawingGroup, isFalse);
    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0), Cell(0, 1), Cell(1, 1)});
  });

  test('tap adds an orthogonally adjacent free cell to drawn group', () async {
    await _readyToDraw(bloc!);
    await _drawCells(bloc!, [Cell(0, 0)]);

    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 0, 1)));
    await _drain();

    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0), Cell(0, 1)});
  });

  test('tap ignores diagonal and non-adjacent cells', () async {
    await _readyToDraw(bloc!);
    await _drawCells(bloc!, [Cell(0, 0)]);

    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 1, 1)));
    await _drain();
    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 0, 2)));
    await _drain();

    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0)});
  });

  test('tap on an occupied cell cancels the drawn group', () async {
    await _readyToDraw(bloc!);

    final square = bloc!.state.boardPieces.firstWhere((final piece) => piece.id == 'Square');
    final gridPosition = bloc!.state.gridConfig.cellTopLeft(Cell(0, 0));
    final pieces = bloc!.state.pieces
        .map(
          (final piece) =>
              piece.id == square.id ? piece.copyWith(position: gridPosition, placeZone: PlaceZone.grid) : piece,
        )
        .toList();
    (bloc! as dynamic).emit(bloc!.state.copyWith(pieces: pieces));
    await _drawCells(bloc!, [Cell(3, 0)]);

    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 2, 0)));
    await _drain();

    expect(bloc!.state.drawnGroup, isNull);
  });

  test('tap does not start a drawn group', () async {
    await _readyToDraw(bloc!);

    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 0, 0)));
    await _drain();

    expect(bloc!.state.drawnGroup, isNull);
  });

  test('tap on a drawn cell still removes it', () async {
    await _readyToDraw(bloc!);
    await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1)]);

    bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, 0, 1)));
    await _drain();

    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0)});
  });

  test('drawn group status is too small before five cells', () async {
    await _readyToDraw(bloc!);

    await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0)]);

    expect(bloc!.state.drawnGroupCommitStatus, DrawnGroupCommitStatus.tooSmall);
  });

  test('drawn group status is committable for recognized valid shape', () async {
    await _readyToDraw(bloc!);

    await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)]);

    expect(bloc!.state.drawnGroupCommitStatus, DrawnGroupCommitStatus.committable);
  });

  test('drawn group status is invalid for unrecognized shape with at least five cells', () async {
    await _readyToDraw(bloc!);

    await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1), Cell(0, 2), Cell(0, 3), Cell(0, 4)]);

    expect(bloc!.state.drawnGroupCommitStatus, DrawnGroupCommitStatus.invalid);
  });

  test('existing drawn group can be extended only from group cell', () async {
    await _readyToDraw(bloc!);

    await _drawCells(bloc!, [Cell(0, 0)]);

    bloc!.add(PuzzleEvent.onPanStart(_cellCenter(bloc!, 0, 1)));
    await _drain();
    bloc!.add(PuzzleEvent.onPanUpdate(_cellCenter(bloc!, 0, 2)));
    await _drain();
    bloc!.add(PuzzleEvent.onPanEnd(_cellCenter(bloc!, 0, 2)));
    await _drain();

    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0)});

    bloc!.add(PuzzleEvent.onPanStart(_cellCenter(bloc!, 0, 0)));
    await _drain();
    bloc!.add(PuzzleEvent.onPanUpdate(_cellCenter(bloc!, 0, 1)));
    await _drain();
    bloc!.add(PuzzleEvent.onPanEnd(_cellCenter(bloc!, 0, 1)));
    await _drain();

    expect(bloc!.state.drawnGroup?.cellSet, {Cell(0, 0), Cell(0, 1)});
  });

  test('double tap on matching drawn group moves board piece to grid', () async {
    await _readyToDraw(bloc!);

    final squareCells = [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)];
    await _drawCells(bloc!, squareCells);

    bloc!.add(PuzzleEvent.onDoubleTapDown(_cellCenter(bloc!, 0, 0)));
    await _drain();

    final square = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(square.placeZone, PlaceZone.grid);
    expect(square.cells(bloc!.state.gridConfig.origin, bloc!.state.gridConfig.cellSize), squareCells.toSet());
    expect(bloc!.state.drawnGroup, isNull);
    expect(bloc!.state.moveHistory, hasLength(1));
  });

  test('double tap on matching drawn group can move grid piece again', () async {
    await _readyToDraw(bloc!);

    final firstCells = [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)];
    await _drawCells(bloc!, firstCells);
    bloc!.add(PuzzleEvent.onDoubleTapDown(_cellCenter(bloc!, 0, 0)));
    await _drain();

    final secondCells = [Cell(3, 0), Cell(3, 1), Cell(4, 1), Cell(4, 0), Cell(5, 0), Cell(5, 1)];
    await _drawCells(bloc!, secondCells);
    bloc!.add(PuzzleEvent.onDoubleTapDown(_cellCenter(bloc!, 3, 0)));
    await _drain();

    final square = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(square.placeZone, PlaceZone.grid);
    expect(square.cells(bloc!.state.gridConfig.origin, bloc!.state.gridConfig.cellSize), secondCells.toSet());
    expect(bloc!.state.moveHistory, hasLength(2));
  });

  test('drawn group commit preserves transform data for undo', () async {
    await _readyToDraw(bloc!);

    final originalSquare = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final rotatedSquareCells = [Cell(0, 0), Cell(0, 1), Cell(0, 2), Cell(1, 2), Cell(1, 1), Cell(1, 0)];
    await _drawCells(bloc!, rotatedSquareCells);

    bloc!.add(PuzzleEvent.onDoubleTapDown(_cellCenter(bloc!, 0, 0)));
    await _drain();

    final placedSquare = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(placedSquare.placeZone, PlaceZone.grid);
    expect(placedSquare.rotation, isNot(originalSquare.rotation));

    bloc!.add(const PuzzleEvent.undo());
    await _drain();

    final restoredSquare = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(restoredSquare.placeZone, PlaceZone.board);
    expect(restoredSquare.position, originalSquare.position);
    expect(restoredSquare.rotation, originalSquare.rotation);
    expect(restoredSquare.isFlipped, originalSquare.isFlipped);
  });

  test('drawn group commit marks moved piece as user item', () async {
    await _readyToDraw(bloc!);

    final square = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final pieces = bloc!.state.pieces.map((final p) => p.id == square.id ? p.copyWith(isUsersItem: false) : p).toList();
    (bloc! as dynamic).emit(bloc!.state.copyWith(pieces: pieces));

    final squareCells = [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)];
    await _drawCells(bloc!, squareCells);
    bloc!.add(PuzzleEvent.onDoubleTapDown(_cellCenter(bloc!, 0, 0)));
    await _drain();

    final movedSquare = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(movedSquare.isUsersItem, isTrue);
    expect(bloc!.state.moveHistory.whereType<HintMove>(), isEmpty);
    expect(bloc!.state.moveHistory.whereType<MovePiece>(), hasLength(1));
  });

  test('tap down emitted after drawn commit does not select committed piece', () async {
    await _readyToDraw(bloc!);

    final squareCells = [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)];
    await _drawCells(bloc!, squareCells);
    final tapPosition = _cellCenter(bloc!, 0, 0);

    bloc!.add(PuzzleEvent.onDoubleTapDown(tapPosition));
    await _drain();
    bloc!.add(PuzzleEvent.onTapDown(tapPosition));
    await _drain();

    expect(bloc!.state.pointerPiece, isNull);
    final square = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(square.isUsersItem, isTrue);
  });

  test('tap up then tap down after drawn commit does not select committed piece', () async {
    await _readyToDraw(bloc!);

    final squareCells = [Cell(0, 0), Cell(0, 1), Cell(1, 1), Cell(1, 0), Cell(2, 0), Cell(2, 1)];
    await _drawCells(bloc!, squareCells);
    final tapPosition = _cellCenter(bloc!, 0, 0);

    bloc!.add(PuzzleEvent.onDoubleTapDown(tapPosition));
    await _drain();
    bloc!.add(PuzzleEvent.onTapUp(tapPosition));
    await _drain();
    bloc!.add(PuzzleEvent.onTapDown(tapPosition));
    await _drain();

    expect(bloc!.state.pointerPiece, isNull);
  });

  group('cancel drawing', () {
    test('tap outside the board cancels the drawn group', () async {
      await _readyToDraw(bloc!);
      await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1)]);

      bloc!.add(const PuzzleEvent.onTapUp(Offset(-50, -50)));
      await _drain();

      expect(bloc!.state.drawnGroup, isNull);
    });

    test('tap on a tray piece cancels the drawn group and selects the piece', () async {
      await _readyToDraw(bloc!);
      await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1)]);

      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));

      expect(bloc!.state.drawnGroup, isNull);
      expect(bloc!.state.selectedPieceId, 'Square');
    });

    test('tap on a date cell cancels the drawn group', () async {
      await _readyToDraw(bloc!);
      await _drawCells(bloc!, [Cell(0, 0)]);
      final dayCell = _dateCells(bloc!).last;

      bloc!.add(PuzzleEvent.onTapUp(_cellCenter(bloc!, dayCell.row, dayCell.col)));
      await _drain();

      expect(bloc!.state.drawnGroup, isNull);
    });

    test('drawing neither starts on nor runs over a date cell', () async {
      await _readyToDraw(bloc!);
      final monthCell = _dateCells(bloc!).first;
      final neighbor = Cell(monthCell.row, monthCell.col - 1);

      await _drawCells(bloc!, [monthCell]);
      expect(bloc!.state.drawnGroup, isNull);

      await _drawCells(bloc!, [neighbor, monthCell]);
      expect(bloc!.state.drawnGroup?.cellSet, {neighbor});
    });

    test('undo while drawing clears only the drawn group', () async {
      await _readyToDraw(bloc!);
      await _dragOver(bloc!, 'Square', [Cell(4, 0)]);
      await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1)]);
      expect(bloc!.state.isUndoEnabled, isTrue);

      bloc!.add(const PuzzleEvent.undo());
      await _drain();

      expect(bloc!.state.drawnGroup, isNull);
      expect(bloc!.state.moveIndex, 1);
      expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);
    });

    test('undo is enabled by a drawn group before any move', () async {
      await _readyToDraw(bloc!);
      expect(bloc!.state.isUndoEnabled, isFalse);

      await _drawCells(bloc!, [Cell(0, 0)]);

      expect(bloc!.state.isUndoEnabled, isTrue);
    });

    test('redo clears the drawn group', () async {
      await _readyToDraw(bloc!);
      await _dragOver(bloc!, 'Square', [Cell(4, 0)]);
      bloc!.add(const PuzzleEvent.undo());
      await _drain();
      await _drawCells(bloc!, [Cell(0, 0), Cell(0, 1)]);

      bloc!.add(const PuzzleEvent.redo());
      await _drain();

      expect(bloc!.state.drawnGroup, isNull);
      expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);
    });
  });

  test('manual flip of hint piece marks it as user item', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final square = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final pieces = bloc!.state.pieces.map((final p) => p.id == square.id ? p.copyWith(isUsersItem: false) : p).toList();
    (bloc! as dynamic).emit(bloc!.state.copyWith(pieces: pieces, selectedPieceId: square.id));

    final hintedSquare = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    bloc!.add(PuzzleEvent.onDoubleTapDown(hintedSquare.position + hintedSquare.centerPoint));
    await _drain();

    final updatedSquare = bloc!.state.pieces.firstWhere((final p) => p.id == 'Square');
    expect(updatedSquare.isUsersItem, isTrue);
  });

  test('onPanEnd outside zones rejects drop and keeps piece at start position', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final boardPiece = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final start = boardPiece.position;
    final panStartPoint = start + boardPiece.centerPoint;
    bloc!.add(PuzzleEvent.onPanStart(panStartPoint));
    await _drain();
    expect(bloc!.state.dragStartOffset, isNotNull);

    final outsidePosition = const Offset(-500, -500);
    final local = outsidePosition + bloc!.state.dragStartOffset!;
    bloc!.add(PuzzleEvent.onPanUpdate(local));
    await _drain();

    bloc!.add(const PuzzleEvent.onPanEnd(Offset.zero));
    await _drain();

    final updated = bloc!.state.pieces.firstWhere((final p) => p.id == boardPiece.id);
    expect(updated.position, start);
    expect(updated.placeZone, PlaceZone.board);
    expect(bloc!.state.moveHistory, isEmpty);
  });

  test('onPanEnd keeps existing firstMoveAt instead of resetting timer start', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));

    final boardPiece = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    bloc!.add(PuzzleEvent.selectPiece(boardPiece.id));
    await _drain();
    bloc!.add(const PuzzleEvent.rotateSelected());
    await _drain();

    final firstMoveAtBeforeDrop = bloc!.state.firstMoveAt;
    expect(firstMoveAtBeforeDrop, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 30));

    final refreshedPiece = bloc!.state.boardPieces.firstWhere((final p) => p.id == 'Square');
    final panStartPoint = refreshedPiece.position + refreshedPiece.centerPoint;
    bloc!.add(PuzzleEvent.onPanStart(panStartPoint));
    await _drain();
    expect(bloc!.state.dragStartOffset, isNotNull);

    final targetPosition = Offset(
      bloc!.state.gridConfig.origin.dx + bloc!.state.gridConfig.cellSize * 2,
      bloc!.state.gridConfig.origin.dy + bloc!.state.gridConfig.cellSize * 2,
    );
    final local = targetPosition + bloc!.state.dragStartOffset!;
    bloc!.add(PuzzleEvent.onPanUpdate(local));
    await _drain();
    bloc!.add(const PuzzleEvent.onPanEnd(Offset.zero));
    await _drain();

    expect(bloc!.state.firstMoveAt, firstMoveAtBeforeDrop);
  });

  test('restoreSession maps saved grid placements onto current wide layout', () async {
    final savedLayout = const LayoutService().buildInitialLayout(
      Offset.zero & const Size(1200, 800),
      maxCell: ScreenSpec.expandedMaxCell,
    );
    final savedGridPosition = savedLayout.gridConfig.cellTopLeft(Cell(2, 2));
    final savedPieces = savedLayout.pieces.map((final piece) {
      final restoredPiece = piece.id == 'Square'
          ? piece.copyWith(position: savedGridPosition, placeZone: PlaceZone.grid, isUsersItem: true)
          : piece;
      return PuzzlePieceSnapshot(
        id: restoredPiece.id,
        placeZone: restoredPiece.placeZone,
        position: Position(dx: restoredPiece.position.dx, dy: restoredPiece.position.dy),
        rotation: restoredPiece.rotation,
        isFlipped: restoredPiece.isFlipped,
        isUsersItem: restoredPiece.isUsersItem,
        isConfigItem: restoredPiece.isConfigItem,
      );
    }).toList();
    final startedAt = DateTime.now().millisecondsSinceEpoch - 1000;
    final session = PuzzleSessionData(
      id: 'saved-session',
      puzzleDate: DateTime(2026, 7, 20),
      configId: 'standard',
      difficulty: PuzzleSessionDifficulty.hard,
      status: PuzzleSessionStatus.unsolved,
      startedAt: startedAt,
      firstMoveAt: startedAt,
      lastResumedAt: startedAt,
      activeElapsedMs: 0,
      updatedAt: startedAt,
      completedAt: null,
      moveIndex: 1,
      moveHistoryVersion: 1,
      pieces: savedPieces,
      moveHistory: [
        MovePiece(
          'Square',
          from: MovePlacement(zone: PlaceZone.board, position: Position(dx: 0, dy: 0)),
          to: MovePlacement(position: Position(dx: 2, dy: 2)),
        ),
      ],
    );

    bloc!.add(const PuzzleEvent.setViewSize(Size(860, 800), maxCell: ScreenSpec.mediumMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));

    bloc!.add(PuzzleEvent.restoreSession(session));
    await _drain();

    final restoredSquare = bloc!.state.pieces.firstWhere((final piece) => piece.id == 'Square');
    expect(restoredSquare.placeZone, PlaceZone.grid);
    expect(restoredSquare.position, bloc!.state.gridConfig.cellTopLeft(Cell(2, 2)));
  });

  group('placement assist', () {
    PuzzleBloc? assisted;

    Future<PuzzleBloc> ready({required final bool preventOverlap}) async {
      final created = PuzzleBloc(
        settings: _FakeSettingsQuery(preventOverlap: preventOverlap, snapToGridOnTransform: true),
        solvePuzzleUseCase: SolvePuzzleUseCase(_FakeSolverService()),
        sessionRecorder: PuzzleHistoryUseCase(_FakePuzzleHistoryRepository()),
      );
      assisted = created;
      created.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      return created;
    }

    tearDown(() async {
      await assisted?.close();
      assisted = null;
    });

    test('drop over a taken spot lands on the last free spot of the drag', () async {
      final b = await ready(preventOverlap: true);
      await _dragOver(b, 'Square', [Cell(2, 2)]);

      b.add(PuzzleEvent.onPanStart(_pieceAnchor(b, 'P-Shape')));
      await _drain();
      final offset = b.state.dragStartOffset!;
      b.add(PuzzleEvent.onPanUpdate(b.state.gridConfig.cellTopLeft(Cell(2, 4)) + offset));
      await _drain();
      expect(b.state.previewCollision, isFalse);
      final pointer = b.state.gridConfig.cellTopLeft(Cell(3, 3)) + offset;
      b.add(PuzzleEvent.onPanUpdate(pointer));
      await _drain();
      expect(b.state.previewCollision, isTrue);
      b.add(PuzzleEvent.onPanEnd(pointer));
      await _drain();

      final placed = _piece(b, 'P-Shape');
      expect(placed.placeZone, PlaceZone.grid);
      expect(placed.position, b.state.gridConfig.cellTopLeft(Cell(2, 4)));
    });

    test('rotation moves the piece off the cells another piece covers, undo brings it back', () async {
      final b = await ready(preventOverlap: false);
      await _dragOver(b, 'Square', [Cell(2, 2)]);
      await _dragOver(b, 'P-Shape', [Cell(2, 2)]);
      final dropped = _piece(b, 'P-Shape');

      b.add(const PuzzleEvent.selectPiece('P-Shape'));
      await _drain();
      b.add(const PuzzleEvent.rotateSelected());
      await _drain();

      final grid = b.state.gridConfig;
      final rotatedCells = _piece(b, 'P-Shape').cells(grid.origin, grid.cellSize);
      final squareCells = _piece(b, 'Square').cells(grid.origin, grid.cellSize);
      expect(rotatedCells.intersection(squareCells), isEmpty);

      b.add(const PuzzleEvent.undo());
      await _drain();
      final restored = _piece(b, 'P-Shape');
      expect(restored.position, dropped.position);
      expect(restored.rotation, dropped.rotation);
    });
  });

  test('a board piece dropped outside grid and tray goes to the tray', () async {
    bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await _dragOver(bloc!, 'Square', [Cell(2, 2)]);
    expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);

    bloc!.add(PuzzleEvent.onPanStart(_pieceAnchor(bloc!, 'Square')));
    await _drain();
    final local = const Offset(-500, -500) + bloc!.state.dragStartOffset!;
    bloc!.add(PuzzleEvent.onPanUpdate(local));
    await _drain();
    bloc!.add(PuzzleEvent.onPanEnd(local));
    await _drain();

    expect(_piece(bloc!, 'Square').placeZone, PlaceZone.board);
    final move = bloc!.state.moveHistory.last as MovePiece;
    expect(move.from.zone, PlaceZone.grid);
    expect(move.to.zone, PlaceZone.board);
  });

  group('piece selection gestures', () {
    const emptySpot = Offset(2, 2);

    Future<void> ready() async {
      bloc!.add(const PuzzleEvent.setViewSize(Size(1200, 800), maxCell: ScreenSpec.expandedMaxCell));
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }

    test('first tap selects without rotating, second tap rotates', () async {
      await ready();
      final rotation = _piece(bloc!, 'Square').rotation;

      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      expect(bloc!.state.selectedPieceId, 'Square');
      expect(_piece(bloc!, 'Square').rotation, rotation);
      expect(bloc!.state.moveHistory, isEmpty);

      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      expect(bloc!.state.selectedPieceId, 'Square');
      expect(_piece(bloc!, 'Square').rotation, isNot(rotation));
      expect(bloc!.state.moveHistory.single, isA<RotatePiece>());
    });

    test('double tap on an unselected piece only selects it', () async {
      await ready();

      await _doubleTap(bloc!, _pieceAnchor(bloc!, 'Square'));

      expect(bloc!.state.selectedPieceId, 'Square');
      expect(_piece(bloc!, 'Square').isFlipped, isFalse);
      expect(bloc!.state.moveHistory, isEmpty);
    });

    test('double tap on the selected piece flips it', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));

      await _doubleTap(bloc!, _pieceAnchor(bloc!, 'Square'));

      expect(_piece(bloc!, 'Square').isFlipped, isTrue);
      expect(bloc!.state.moveHistory.single, isA<FlipPiece>());
      expect(bloc!.state.selectedPieceId, 'Square');
    });

    test('a late tap event of the double tap that flipped a piece changes nothing', () async {
      await ready();
      final anchor = _pieceAnchor(bloc!, 'Square');
      await _tap(bloc!, anchor);
      await _doubleTap(bloc!, anchor);
      final flipped = _piece(bloc!, 'Square');

      await _tap(bloc!, anchor);

      expect(bloc!.state.selectedPieceId, 'Square');
      expect(_piece(bloc!, 'Square').rotation, flipped.rotation);
      expect(bloc!.state.moveHistory.single, isA<FlipPiece>());
    });

    test('tap on another piece moves the selection without rotating', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      final rotation = _piece(bloc!, 'L-Shape').rotation;

      await _tap(bloc!, _pieceAnchor(bloc!, 'L-Shape'));

      expect(bloc!.state.selectedPieceId, 'L-Shape');
      expect(_piece(bloc!, 'L-Shape').rotation, rotation);
    });

    test('tap on empty space deselects', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));

      await _tap(bloc!, emptySpot);

      expect(bloc!.state.selectedPieceId, isNull);
    });

    test('double tap on empty space deselects', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));

      await _doubleTap(bloc!, emptySpot);

      expect(bloc!.state.selectedPieceId, isNull);
    });

    test('tap on empty space after a double tap does not rotate the selected piece', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      await _doubleTap(bloc!, _pieceAnchor(bloc!, 'Square'));
      final rotation = _piece(bloc!, 'Square').rotation;

      await _tap(bloc!, emptySpot);

      expect(_piece(bloc!, 'Square').rotation, rotation);
      expect(bloc!.state.moveHistory.whereType<RotatePiece>(), isEmpty);
      expect(bloc!.state.selectedPieceId, isNull);
    });

    test('a piece dragged within the tray is not selected', () async {
      await ready();
      final anchor = _pieceAnchor(bloc!, 'Square');

      bloc!.add(PuzzleEvent.onPanStart(anchor));
      await _drain();
      bloc!.add(PuzzleEvent.onPanUpdate(anchor + const Offset(4, 4)));
      await _drain();
      bloc!.add(PuzzleEvent.onPanEnd(anchor + const Offset(4, 4)));
      await _drain();

      expect(bloc!.state.selectedPieceId, isNull);
      expect(bloc!.state.pointerPiece, isNull);
    });

    test('rotateSelected and flipSelected transform the selected piece', () async {
      await ready();
      bloc!.add(const PuzzleEvent.selectPiece('Square'));
      await _drain();
      final rotation = _piece(bloc!, 'Square').rotation;

      bloc!.add(const PuzzleEvent.rotateSelected());
      await _drain();
      bloc!.add(const PuzzleEvent.flipSelected());
      await _drain();

      expect(_piece(bloc!, 'Square').rotation, isNot(rotation));
      expect(_piece(bloc!, 'Square').isFlipped, isTrue);
      expect(bloc!.state.moveHistory, hasLength(2));
    });

    for (final (name, event) in [
      ('rotate', const PuzzleEvent.rotateSelected()),
      ('flip', const PuzzleEvent.flipSelected()),
    ]) {
      test('$name after undo replaces the undone moves', () async {
        await ready();
        bloc!.add(const PuzzleEvent.selectPiece('Square'));
        await _drain();
        bloc!.add(const PuzzleEvent.rotateSelected());
        await _drain();
        bloc!.add(const PuzzleEvent.rotateSelected());
        await _drain();
        bloc!.add(const PuzzleEvent.undo());
        await _drain();
        bloc!.add(const PuzzleEvent.undo());
        await _drain();
        bloc!.add(const PuzzleEvent.selectPiece('Square'));
        await _drain();

        bloc!.add(event);
        await _drain();

        expect(bloc!.state.moveHistory, hasLength(1));
        expect(bloc!.state.moveIndex, 1);
        expect(bloc!.state.isRedoEnabled, isFalse);
      });
    }

    test('rotate and flip in the tray keep the piece inside the tray, undo restores it', () async {
      await ready();
      final tray = bloc!.state.boardConfig.getBounds.inflate(0.01);
      bool insideTray(final PuzzlePieceUI piece) {
        final bounds = piece.getTransformedPath().getBounds();
        return tray.contains(bounds.topLeft) && tray.contains(bounds.bottomRight);
      }

      final start = _piece(bloc!, 'P-Shape');
      bloc!.add(const PuzzleEvent.selectPiece('P-Shape'));
      await _drain();
      for (var i = 0; i < 4; i++) {
        bloc!.add(const PuzzleEvent.rotateSelected());
        await _drain();
        expect(insideTray(_piece(bloc!, 'P-Shape')), isTrue, reason: 'after rotation ${i + 1}');
        bloc!.add(const PuzzleEvent.flipSelected());
        await _drain();
        expect(insideTray(_piece(bloc!, 'P-Shape')), isTrue, reason: 'after flip ${i + 1}');
      }

      for (var i = 0; i < 8; i++) {
        bloc!.add(const PuzzleEvent.undo());
        await _drain();
      }
      final restored = _piece(bloc!, 'P-Shape');
      expect(restored.position.dx, closeTo(start.position.dx, 1e-6));
      expect(restored.position.dy, closeTo(start.position.dy, 1e-6));
      expect(restored.isFlipped, start.isFlipped);
    });

    test('undo and redo keep a piece on the board selected', () async {
      await ready();
      final grid = bloc!.state.gridConfig;
      bloc!.add(PuzzleEvent.onPanStart(_pieceAnchor(bloc!, 'Square')));
      await _drain();
      final target = grid.cellTopLeft(Cell(2, 2)) + bloc!.state.dragStartOffset!;
      bloc!.add(PuzzleEvent.onPanUpdate(target));
      await _drain();
      bloc!.add(PuzzleEvent.onPanEnd(target));
      await _drain();
      expect(_piece(bloc!, 'Square').placeZone, PlaceZone.grid);
      expect(bloc!.state.selectedPieceId, 'Square');

      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      expect(bloc!.state.moveHistory.last, isA<RotatePiece>());

      bloc!.add(const PuzzleEvent.undo());
      await _drain();
      expect(bloc!.state.selectedPieceId, 'Square');

      bloc!.add(const PuzzleEvent.redo());
      await _drain();
      expect(bloc!.state.selectedPieceId, 'Square');
    });

    test('undo and redo clear the selection when the piece ends in the tray', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      await _tap(bloc!, _pieceAnchor(bloc!, 'Square'));
      await _tap(bloc!, _pieceAnchor(bloc!, 'L-Shape'));
      expect(bloc!.state.selectedPieceId, 'L-Shape');

      bloc!.add(const PuzzleEvent.undo());
      await _drain();
      expect(bloc!.state.selectedPieceId, isNull);

      await _tap(bloc!, _pieceAnchor(bloc!, 'L-Shape'));
      bloc!.add(const PuzzleEvent.redo());
      await _drain();
      expect(bloc!.state.selectedPieceId, isNull);
    });

    test('selected tray piece is shown at board size inside the tray area', () async {
      await ready();
      bloc!.add(const PuzzleEvent.selectPiece('L-Shape'));
      await _drain();

      final state = bloc!.state;
      final shown = state.shown(_piece(bloc!, 'L-Shape'));
      final bounds = shown.getTransformedPath().getBounds();
      final area = state.trayArea.inflate(0.01);
      expect(shown.scale, 1.0);
      expect(area.contains(bounds.topLeft) && area.contains(bounds.bottomRight), isTrue);
      expect(bounds.overlaps(state.gridConfig.getBounds), isFalse);
      expect(_piece(bloc!, 'L-Shape').isLifted, isFalse, reason: 'the model piece stays in the tray');
    });

    test('the enlarged tray piece is hit where it is shown', () async {
      await ready();
      await _tap(bloc!, _pieceAnchor(bloc!, 'L-Shape'));
      final rotation = _piece(bloc!, 'L-Shape').rotation;
      final cell = bloc!.state.gridConfig.cellSize;
      final corner = bloc!.state.shown(_piece(bloc!, 'L-Shape')).transformLocalPoint(Offset(3.7 * cell, 1.7 * cell));

      await _tap(bloc!, corner);

      expect(bloc!.state.selectedPieceId, 'L-Shape');
      expect(_piece(bloc!, 'L-Shape').rotation, isNot(rotation));
    });

    test('a rejected drag of the enlarged tray piece returns it to its tray place', () async {
      await ready();
      final start = _piece(bloc!, 'L-Shape').position;
      await _tap(bloc!, _pieceAnchor(bloc!, 'L-Shape'));
      final cell = bloc!.state.gridConfig.cellSize;
      final grab = bloc!.state.shown(_piece(bloc!, 'L-Shape')).transformLocalPoint(Offset(cell / 2, cell / 2));

      bloc!.add(PuzzleEvent.onPanStart(grab));
      await _drain();
      bloc!.add(const PuzzleEvent.onPanUpdate(Offset(-500, -500)));
      await _drain();
      bloc!.add(const PuzzleEvent.onPanEnd(Offset(-500, -500)));
      await _drain();

      final piece = _piece(bloc!, 'L-Shape');
      expect(piece.position, start);
      expect(piece.isLifted, isFalse);
      expect(piece.placeZone, PlaceZone.board);
      expect(bloc!.state.selectedPieceId, isNull);
    });

    test('deselectPiece clears the selection', () async {
      await ready();
      bloc!.add(const PuzzleEvent.selectPiece('Square'));
      await _drain();

      bloc!.add(const PuzzleEvent.deselectPiece());
      await _drain();

      expect(bloc!.state.selectedPieceId, isNull);
    });
  });
}
