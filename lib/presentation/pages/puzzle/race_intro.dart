import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/widgets/coach_mark.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The coach mark on the race button: once per install, for new and existing players alike.
class RaceIntro {
  const RaceIntro._();

  /// Kept from the version that introduced races, so that a player who saw the note then does not see it again.
  static const storageKey = 'tip_seen_race_button';

  /// Set on the launch that showed the first-run card: if a room link takes that launch, a later one still
  /// speaks to a new player, not about what moved.
  static const newPlayerKey = 'race_intro_new_player';

  /// Called on the launch that shows the first-run card, whatever follows it.
  static Future<void> markNewPlayer() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(newPlayerKey, true);
  }

  /// Points at the widget with [anchorKey]. Without a laid out anchor nothing is shown and the note waits
  /// for a later launch; it is never shown in the middle of the screen pointing at nothing.
  static Future<void> show({
    required final BuildContext context,
    required final GlobalKey anchorKey,
    required final bool isFirstRun,
  }) async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(storageKey) ?? false) {
      return;
    }
    final isNewPlayer = isFirstRun || (preferences.getBool(newPlayerKey) ?? false);
    final anchor = anchorRect(anchorKey);
    if (anchor == null || !context.mounted) {
      return;
    }
    await CoachMark.showOnce(
      context: context,
      storageKey: storageKey,
      anchor: anchor,
      // A new player has nothing that moved; they need to know the bot needs no account.
      title: isNewPlayer ? S.current.raceTitle : S.current.raceIntroTitle,
      message: isNewPlayer ? S.current.raceIntroFirstRunMessage : S.current.raceIntroMessage,
      actionLabel: S.current.ok,
      canCancel: false,
    );
  }

  /// Global bounds of the widget with [key], or null if it is not on screen.
  static Rect? anchorRect(final GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
      return null;
    }
    return box.localToGlobal(Offset.zero) & box.size;
  }
}
