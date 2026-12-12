part of 'puzzle_bloc.dart';

@freezed
sealed class PuzzleEvent with _$PuzzleEvent {
  const factory PuzzleEvent.started() = _Started;

  /// [contentInsets] is the part of the view taken by the header, status line and toolbar.
  const factory PuzzleEvent.setViewSize(
    final Size viewSize, {
    required final double maxCell,
    @Default(PuzzlePieceUI.defaultTrayScale) final double trayScale,
    @Default(EdgeInsets.zero) final EdgeInsets contentInsets,
    @Default(0) final double trayTopInset,

    /// Width the tray leaves free at its start for chrome beside it.
    @Default(0) final double trayStartInset,

    /// In portrait, how far from its start the board may begin at least.
    @Default(0) final double boardStartInset,

    final bool? isLandscape,
  }) = _SetViewSize;

  const factory PuzzleEvent.reset() = _Reset;

  const factory PuzzleEvent.onTapDown(final Offset localPosition) = _OnTapDown;

  const factory PuzzleEvent.onTapUp(final Offset localPosition) = _OnTapUp;

  const factory PuzzleEvent.selectPiece(final String pieceId) = _SelectPiece;

  const factory PuzzleEvent.deselectPiece() = _DeselectPiece;

  const factory PuzzleEvent.rotateSelected() = _RotateSelected;

  const factory PuzzleEvent.flipSelected() = _FlipSelected;

  const factory PuzzleEvent.onPanStart(final Offset localPosition) = _OnPanStart;

  const factory PuzzleEvent.onPanUpdate(final Offset localPosition) = _OnPanUpdate;

  const factory PuzzleEvent.onPanEnd(final Offset localPosition) = _OnPanEnd;

  const factory PuzzleEvent.onDoubleTapDown(final Offset localPosition) = _OnDoubleTapDown;

  const factory PuzzleEvent.clearDrawnGroup() = _ClearDrawnGroup;

  const factory PuzzleEvent.solve({required final bool showResult}) = _Solve;

  const factory PuzzleEvent.setSolvingResults(final Iterable<Map<String, PlacementParams>> solutions) =
      _SetSolvingResults;

  const factory PuzzleEvent.showSolution(final int index) = _ShowSolution;

  const factory PuzzleEvent.configure({
    @Default(false) final bool toInitial,
    @Default(<PuzzlePieceUI>[]) final Iterable<PuzzlePieceUI> configurationPieces,
  }) = _Configure;

  const factory PuzzleEvent.undo() = _Undo;

  const factory PuzzleEvent.redo() = _Redo;

  const factory PuzzleEvent.showHint() = _ShowHint;

  const factory PuzzleEvent.setTimer({required final bool running}) = _SetTimer;

  const factory PuzzleEvent.restoreSession(final PuzzleSessionData session) = _RestoreSession;

  const factory PuzzleEvent.setPuzzleDate(final DateTime date) = _SetPuzzleDate;

  const factory PuzzleEvent.markSolvedDialogShown() = _MarkSolvedDialogShown;

  const factory PuzzleEvent.applyLayout(final List<PlacementParams> placements) = _ApplyLayout;

  /// Handled only by a bloc in [PuzzleMode.race].
  const factory PuzzleEvent.startRace({
    required final DateTime date,
    @Default(<PlacementParams>[]) final List<PlacementParams> placements,
  }) = _StartRace;

  const factory PuzzleEvent.startLayoutEdit({final String? layoutId, final String? name}) = _StartLayoutEdit;

  const factory PuzzleEvent.resetLayoutEdit() = _ResetLayoutEdit;

  const factory PuzzleEvent.cancelLayoutEdit() = _CancelLayoutEdit;
}
