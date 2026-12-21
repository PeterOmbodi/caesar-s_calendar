import 'dart:async';

import 'package:caesar_puzzle/application/contracts/board_layout_repository.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_data.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/application/solve_puzzle_use_case.dart';
import 'package:caesar_puzzle/core/services/timer_service.dart';
import 'package:caesar_puzzle/domain/services/calendar_cells.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/injection.dart';
import 'package:caesar_puzzle/presentation/layout/game_layout_plan.dart';
import 'package:caesar_puzzle/presentation/layout/screen_spec.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/launch_greeting.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/layouts/board_layouts_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/puzzle_haptics.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/puzzle_settings_panel_controller.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/puzzle_sounds.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/race_intro.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/start_card.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/widgets/confetti_view.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/widgets/puzzle_header.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/widgets/puzzle_toolbar.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/widgets/puzzle_view.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_lobby_screen.dart';
import 'package:caesar_puzzle/presentation/pages/race/room_links.dart';
import 'package:caesar_puzzle/presentation/pages/settings/bloc/settings_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/cubit_settings_query.dart';
import 'package:caesar_puzzle/presentation/pages/settings/settings_view.dart';
import 'package:caesar_puzzle/presentation/pages/settings/solution_indicator_difficulty_x.dart';
import 'package:caesar_puzzle/presentation/theme/colors.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_entity_extension.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_grid_extension.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_piece_extension.dart';
import 'package:caesar_puzzle/presentation/utils/puzzle_session_difficulty_x.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:caesar_puzzle/presentation/widgets/coach_mark.dart';
import 'package:caesar_puzzle/presentation/widgets/game_background.dart';
import 'package:caesar_puzzle/presentation/widgets/max_width.dart';
import 'package:caesar_puzzle/presentation/widgets/measure_size.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'bloc/puzzle_bloc.dart';

class PuzzleScreen extends StatefulWidget {
  const PuzzleScreen({super.key});

  static const sidePanelWidth = 340.0;
  static const maxGameWidth = 1600.0;

  @override
  State<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends State<PuzzleScreen> {
  // Header and toolbar have fixed slots; larger text would not fit them.
  static const double _maxChromeTextScale = 1.3;
  static const int _introVersion = 3;

  late final PuzzleBloc _puzzleBloc;
  late final BoardLayoutsCubit _layoutsCubit;
  late final StreamSubscription<PuzzleState> _feedbackSubscription;
  late final StreamSubscription<String> _roomLinkSubscription;
  final _roomLinks = RoomLinks();
  final _lobbyLinkCodes = StreamController<String>.broadcast();
  PuzzleSettingsPanelController _settingsPanelController = const PuzzleSettingsPanelController();
  final _boardKey = GlobalKey();
  final _raceButtonKey = GlobalKey();
  final _sounds = PuzzleSounds();
  var _isInitialized = false;
  var _isStartCardOpen = false;
  var _isPieceTipRequested = false;
  late final LaunchGreeting _greeting;
  var _isRacing = false;
  double _headerHeight = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isInitialized) {
      return;
    }

    _puzzleBloc = PuzzleBloc(
      settings: CubitSettingsQuery(context.read<SettingsCubit>()),
      solvePuzzleUseCase: getIt<SolvePuzzleUseCase>(),
      sessionRecorder: getIt<PuzzleHistoryUseCase>(),
    );
    _layoutsCubit = BoardLayoutsCubit(getIt<BoardLayoutRepository>());
    final settings = context.read<SettingsCubit>();
    if (settings.state.sounds) {
      unawaited(_sounds.warmUp());
    }
    var previous = _puzzleBloc.state;
    _feedbackSubscription = _puzzleBloc.stream.listen((final next) {
      final haptic = hapticFor(previous, next);
      previous = next;
      if (haptic == null) {
        return;
      }
      if (settings.state.haptics) {
        playHaptic(haptic);
      }
      if (settings.state.sounds) {
        _sounds.playClick();
      }
    });
    var isFirstRun = false;
    _greeting = LaunchGreeting(
      showStartCard: () async {
        isFirstRun = settings.state.completedOnboardingVersion == 0;
        if (isFirstRun) {
          await RaceIntro.markNewPlayer();
        }
        await _maybeShowStartCard();
      },
      initialLinkCode: _roomLinks.initialCode,
      openLobby: (final code) => _openRace(code: code),
      showRaceIntro: () => _showRaceIntro(isFirstRun: isFirstRun),
      isActive: () => mounted,
    );
    _roomLinkSubscription = _roomLinks.codes.listen(_onRoomLink);
    _isInitialized = true;
  }

  @override
  void dispose() {
    if (_isInitialized) {
      _puzzleBloc.close();
      _feedbackSubscription.cancel();
      _roomLinkSubscription.cancel();
      _layoutsCubit.close();
    }
    unawaited(_lobbyLinkCodes.close());
    unawaited(_sounds.dispose());
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final settingsDocked = ScreenSpec.of(context).settingsDocked;
    _syncSettingsPanelWithWidth(settingsDocked);
    final gameplayInsets = _settingsPanelController.gameplayInsets(
      isWideScreen: settingsDocked,
      sidePanelWidth: PuzzleScreen.sidePanelWidth,
    );
    return MultiBlocProvider(
      providers: [
        BlocProvider<PuzzleBloc>.value(value: _puzzleBloc),
        BlocProvider<BoardLayoutsCubit>.value(value: _layoutsCubit),
      ],
      child: Scaffold(
        body: _GameBackground(
          child: SafeArea(
            child: MultiBlocListener(
              listeners: [
                BlocListener<PuzzleBloc, PuzzleState>(
                  listenWhen: (final ps, final cs) =>
                      ps.status == GameStatus.initializing && cs.status != GameStatus.initializing,
                  listener: (final context, final state) => unawaited(_greeting.run()),
                ),
                BlocListener<PuzzleBloc, PuzzleState>(
                  listenWhen: (final ps, final cs) =>
                      !_isPieceTipRequested &&
                      cs.selectedPieceId != null &&
                      !cs.isDragging &&
                      !cs.isEditingLayout &&
                      (ps.selectedPieceId != cs.selectedPieceId || ps.isDragging),
                  listener: (final context, final state) => _showPieceTip(),
                ),
                BlocListener<SettingsCubit, SettingsState>(
                  listenWhen: (final previous, final current) =>
                      previous.solutionIndicator != current.solutionIndicator,
                  listener: (final context, final state) {
                    context.read<PuzzleBloc>().markCurrentSessionDifficulty(state.solutionIndicator.sessionDifficulty);
                  },
                ),
                BlocListener<PuzzleBloc, PuzzleState>(
                  listenWhen: (final ps, final cs) =>
                      !cs.isRestoredSolvedSession &&
                      !cs.hasShownSolvedDialog &&
                      ps.status == GameStatus.playing &&
                      cs.status == GameStatus.solvedByUser,
                  listener: (final context, final state) {
                    context.read<PuzzleBloc>().add(const PuzzleEvent.markSolvedDialogShown());
                    _showSolvedDialog(context, state);
                  },
                ),
              ],
              child: LayoutBuilder(
                builder: (final context, final constraints) {
                  final gameSize = Size(
                    constraints.maxWidth - gameplayInsets.left - gameplayInsets.right,
                    constraints.maxHeight,
                  );
                  final plan = GameLayoutPlan.of(
                    context,
                    gameSize,
                    headerHeight: _headerHeight,
                  );
                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        left: gameplayInsets.left,
                        top: 0,
                        right: gameplayInsets.right,
                        bottom: 0,
                        child: PuzzleView(key: _boardKey, plan: plan),
                      ),
                      BlocSelector<PuzzleBloc, PuzzleState, Rect>(
                        selector: (final state) => state.boardConfig.getBounds,
                        builder: (final context, final tray) {
                          final spec = ScreenSpec.of(context);
                          final beside = plan.isHeaderBesideBoard;
                          final reserved = plan.reserved;
                          // No animation on phones: a squeezed header wraps and reports a huge height.
                          return AnimatedPositioned(
                            duration: spec.window == WindowClass.compact
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            left:
                                gameplayInsets.left +
                                (beside
                                    ? GameLayoutPlan.headerLeft(
                                        tray,
                                        gameSize.width - reserved.right,
                                      )
                                    : 0),
                            top: 0,
                            right: gameplayInsets.right + (beside ? reserved.right : 0),
                            child: MeasureSize(
                              onChange: (final size) {
                                if (mounted && size.height != _headerHeight) {
                                  setState(() => _headerHeight = size.height);
                                }
                              },
                              child: Builder(
                                builder: (final headerContext) => MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: _maxChromeTextScale,
                                  child: PuzzleHeader(
                                    raceButtonKey: _raceButtonKey,
                                    onRacePressed: () {
                                      if (!_puzzleBloc.state.isEditingLayout) {
                                        unawaited(_openRace());
                                      }
                                    },
                                    onSettingsPressed: () => _openSettings(headerContext, settingsDocked),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      Align(
                        alignment: Alignment.topCenter,
                        child: BlocBuilder<PuzzleBloc, PuzzleState>(
                          buildWhen: (final ps, final cs) =>
                              !cs.isRestoredSolvedSession &&
                              (ps.status == GameStatus.playing && cs.status == GameStatus.solvedByUser ||
                                  ps.status == GameStatus.solvedByUser && ps.status != cs.status),
                          builder: (final BuildContext context, final PuzzleState state) =>
                              !state.isRestoredSolvedSession &&
                                  state.status == GameStatus.solvedByUser &&
                                  !MediaQuery.disableAnimationsOf(context)
                              ? const ConfettiView()
                              : SizedBox.shrink(),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        left: gameplayInsets.left,
                        top: plan.railTopInset,
                        right: gameplayInsets.right,
                        bottom: 0,
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: _maxChromeTextScale,
                          child: const PuzzleToolbar(),
                        ),
                      ),
                      if (settingsDocked)
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          right: _settingsPanelController.isInlinePanelVisible ? 0 : -PuzzleScreen.sidePanelWidth,
                          top: 0,
                          bottom: 0,
                          child: const SizedBox(width: PuzzleScreen.sidePanelWidth, child: SettingsPanel()),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
        endDrawer: settingsDocked ? null : const SizedBox(width: PuzzleScreen.sidePanelWidth, child: SettingsPanel()),
      ),
    );
  }

  void _syncSettingsPanelWithWidth(final bool isWideScreen) {
    final next = _settingsPanelController.forScreenWidth(isWideScreen: isWideScreen);
    if (next == _settingsPanelController) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((final _) {
      if (mounted) {
        setState(() => _settingsPanelController = next);
      }
    });
  }

  void _openSettings(final BuildContext context, final bool isWideScreen) {
    if (!isWideScreen) {
      Scaffold.of(context).openEndDrawer();
      return;
    }
    setState(() {
      _settingsPanelController = _settingsPanelController.toggle(isWideScreen: true);
    });
  }

  Future<void> _showSolvedDialog(final BuildContext context, final PuzzleState state) async {
    final spentSeconds = getIt<TimerService>().totalElapsedSeconds(
      startedAt: state.firstMoveAt,
      lastResumedAt: state.lastResumedAt,
      activeElapsedMs: state.activeElapsedMs,
      isPaused: state.isPaused,
    );
    final difficulty = context.read<PuzzleBloc>().currentSessionDifficulty;
    final configLabel = _configLabel(context, state);
    final configColor = state.isCustomConfig ? AppColors.current.customConfigAccent : null;
    final secondsText = '${spentSeconds % 60}'.padLeft(2, '0');
    final minutesText = '${spentSeconds ~/ 60}'.padLeft(2, '0');
    final spentTime = '$minutesText:$secondsText';
    final usedHints = state.gridPieces.where((final e) => !e.isUsersItem).length;
    await showAdaptiveDialog(
      context: context,
      builder: (final context) => AlertDialog.adaptive(
        title: Text(S.of(context).solvedAlertTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(S.current.solvedAlertSubTitle),
            Text('${S.current.solvedAlertLevelLabel}: ${difficulty.stars} ${difficulty.label}'),
            Text(
              '${S.current.solvedAlertConfigLabel}:  $configLabel',
              style: state.isCustomConfig ? TextStyle(color: configColor, fontWeight: FontWeight.w600) : null,
            ),
            Text('${S.current.timeSpent}: $spentTime'),
            Text('${S.current.hintUsed}: $usedHints'),
          ],
        ),
        actions: [AdaptiveDialogAction(onPressed: () => Navigator.of(context).pop(), child: Text(S.of(context).ok))],
      ),
    );
  }

  String _configLabel(final BuildContext context, final PuzzleState state) =>
      state.isCustomConfig ? S.of(context).historyConfigCustom : S.of(context).historyConfigStandard;

  RenderBox? get _boardBox => _boardKey.currentContext?.findRenderObject() as RenderBox?;

  Future<void> _openRace({final String? code}) async {
    if (_isRacing) {
      return;
    }
    _isRacing = true;
    // The daily game's clock must not run while its player is racing.
    _puzzleBloc.suspendTimer();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RaceLobbyScreen(initialCode: code, linkCodes: _lobbyLinkCodes.stream),
      ),
    );
    _puzzleBloc.resumeTimer();
    _isRacing = false;
  }

  // Until the greeting has looked at links it keeps the code; then a link opens the lobby, or goes to the open one.
  void _onRoomLink(final String code) {
    if (!mounted || _greeting.holdEarlyLink(code)) {
      return;
    }
    if (_isRacing) {
      _lobbyLinkCodes.add(code);
    } else {
      unawaited(_openRace(code: code));
    }
  }

  Future<void> _showRaceIntro({required final bool isFirstRun}) async {
    // The header may have just been rebuilt for the level picked on the first-run card.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _isRacing) {
      return;
    }
    await RaceIntro.show(context: context, anchorKey: _raceButtonKey, isFirstRun: isFirstRun);
  }

  Future<void> _maybeShowStartCard() async {
    final settings = context.read<SettingsCubit>();
    if (_isStartCardOpen || settings.state.completedOnboardingVersion > 0) {
      return;
    }
    _isStartCardOpen = true;
    // Let the pieces settle first.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) {
      _isStartCardOpen = false;
      return;
    }
    final level = await showStartCard(
      context,
      dateCells: _dateCellRects,
      boardChanges: _puzzleBloc.stream,
      initial: settings.state.solutionIndicator,
    );
    settings
      ..setSolutionIndicator(level)
      ..completeOnboarding(_introVersion);
    _isStartCardOpen = false;
  }

  List<Rect> _dateCellRects() {
    final box = _boardBox;
    if (box == null || !box.hasSize) {
      return const [];
    }
    final state = _puzzleBloc.state;
    final grid = state.gridConfig;
    final cells = targetCells(
      rows: PuzzleBloc.gridRows,
      columns: PuzzleBloc.gridColumns,
      blocked: state.blockedCells,
      date: state.selectedDate,
    );
    return [for (final cell in cells) box.localToGlobal(grid.cellTopLeft(cell)) & Size.square(grid.cellSize)];
  }

  Future<void> _showPieceTip() async {
    _isPieceTipRequested = true;
    // Wait out a possible double tap.
    await Future<void>.delayed(kDoubleTapTimeout);
    final piece = _puzzleBloc.state.selectedPiece;
    final box = _boardBox;
    if (!mounted || box == null || piece == null || piece.isConfigItem || _puzzleBloc.state.isDragging) {
      _isPieceTipRequested = false;
      return;
    }
    await CoachMark.showOnce(
      context: context,
      storageKey: 'tip_seen_selected_piece',
      anchor: piece.getTransformedPath().getBounds().shift(box.localToGlobal(Offset.zero)),
      title: S.current.tipPieceTitle,
      message: S.current.tipPieceMessage,
      actionLabel: S.current.ok,
      canCancel: false,
    );
  }
}

class _GameBackground extends StatelessWidget {
  const _GameBackground({required this.child});

  final Widget child;

  // On wide monitors the game stays together in the middle; the background fills the window.
  @override
  Widget build(final BuildContext context) => GameBackground(
    child: MaxWidth(maxWidth: PuzzleScreen.maxGameWidth, child: child),
  );
}
