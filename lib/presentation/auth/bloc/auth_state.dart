part of 'auth_cubit.dart';

@freezed
abstract class PendingCloudReplaceRequest with _$PendingCloudReplaceRequest {
  const factory PendingCloudReplaceRequest({
    required final String uid,
  }) = _PendingCloudReplaceRequest;
}

/// Signed in as [uid] while this device keeps the history of a deleted account; sync waits for the player.
@freezed
abstract class RetainedHistoryRequest with _$RetainedHistoryRequest {
  const factory RetainedHistoryRequest({
    required final String uid,
  }) = _RetainedHistoryRequest;
}

@freezed
abstract class AuthState with _$AuthState {
  const factory AuthState({
    required final bool isAvailable,
    final User? user,
    required final bool isLoading,
    final AuthFailure? failure,
    final PendingCloudReplaceRequest? pendingCloudReplace,
    final RetainedHistoryRequest? pendingRetainedHistory,

    /// Deleted on another device: asks whether to keep the history on this one.
    final String? deletedAccountUid,

    /// Signed out without proof that the account was deleted: offers to sign in again.
    final String? endedSessionUid,
  }) = _AuthState;

  const AuthState._();

  factory AuthState.initial({required final bool isAvailable}) => AuthState(
    isAvailable: isAvailable,
    isLoading: isAvailable,
  );
}
