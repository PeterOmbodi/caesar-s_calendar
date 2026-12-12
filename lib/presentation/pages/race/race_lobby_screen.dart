import 'dart:async';

import 'package:caesar_puzzle/application/contracts/race_room_repository.dart';
import 'package:caesar_puzzle/application/leaderboard/nickname_generator.dart';
import 'package:caesar_puzzle/application/race/race_room_code.dart';
import 'package:caesar_puzzle/application/race/solver_level.dart';
import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/layout/screen_spec.dart';
import 'package:caesar_puzzle/presentation/pages/race/race_room_screen.dart';
import 'package:caesar_puzzle/presentation/pages/race/solver_level_name.dart';
import 'package:caesar_puzzle/presentation/pages/race/widgets/race_scaffold.dart';
import 'package:caesar_puzzle/presentation/pages/race/widgets/race_store_links.dart';
import 'package:caesar_puzzle/presentation/pages/settings/bloc/public_profile_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_display.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_section_sheet.dart';
import 'package:caesar_puzzle/presentation/theme/game_colors.dart';
import 'package:caesar_puzzle/presentation/widgets/controls/app_button.dart';
import 'package:caesar_puzzle/presentation/widgets/controls/app_text_field.dart';
import 'package:caesar_puzzle/presentation/widgets/glass_menu.dart';
import 'package:caesar_puzzle/presentation/widgets/laurel_wreath.dart';
import 'package:caesar_puzzle/presentation/widgets/roman_head_icon.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// What the player tried when a room failed; its error is shown by that action, not on the code field.
enum _LobbyAction { create, join, solver }

class RaceLobbyScreen extends StatefulWidget {
  const RaceLobbyScreen({super.key, this.initialCode, this.linkCodes});

  final String? initialCode;

  /// Codes of room links opened while the race is open; taken only while the lobby is on screen.
  final Stream<String>? linkCodes;

  @override
  State<RaceLobbyScreen> createState() => _RaceLobbyScreenState();
}

class _RaceLobbyScreenState extends State<RaceLobbyScreen> {
  late final TextEditingController _code = TextEditingController(text: widget.initialCode);

  /// The code of the room link that opened or filled the lobby; while the field holds it, joining is the main action.
  late String? _inviteCode = RaceRoomCode.normalize(widget.initialCode ?? '');
  StreamSubscription<String>? _linkSubscription;

  /// Links opened while a room is on top go to it; see [RaceRoomScreen.onSwitchRoom].
  final _roomLinkCodes = StreamController<String>.broadcast();

  /// The latest link that came while a room was open, to put in the field when the player is back here.
  String? _laterLinkCode;

  /// A room the player chose to go to from the room on top.
  String? _switchCode;
  var _isRoomOpen = false;
  ({_LobbyAction action, String text})? _failure;
  final _scroll = ScrollController();
  var _isEmblemShown = true;
  double _tail = 0;

  @override
  void initState() {
    super.initState();
    _linkSubscription = widget.linkCodes?.listen(_onLinkCode);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    unawaited(_linkSubscription?.cancel());
    unawaited(_roomLinkCodes.close());
    _code.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final isShown = _scroll.offset < _EmblemHeader.extent / 2;
    if (isShown != _isEmblemShown) {
      setState(() => _isEmblemShown = isShown);
    }
  }

  // The emblem is left whole or gone, never half folded.
  bool _onScrollEnd(final ScrollEndNotification notification) {
    final offset = notification.metrics.pixels;
    if (offset <= 0 || offset >= _EmblemHeader.extent) {
      return false;
    }
    // Unfolding with the keyboard open would push the focused field under it.
    final isTyping = MediaQuery.viewInsetsOf(context).bottom > 0;
    final target = offset < _EmblemHeader.extent / 2 && !isTyping ? 0.0 : _EmblemHeader.extent;
    final isAnimated = !MediaQuery.disableAnimationsOf(context);
    unawaited(
      Future.microtask(() {
        if (!_scroll.hasClients) {
          return;
        }
        if (isAnimated) {
          unawaited(_scroll.animateTo(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
        } else {
          _scroll.jumpTo(target);
        }
      }),
    );
    return false;
  }

  // A page that scrolls at all scrolls far enough to fold the emblem away.
  bool _onMetrics(final ScrollMetricsNotification notification) {
    final scrollable = notification.metrics.maxScrollExtent - _tail;
    final tail = scrollable > 0 && scrollable < _EmblemHeader.extent ? _EmblemHeader.extent - scrollable : 0.0;
    if (tail != _tail) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() => _tail = tail);
        }
      });
    }
    return false;
  }

  // Here a link fills the field; over a room it is the room's to decide, and it is kept for the way back.
  void _onLinkCode(final String code) {
    if (!mounted) {
      return;
    }
    // A sheet or a dialog over the lobby does not hide the field.
    if (!_isRoomOpen) {
      _fillInvite(code);
      return;
    }
    _laterLinkCode = code;
    _roomLinkCodes.add(code);
  }

  void _fillInvite(final String code) => setState(() {
    _code.text = code;
    _inviteCode = RaceRoomCode.normalize(code);
    _failure = null;
  });

  Future<void> _join() async {
    final code = RaceRoomCode.normalize(_code.text);
    if (code == null) {
      setState(() => _failure = (action: _LobbyAction.join, text: S.current.raceErrorBadCode));
      return;
    }
    await _openRoom(code);
  }

  // Without an account only the race against the solver is open.
  RaceProfile _profile() {
    final user = context.read<AuthCubit>().state.user;
    if (user == null) {
      return RaceProfile(nickname: S.current.raceYou, colorIndex: 0);
    }
    final showName = context.read<PublicProfileCubit>().state.showName;
    return RaceProfile(
      nickname: NicknameGenerator.nickname(
        uid: user.uid,
        displayName: showName ? AccountDisplay.bestDisplayName(user) : null,
      ),
      colorIndex: NicknameGenerator.colorIndex(user.uid),
    );
  }

  Future<void> _openRoom(final String? code, {final SolverLevel? solverLevel}) async {
    if (solverLevel == null && context.read<AuthCubit>().state.user == null) {
      return;
    }
    final profile = _profile();
    final action = solverLevel != null
        ? _LobbyAction.solver
        : code == null
        ? _LobbyAction.create
        : _LobbyAction.join;
    setState(() => _failure = null);
    _isRoomOpen = true;
    final error =
        await Navigator.of(
          context,
        ).push(
          MaterialPageRoute<String>(
            builder: (_) => RaceRoomScreen(
              profile: profile,
              code: code,
              solverLevel: solverLevel,
              linkCodes: _roomLinkCodes.stream,
              onSwitchRoom: (final next) => _switchCode = next,
            ),
          ),
        );
    _isRoomOpen = false;
    if (!mounted) {
      return;
    }
    final switchCode = _switchCode;
    final laterCode = _laterLinkCode;
    _switchCode = null;
    _laterLinkCode = null;
    if (switchCode != null) {
      _fillInvite(switchCode);
      await _openRoom(switchCode);
      return;
    }
    setState(() {
      _failure = error == null ? null : (action: action, text: error);
      if (laterCode != null) {
        _code.text = laterCode;
        _inviteCode = RaceRoomCode.normalize(laterCode);
      }
    });
  }

  Future<void> _raceSolver(final BuildContext button) async {
    final level = await _pickSolverLevel(button);
    if (level != null && mounted) {
      await _openRoom(null, solverLevel: level);
    }
  }

  String? _errorFor(final _LobbyAction action) => _failure?.action == action ? _failure?.text : null;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    final isSignedIn = context.select<AuthCubit, bool>((final cubit) => cubit.state.user != null);
    return RaceScaffold(
      title: S.current.raceLobbyTitle,
      trailing: _TitleEmblem(isShown: !_isEmblemShown),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: NotificationListener<ScrollEndNotification>(
          onNotification: _onScrollEnd,
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              SliverPersistentHeader(
                delegate: _EmblemHeader(laurel: colors.laurel, head: colors.icon, isShown: _isEmblemShown),
              ),
              SliverFillRemaining(
                hasScrollBody: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      S.current.raceLobbyHeadline,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 32,
                        height: 38 / 32,
                        fontWeight: FontWeight.w700,
                        color: colors.text,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      S.current.raceLobbyBody,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, height: 23 / 16, color: colors.textSecondary),
                    ),
                    const SizedBox(height: 40),
                    if (isSignedIn)
                      _EntryForm(
                        code: _code,
                        inviteCode: _inviteCode,
                        createError: _errorFor(_LobbyAction.create),
                        joinError: _errorFor(_LobbyAction.join),
                        onCreate: () => _openRoom(null),
                        onJoin: _join,
                      )
                    else
                      const _SignInGate(),
                    const _OrDivider(),
                    Builder(
                      builder: (final button) => AppButton(
                        variant: AppButtonVariant.outlined,
                        size: AppButtonSize.large,
                        expand: true,
                        label: S.current.raceVsSolver,
                        onPressed: () => unawaited(_raceSolver(button)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ActionNote(hint: S.current.raceVsSolverHint, error: _errorFor(_LobbyAction.solver)),
                    const RaceStoreLinks(),
                    const Spacer(),
                    const SizedBox(height: 24),
                    Text(
                      S.current.raceNoEffectNote,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, height: 18 / 13, color: colors.textSecondary),
                    ),
                    SizedBox(height: _tail),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shrinks away as the page scrolls, so that a short screen with the keyboard open still reaches the code field.
class _EmblemHeader extends SliverPersistentHeaderDelegate {
  const _EmblemHeader({required this.laurel, required this.head, required this.isShown});

  static const double _size = 140;
  static const double _gap = 16;
  static const double extent = _size + _gap * 2;

  final Color laurel;
  final Color head;
  final bool isShown;

  @override
  double get maxExtent => extent;

  @override
  double get minExtent => 0;

  @override
  Widget build(final BuildContext context, final double shrinkOffset, final bool overlapsContent) {
    final shown = (1 - shrinkOffset / maxExtent).clamp(0.0, 1.0);
    return AnimatedOpacity(
      opacity: isShown ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: _gap * shown),
        child: FittedBox(
          child: LaurelWreathHero(
            size: _size,
            color: laurel,
            // A folded emblem has nothing to fly from.
            child: HeroMode(
              enabled: isShown,
              child: Hero(
                tag: raceHeadHeroTag,
                // The colour of the race button's head: the same cached picture, so the first flight does not blink.
                child: RomanHeadIcon(rank: RomanRank.centurion, color: head, size: _size * LaurelWreath.childShare),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(final _EmblemHeader oldDelegate) =>
      oldDelegate.laurel != laurel || oldDelegate.head != head || oldDelegate.isShown != isShown;
}

class _TitleEmblem extends StatelessWidget {
  const _TitleEmblem({required this.isShown});

  static const double _size = 32;

  final bool isShown;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    return ExcludeSemantics(
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
        transitionBuilder: (final child, final animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: isShown
            ? LaurelWreathHero(
                key: const ValueKey(true),
                size: _size,
                color: colors.laurel,
                child: RomanHeadIcon(
                  rank: RomanRank.centurion,
                  color: colors.icon,
                  size: _size * LaurelWreath.childShare,
                ),
              )
            : const SizedBox.shrink(key: ValueKey(false)),
      ),
    );
  }
}

class _EntryForm extends StatelessWidget {
  const _EntryForm({
    required this.code,
    required this.inviteCode,
    required this.createError,
    required this.joinError,
    required this.onCreate,
    required this.onJoin,
  });

  final TextEditingController code;
  final String? inviteCode;
  final String? createError;
  final String? joinError;
  final VoidCallback onCreate;
  final VoidCallback onJoin;

  // An invitation is there to be accepted: its join button is the filled one. Editing the code gives creating back.
  @override
  Widget build(final BuildContext context) => ValueListenableBuilder<TextEditingValue>(
    valueListenable: code,
    builder: (final context, final value, _) {
      final inviteCode = this.inviteCode;
      final isInvited = inviteCode != null && RaceRoomCode.normalize(value.text) == inviteCode;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppButton(
            variant: isInvited ? AppButtonVariant.outlined : AppButtonVariant.filled,
            size: AppButtonSize.large,
            expand: true,
            label: S.current.raceCreate,
            onPressed: onCreate,
          ),
          const SizedBox(height: 12),
          _ActionNote(hint: S.current.raceCreateHint, error: createError),
          const _OrDivider(),
          _CodeField(controller: code, error: joinError, onSubmitted: onJoin),
          const SizedBox(height: 12),
          AppButton(
            variant: isInvited ? AppButtonVariant.filled : AppButtonVariant.outlined,
            size: AppButtonSize.large,
            expand: true,
            label: S.current.raceJoin,
            onPressed: onJoin,
          ),
        ],
      );
    },
  );
}

/// The hint under an action button; an error of that action takes its place.
class _ActionNote extends StatelessWidget {
  const _ActionNote({required this.hint, required this.error});

  final String hint;
  final String? error;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    final error = this.error;
    return Semantics(
      liveRegion: error != null,
      child: Text(
        error ?? hint,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, height: 18 / 13, color: error == null ? colors.textSecondary : colors.bad),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Row(
        children: [
          Expanded(child: Divider(height: 1, color: colors.gridLine)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              S.current.raceOr,
              style: TextStyle(fontSize: 13, height: 18 / 13, color: colors.textSecondary),
            ),
          ),
          Expanded(child: Divider(height: 1, color: colors.gridLine)),
        ],
      ),
    );
  }
}

class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller, required this.error, required this.onSubmitted});

  final TextEditingController controller;
  final String? error;
  final VoidCallback onSubmitted;

  @override
  Widget build(final BuildContext context) => AppTextField(
    controller: controller,
    label: S.current.raceJoinLabel,
    errorText: error,
    maxLength: RaceRoomCode.length,
    textAlign: TextAlign.center,
    textCapitalization: TextCapitalization.characters,
    autocorrect: false,
    enableSuggestions: false,
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]'))],
    onSubmitted: (_) => onSubmitted(),
    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 12, color: GameColors.of(context).text),
  );
}

class _SignInGate extends StatelessWidget {
  const _SignInGate();

  @override
  Widget build(final BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        S.current.raceSignInRequired,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, height: 20 / 15, color: GameColors.of(context).textSecondary),
      ),
      const SizedBox(height: 16),
      AppButton(
        size: AppButtonSize.large,
        expand: true,
        label: S.current.leaderboardSignIn,
        onPressed: () => unawaited(showAccountSectionSheet(context)),
      ),
    ],
  );
}

/// A menu at [button], the button that asks for the level.
Future<SolverLevel?> _pickSolverLevel(final BuildContext button) {
  final box = button.findRenderObject()! as RenderBox;
  final anchor = box.localToGlobal(Offset.zero) & box.size;
  return ScreenSpec.of(button).family == ChromeFamily.glass
      ? _showSolverLevelGlassMenu(button, anchor)
      : _showSolverLevelPopupMenu(button, anchor);
}

const double _solverLevelMenuMaxWidth = 320;

Future<SolverLevel?> _showSolverLevelGlassMenu(final BuildContext context, final Rect anchor) {
  const gap = 6.0;
  // Title and three rows; enough to tell whether the menu fits below the button.
  const menuHeight = 220.0;
  final media = MediaQuery.of(context);
  final screen = media.size;
  final below = screen.height - media.padding.bottom - anchor.bottom - gap;
  final opensUp = below < menuHeight && anchor.top > below;
  return showGeneralDialog<SolverLevel>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (final dialogContext, _, _) => Stack(
      children: [
        Positioned(
          left: anchor.left,
          top: opensUp ? null : anchor.bottom + gap,
          bottom: opensUp ? screen.height - anchor.top + gap : null,
          width: anchor.width.clamp(0.0, _solverLevelMenuMaxWidth),
          child: _SolverLevelGlassMenu(onPick: (final level) => Navigator.of(dialogContext).pop(level)),
        ),
      ],
    ),
    transitionBuilder: (final context, final animation, _, final child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

Future<SolverLevel?> _showSolverLevelPopupMenu(final BuildContext context, final Rect anchor) {
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  return showMenu<SolverLevel>(
    context: context,
    position: RelativeRect.fromRect(
      Rect.fromLTWH(anchor.left, anchor.bottom, anchor.width, 0),
      Offset.zero & overlay.size,
    ),
    constraints: BoxConstraints.tightFor(width: anchor.width.clamp(0.0, _solverLevelMenuMaxWidth)),
    items: [
      PopupMenuItem<SolverLevel>(
        enabled: false,
        child: Text(S.current.raceSolverLevelTitle, style: Theme.of(context).textTheme.titleSmall),
      ),
      for (final level in SolverLevel.values)
        PopupMenuItem<SolverLevel>(
          value: level,
          child: Row(
            spacing: 12,
            children: [
              RomanHeadAvatar(rank: level.rank, radius: 16),
              Text(level.label),
            ],
          ),
        ),
    ],
  );
}

class _SolverLevelGlassMenu extends StatelessWidget {
  const _SolverLevelGlassMenu({required this.onPick});

  final ValueChanged<SolverLevel> onPick;

  @override
  Widget build(final BuildContext context) => GlassMenuPanel(
    // Over the bright buttons of the lobby, see-through glass would muddy the rows.
    allowLiquid: false,
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            S.current.raceSolverLevelTitle,
            style: TextStyle(fontSize: 13, height: 18 / 13, color: GameColors.of(context).textSecondary),
          ),
        ),
      ),
      for (final level in SolverLevel.values)
        GlassMenuRow(
          leading: RomanHeadAvatar(rank: level.rank, radius: 16),
          label: level.label,
          onTap: () => onPick(level),
        ),
    ],
  );
}
