import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:caesar_puzzle/application/contracts/race_room_repository.dart';
import 'package:caesar_puzzle/application/race/race_board.dart';
import 'package:caesar_puzzle/application/race/race_puzzle.dart';
import 'package:caesar_puzzle/application/race/race_room.dart';
import 'package:caesar_puzzle/core/models/placement.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'race_room_cubit.freezed.dart';

enum RaceRoomPhase { entering, open, closed, failed }

@freezed
abstract class RaceRoomState with _$RaceRoomState {
  const factory RaceRoomState({
    required final RaceRoomPhase phase,
    final String? code,
    final RaceRoom? room,

    /// Why entering failed, or why the last action in the room did.
    final RaceRoomFailure? failure,
    @Default(false) final bool isBusy,
  }) = _RaceRoomState;
}

class RaceRoomCubit extends Cubit<RaceRoomState> {
  RaceRoomCubit(this._repository, {this.finishRetryDelay = const Duration(seconds: 2)})
    : super(const RaceRoomState(phase: RaceRoomPhase.entering));

  static const int _finishAttempts = 5;
  static const Duration _progressInterval = Duration(seconds: 1);

  final Duration finishRetryDelay;

  /// Covers the five start lights and the random pause after them.
  static const Duration startDelay = Duration(seconds: 8);

  final RaceRoomRepository _repository;
  StreamSubscription<RaceRoom?>? _subscription;
  bool _hasLeft = false;
  bool _isFinishing = false;
  bool _isBoardPublished = false;
  Timer? _progressTimer;
  int? _sentPlaced;
  int? _pendingPlaced;
  int? _checkedStartAt;

  String? get uid => _repository.uid;

  DateTime serverNow() => _repository.serverNow();

  Future<void> enter({required final RaceProfile profile, final String? code}) async {
    try {
      final String entered;
      if (code == null) {
        entered = await _repository.create(profile);
      } else {
        await _repository.join(code, profile);
        entered = code;
      }
      if (isClosed || _hasLeft) {
        unawaited(_leaveQuietly(entered));
        return;
      }
      emit(state.copyWith(code: entered));
      _subscription = _repository.watchRoom(entered).listen(_onRoom, onError: _onError);
    } on RaceRoomException catch (e) {
      if (!isClosed) {
        emit(state.copyWith(phase: RaceRoomPhase.failed, failure: e.failure));
      }
    }
  }

  Future<void> setReady({required final bool ready}) =>
      _run((final code, final room) => _repository.setReady(code, ready: ready, round: room.round));

  Future<void> start() => _run((final code, final room) async {
    if (room.hostUid != uid || !room.canStart) {
      return;
    }
    final startAt = _repository.serverNow().add(startDelay);
    final date = RacePuzzle.dateFor(room.seed, startAt);
    await _repository.start(
      code,
      puzzle: RaceRoomPuzzle(month: date.month, day: date.day),
      startAt: startAt,
    );
  });

  /// Tells the others how many pieces are on the board, at most once a second.
  void reportProgress(final int placed) {
    // A room deleted by the server cleanup (or a place lost) takes no more progress: no timer is restarted.
    if (!_isInOpenRoom) {
      return;
    }
    _pendingPlaced = placed;
    if (_progressTimer == null) {
      _sendProgress();
      _progressTimer = Timer.periodic(_progressInterval, (_) => _sendProgress());
    }
  }

  /// Records the solve; the time is taken from the server clock, so a failed attempt is retried with a new one.
  Future<void> finish() async {
    final code = state.code;
    final startAt = state.room?.startAt;
    if (code == null || startAt == null || _isFinishing) {
      return;
    }
    _isFinishing = true;
    final round = state.room?.round;
    for (var attempt = 0; attempt < _finishAttempts && _isStillRound(round); attempt++) {
      try {
        await _repository.finish(code, durationMs: serverNow().millisecondsSinceEpoch - startAt);
        return;
      } on RaceRoomException {
        await Future<void>.delayed(finishRetryDelay);
      }
    }
    _isFinishing = false;
  }

  Future<void> giveUp() async {
    final code = state.code;
    if (code == null) {
      return;
    }
    try {
      await _repository.giveUp(code);
    } on RaceRoomException {
      // The board is closed here anyway; the others see the player offline once they leave.
    }
  }

  Future<void> publishBoard(final Iterable<PlacementParams> pieces) async {
    final code = state.code;
    if (code == null || _isBoardPublished) {
      return;
    }
    _isBoardPublished = true;
    final board = RaceBoard(pieces);
    final round = state.room?.round;
    for (var attempt = 0; attempt < _finishAttempts && _isStillRound(round); attempt++) {
      try {
        await _repository.publishBoard(code, board);
        return;
      } on RaceRoomException {
        await Future<void>.delayed(finishRetryDelay);
      }
    }
  }

  bool get _isInOpenRoom =>
      !_hasLeft && !isClosed && state.phase == RaceRoomPhase.open && state.room?.player(uid ?? '') != null;

  // A retry that outlives Race again would write the last round's result into the new one.
  bool _isStillRound(final int? round) =>
      !_hasLeft &&
      !isClosed &&
      state.phase == RaceRoomPhase.open &&
      state.room != null &&
      state.room?.round == round &&
      state.room?.status != RaceRoomStatus.lobby;

  Future<void> rematch() => _run((final code, final room) => _repository.rematch(code, round: room.round + 1));

  Future<void> leave() async {
    if (_hasLeft) {
      return;
    }
    _hasLeft = true;
    _progressTimer?.cancel();
    await _subscription?.cancel();
    final code = state.code;
    if (code != null) {
      await _leaveQuietly(code);
    }
  }

  @override
  Future<void> close() async {
    unawaited(leave());
    return super.close();
  }

  void _onRoom(final RaceRoom? room) {
    if (_hasLeft) {
      return;
    }
    if (room?.status == RaceRoomStatus.lobby) {
      _isFinishing = false;
      _isBoardPublished = false;
      _progressTimer?.cancel();
      _progressTimer = null;
      _sentPlaced = null;
      _pendingPlaced = null;
    }
    if (room == null || room.player(uid ?? '') == null) {
      _progressTimer?.cancel();
      _progressTimer = null;
      _pendingPlaced = null;
    }
    final wasHost = state.room?.hostUid == uid;
    if (room == null && !wasHost) {
      emit(RaceRoomState(phase: RaceRoomPhase.closed, code: state.code));
    } else if (room == null || room.player(uid ?? '') == null) {
      // A lost connection closes the host's lobby and frees a guest's place.
      emit(RaceRoomState(phase: RaceRoomPhase.failed, code: state.code, failure: RaceRoomFailure.offline));
    } else if (!_drawsSameDate(room)) {
      emit(RaceRoomState(phase: RaceRoomPhase.failed, code: state.code, failure: RaceRoomFailure.date));
      unawaited(leave());
    } else {
      emit(state.copyWith(phase: RaceRoomPhase.open, room: room, failure: null));
    }
  }

  void _onError(final Object error) {
    if (_hasLeft) {
      return;
    }
    emit(
      RaceRoomState(
        phase: RaceRoomPhase.failed,
        code: state.code,
        failure: error is RaceRoomException ? error.failure : RaceRoomFailure.unknown,
      ),
    );
  }

  Future<void> _run(final Future<void> Function(String code, RaceRoom room) action) async {
    final code = state.code;
    final room = state.room;
    if (code == null || room == null || state.isBusy) {
      return;
    }
    emit(state.copyWith(isBusy: true, failure: null));
    RaceRoomFailure? failure;
    try {
      await action(code, room);
    } on RaceRoomException catch (e) {
      failure = e.failure;
    }
    if (!isClosed && !_hasLeft && state.phase == RaceRoomPhase.open) {
      emit(state.copyWith(isBusy: false, failure: failure));
    }
  }

  // Every client draws the date itself, so that nobody plays a different puzzle without knowing it.
  bool _drawsSameDate(final RaceRoom room) {
    final startAt = room.startAt;
    final puzzle = room.puzzle;
    if (room.status != RaceRoomStatus.playing || startAt == null || puzzle == null || startAt == _checkedStartAt) {
      return true;
    }
    final date = RacePuzzle.dateFor(room.seed, DateTime.fromMillisecondsSinceEpoch(startAt, isUtc: true));
    if (date.month != puzzle.month || date.day != puzzle.day) {
      return false;
    }
    _checkedStartAt = startAt;
    return true;
  }

  void _sendProgress() {
    final code = state.code;
    final placed = _pendingPlaced;
    if (code == null || placed == null || placed == _sentPlaced || !_isInOpenRoom) {
      return;
    }
    _sentPlaced = placed;
    unawaited(
      _repository.reportProgress(code, placed).catchError((final Object _) {
        _sentPlaced = null;
      }),
    );
  }

  Future<void> _leaveQuietly(final String code) async {
    try {
      await _repository.leave(code);
    } on RaceRoomException {
      // The server cleanup job removes abandoned rooms; there is no client-side expiry timer.
    }
  }
}
