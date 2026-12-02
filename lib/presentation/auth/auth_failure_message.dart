import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';

extension AuthFailureMessage on AuthFailure {
  /// Localized text for the player, or null when nothing should be shown.
  ///
  /// The switch is exhaustive over the sealed [AuthFailure]: a new failure type does not compile until it has a
  /// message here.
  String? localizedMessage(final S s) => switch (this) {
    AuthCanceledFailure() => null,
    AuthUnavailableFailure() => s.authErrorUnavailable,
    AuthPopupFailure() => s.authErrorPopupBlocked,
    AuthNetworkFailure() => s.authErrorNetwork,
    AuthUnknownFailure() => s.authErrorUnknown,
    AuthAccountSwitchRequiredFailure() => s.authErrorAccountLinked,
    AccountDeletionFailure(:final stage) => switch (stage) {
      AccountDeletionStage.reauthentication => s.accountDeleteErrorReauthentication,
      AccountDeletionStage.preparation => s.accountDeleteErrorNotStarted,
      AccountDeletionStage.cloudCleanup => s.accountDeleteErrorCloudCleanup,
      AccountDeletionStage.appleRevoke => s.accountDeleteErrorAppleRevoke,
      AccountDeletionStage.authDeletion => s.accountDeleteErrorAuthDeletion,
      AccountDeletionStage.localCleanup => s.accountDeleteErrorLocalCleanup,
    },
    AccountDeletionWrongUserFailure() => s.accountDeleteErrorWrongAccount,
    AccountDeletionUnsupportedFailure() => s.accountDeleteErrorAppleUnsupported,
    AccountDeletionIncompleteFailure() => s.accountDeleteIncomplete,
  };
}
