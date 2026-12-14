part of 'auth_cubit.dart';

/// A question to the player. Only one is shown at a time, in the order of [AuthCubit].
@freezed
sealed class AuthPrompt with _$AuthPrompt {
  /// Signing in to [uid] would replace the local history with the account's cloud data.
  const factory AuthPrompt.cloudReplace({required final String uid}) = CloudReplacePrompt;

  /// Signed in as [uid] while this device keeps the history of a previous account; sync waits for the player.
  const factory AuthPrompt.retainedHistory({required final String uid}) = RetainedHistoryPrompt;

  /// Deleted on another device: asks whether to keep the history on this one.
  const factory AuthPrompt.accountDeleted({required final String uid}) = AccountDeletedPrompt;

  /// Signed out without proof that the account was deleted: offers to sign in again.
  const factory AuthPrompt.sessionEnded({required final String uid}) = SessionEndedPrompt;
}

@freezed
abstract class AuthState with _$AuthState {
  const factory AuthState({
    required final bool isAvailable,
    final User? user,
    required final bool isLoading,
    final AuthFailure? failure,
    final AuthPrompt? prompt,
  }) = _AuthState;

  const AuthState._();

  factory AuthState.initial({required final bool isAvailable}) => AuthState(
    isAvailable: isAvailable,
    isLoading: isAvailable,
  );
}
