import 'package:caesar_puzzle/presentation/theme/game_colors.dart';
import 'package:caesar_puzzle/presentation/widgets/glass_surface.dart';
import 'package:material_ui/material_ui.dart';

/// The look of the app's glass menus; callers position it themselves.
class GlassMenuPanel extends StatelessWidget {
  const GlassMenuPanel({super.key, required this.children, this.allowLiquid = true});

  final List<Widget> children;
  final bool allowLiquid;

  @override
  Widget build(final BuildContext context) => GlassSurface(
    borderRadius: const BorderRadius.all(Radius.circular(22)),
    color: GameColors.of(context).menu,
    allowLiquid: allowLiquid,
    child: Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    ),
  );
}

class GlassMenuRow extends StatelessWidget {
  const GlassMenuRow({
    super.key,
    this.icon,
    required this.label,
    required this.onTap,
    this.leading,
    this.enabled = true,
    this.destructive = false,
    this.trailing,
  }) : assert(icon != null || leading != null);

  final IconData? icon;

  /// In place of [icon].
  final Widget? leading;
  final String label;
  final VoidCallback onTap;
  final bool enabled;
  final bool destructive;
  final Widget? trailing;

  @override
  Widget build(final BuildContext context) {
    final colors = GameColors.of(context);
    final trailing = this.trailing;
    final leading = this.leading;
    final textColor = !enabled
        ? colors.iconDisabled
        : destructive
        ? colors.bad
        : colors.text;
    final iconColor = !enabled
        ? colors.iconDisabled
        : destructive
        ? colors.bad
        : colors.icon;
    return InkWell(
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          spacing: 12,
          children: [
            leading ?? Icon(icon, size: 22, color: iconColor),
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 16, height: 21 / 16, color: textColor),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// [anchor] is in global coordinates. The menu opens below it when it fits, otherwise above;
/// [beside] puts it to the left instead, for a rail on the right.
Future<T?> showGlassMenu<T>({
  required final BuildContext context,
  required final Rect anchor,
  required final double width,
  required final Widget Function(ValueChanged<T> pick) builder,
  final bool alignStart = false,
  final bool beside = false,
  final double gap = 6,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: Colors.transparent,
  transitionDuration: const Duration(milliseconds: 150),
  pageBuilder: (final dialogContext, _, _) => CustomSingleChildLayout(
    delegate: _GlassMenuLayout(
      anchor: anchor,
      width: width,
      alignStart: alignStart,
      beside: beside,
      gap: gap,
      padding: MediaQuery.paddingOf(dialogContext),
    ),
    child: builder((final value) => Navigator.of(dialogContext).pop(value)),
  ),
  transitionBuilder: (final context, final animation, _, final child) =>
      FadeTransition(opacity: animation, child: child),
);

class _GlassMenuLayout extends SingleChildLayoutDelegate {
  _GlassMenuLayout({
    required this.anchor,
    required this.width,
    required this.alignStart,
    required this.beside,
    required this.gap,
    required this.padding,
  });

  static const double _margin = 8;

  final Rect anchor;
  final double width;
  final bool alignStart;
  final bool beside;
  final double gap;
  final EdgeInsets padding;

  @override
  BoxConstraints getConstraintsForChild(final BoxConstraints constraints) => BoxConstraints(
    minWidth: width,
    maxWidth: width,
    maxHeight: (constraints.maxHeight - padding.vertical - _margin * 2).clamp(0.0, double.infinity),
  );

  @override
  Offset getPositionForChild(final Size size, final Size childSize) {
    final top = padding.top + _margin;
    final bottom = size.height - padding.bottom - _margin;
    final double x;
    final double y;
    if (beside) {
      x = anchor.left - gap - childSize.width;
      y = anchor.bottom - childSize.height;
    } else {
      x = alignStart ? anchor.left : anchor.right - childSize.width;
      final below = anchor.bottom + gap;
      y = below + childSize.height <= bottom ? below : anchor.top - gap - childSize.height;
    }
    return Offset(
      x.clamp(_margin, (size.width - _margin - childSize.width).clamp(_margin, double.infinity)),
      y.clamp(top, (bottom - childSize.height).clamp(top, double.infinity)),
    );
  }

  @override
  bool shouldRelayout(final _GlassMenuLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      width != oldDelegate.width ||
      alignStart != oldDelegate.alignStart ||
      beside != oldDelegate.beside ||
      gap != oldDelegate.gap ||
      padding != oldDelegate.padding;
}
