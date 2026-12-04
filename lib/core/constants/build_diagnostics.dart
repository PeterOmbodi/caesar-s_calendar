import 'package:flutter/foundation.dart';

/// Hidden diagnostics such as the App Check status.
///
/// On in debug builds. A release build has them only when built for internal testing with
/// `--dart-define=INTERNAL_DIAGNOSTICS=true`; a public store build leaves the define out and has none.
/// Production App Check does not depend on this.
abstract final class BuildDiagnostics {
  static const bool _isInternalBuild = bool.fromEnvironment('INTERNAL_DIAGNOSTICS');

  static const bool isEnabled = kDebugMode || _isInternalBuild;
}
