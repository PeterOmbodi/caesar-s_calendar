import 'dart:math' as math;

import 'package:caesar_puzzle/presentation/layout/screen_spec.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/chrome/game_chrome.dart';
import 'package:caesar_puzzle/presentation/pages/puzzle/chrome/glass_chrome.dart';
import 'package:caesar_puzzle/presentation/services/layout_service.dart';
import 'package:flutter/widgets.dart';

enum StandingsPlacement { none, rail, column, card }

@immutable
class GameLayoutPlan {
  factory GameLayoutPlan.of(
    final BuildContext context,
    final Size size, {
    final double headerHeight = 0,
    final bool wideRail = false,
    final bool hasStandings = false,
    final double standingsColumnWidth = 0,
  }) {
    final spec = ScreenSpec.of(context);
    final reserved = GameChrome.reservedInsets(context, wideRail: wideRail);
    final aboveAndBelow = EdgeInsets.only(top: headerHeight, bottom: LayoutService.statusLineExtent);
    bool isLandscapeWith(final EdgeInsets insets, {final double sidePanelWidth = 0}) {
      final room = (reserved + insets).deflateSize(size);
      return room.width - sidePanelWidth > room.height;
    }

    // Beside the board only while the board and the tray still stand side by side.
    final isHeaderBesideBoard =
        spec.window == WindowClass.compact && spec.isLandscape && isLandscapeWith(EdgeInsets.zero);
    final headerInsets = isHeaderBesideBoard ? EdgeInsets.zero : aboveAndBelow;
    final standings = switch (hasStandings) {
      false => StandingsPlacement.none,
      _ when spec.toolbar != ToolbarPlacement.bottomBar => StandingsPlacement.rail,
      _
          when spec.window != WindowClass.compact &&
              size.width >= minStandingsCardWidth &&
              !isLandscapeWith(headerInsets) =>
        StandingsPlacement.card,
      _ => StandingsPlacement.column,
    };
    final sidePanelWidth = standings == StandingsPlacement.column ? standingsColumnWidth : 0.0;
    final boardMinLeft = standings == StandingsPlacement.card
        ? GlassChrome.sideRailMargin + GlassChrome.sideRailWidth + GlassChrome.edgeMargin
        : 0.0;
    final isLandscape = isLandscapeWith(headerInsets, sidePanelWidth: sidePanelWidth);
    final sidePanelInsets = isLandscape ? EdgeInsets.only(left: sidePanelWidth) : EdgeInsets.zero;
    return GameLayoutPlan._(
      isHeaderBesideBoard: isHeaderBesideBoard,
      isLandscape: isLandscape,
      contentInsets: headerInsets + reserved + sidePanelInsets,
      trayTopInset: isHeaderBesideBoard ? headerHeight : 0,
      trayStartInset: isLandscape ? 0 : sidePanelWidth,
      reserved: reserved,
      railTopInset: spec.toolbar == ToolbarPlacement.labeledRail ? headerHeight : 0,
      boardStartInset: isLandscape
          ? 0
          : math.max(0, boardMinLeft - (headerInsets + reserved).left - LayoutService.horizontalContentPadding),
      standings: standings,
    );
  }

  const GameLayoutPlan._({
    required this.isHeaderBesideBoard,
    required this.isLandscape,
    required this.contentInsets,
    required this.trayTopInset,
    required this.trayStartInset,
    required this.reserved,
    required this.railTopInset,
    required this.boardStartInset,
    required this.standings,
  });

  // In narrower windows the board would shrink too much to make room for the standings card.
  static const double minStandingsCardWidth = 700;

  // The bloc can still report the wider tray for one frame after folding.
  // Reserve the right half until the new board geometry arrives.
  static double headerLeft(final Rect tray, final double contentWidth) =>
      tray.right > contentWidth ? contentWidth / 2 : math.max(0, tray.left - GlassChrome.edgeMargin);

  final bool isHeaderBesideBoard;

  final bool isLandscape;

  final EdgeInsets contentInsets;

  final double trayTopInset;
  final double trayStartInset;

  final EdgeInsets reserved;

  final double railTopInset;

  final double boardStartInset;

  final StandingsPlacement standings;

  @override
  bool operator ==(final Object other) =>
      identical(this, other) ||
      other is GameLayoutPlan &&
          other.isHeaderBesideBoard == isHeaderBesideBoard &&
          other.isLandscape == isLandscape &&
          other.contentInsets == contentInsets &&
          other.trayTopInset == trayTopInset &&
          other.trayStartInset == trayStartInset &&
          other.reserved == reserved &&
          other.railTopInset == railTopInset &&
          other.boardStartInset == boardStartInset &&
          other.standings == standings;

  @override
  int get hashCode => Object.hash(
    isHeaderBesideBoard,
    isLandscape,
    contentInsets,
    trayTopInset,
    trayStartInset,
    reserved,
    railTopInset,
    boardStartInset,
    standings,
  );
}
