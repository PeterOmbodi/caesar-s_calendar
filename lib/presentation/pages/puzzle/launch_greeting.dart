/// What a launch shows once the board is ready: the first-run card, then the lobby of a room link
/// or, without a link, the note about the race button.
///
/// A room link always wins over the note, so an invitation opens its lobby with nothing over it.
class LaunchGreeting {
  LaunchGreeting({
    required this.showStartCard,
    required this.initialLinkCode,
    required this.openLobby,
    required this.showRaceIntro,
    required this.isActive,
  });

  /// The first-run card; does nothing for a player who has seen it.
  final Future<void> Function() showStartCard;

  /// The code of the link that launched the app, if any.
  final Future<String?> Function() initialLinkCode;
  final Future<void> Function(String code) openLobby;

  /// The note about the race button; shown at most once per install.
  final Future<void> Function() showRaceIntro;

  /// False once the screen is gone.
  final bool Function() isActive;

  var _hasStarted = false;
  var _isDone = false;
  String? _earlyLinkCode;

  /// True once a link may open the lobby by itself.
  bool get isDone => _isDone;

  /// Keeps a link that came before [run] got to links, so that its code is not lost.
  /// False if [run] is past that point and the caller should open the link itself.
  bool holdEarlyLink(final String code) {
    if (_isDone) {
      return false;
    }
    _earlyLinkCode = code;
    return true;
  }

  /// Once per launch; later calls do nothing.
  Future<void> run() async {
    if (_hasStarted) {
      return;
    }
    _hasStarted = true;
    await showStartCard();
    if (!isActive()) {
      return;
    }
    final initialCode = await initialLinkCode();
    // A link that came while the card was open is newer than the launching one.
    final code = _earlyLinkCode ?? initialCode;
    _earlyLinkCode = null;
    _isDone = true;
    if (!isActive()) {
      return;
    }
    if (code != null) {
      await openLobby(code);
    } else {
      await showRaceIntro();
    }
  }
}
