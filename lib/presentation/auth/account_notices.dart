import 'dart:async';

import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_section_sheet.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Account questions that can arise on any screen: the account was deleted on another device, the session ended,
/// or history kept from a deleted account meets a new sign-in.
class AccountNotices extends StatefulWidget {
  const AccountNotices({super.key, required this.child});

  final Widget child;

  @override
  State<AccountNotices> createState() => _AccountNoticesState();
}

enum _DeletedAccountChoice { keep, delete }

enum _RetainedHistoryChoice { upload, delete, cancel }

class _AccountNoticesState extends State<AccountNotices> {
  String? _deletedShownFor;
  String? _endedShownFor;
  String? _retainedShownFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onAuth(context.read<AuthCubit>().state);
    });
  }

  void _onAuth(final AuthState auth) {
    if (auth.deletedAccountUid case final uid? when uid != _deletedShownFor) unawaited(_showDeleted(uid));
    if (auth.endedSessionUid case final uid? when uid != _endedShownFor) unawaited(_showEnded(uid));
    if (auth.pendingRetainedHistory?.uid case final uid? when uid != _retainedShownFor) unawaited(_showRetained(uid));
  }

  Future<void> _showDeleted(final String uid) async {
    _deletedShownFor = uid;
    final cubit = context.read<AuthCubit>();
    final choice = await showAdaptiveDialog<_DeletedAccountChoice>(
      context: context,
      builder: (_) => _ClosesWhenAnswered(
        cubit: cubit,
        isOpen: (final auth) => auth.deletedAccountUid == uid,
        child: _NoticeDialog<_DeletedAccountChoice>(
          title: S.current.accountDeletedTitle,
          message: S.current.accountDeletedMessage,
          actions: [
            (_DeletedAccountChoice.delete, S.current.accountDeletedDeleteLocal, true),
            (_DeletedAccountChoice.keep, S.current.accountDeletedKeep, false),
          ],
        ),
      ),
    );
    _deletedShownFor = null;
    switch (choice) {
      case _DeletedAccountChoice.keep:
        await cubit.keepDeletedAccountHistory();
      case _DeletedAccountChoice.delete:
        await cubit.deleteDeletedAccountHistory();
      case null:
        if (cubit.state.deletedAccountUid == uid) cubit.postponeDeletedAccountDecision();
    }
  }

  Future<void> _showEnded(final String uid) async {
    _endedShownFor = uid;
    final cubit = context.read<AuthCubit>();
    final signIn = await showAdaptiveDialog<bool>(
      context: context,
      builder: (_) => _ClosesWhenAnswered(
        cubit: cubit,
        isOpen: (final auth) => auth.endedSessionUid == uid,
        child: _NoticeDialog<bool>(
          title: S.current.accountSessionEndedTitle,
          message: S.current.accountSessionEndedMessage,
          actions: [
            (false, S.current.accountSessionEndedLater, false),
            (true, S.current.accountSessionEndedSignIn, false),
          ],
        ),
      ),
    );
    _endedShownFor = null;
    cubit.dismissEndedSession();
    if ((signIn ?? false) && mounted) await showAccountSectionSheet(context);
  }

  Future<void> _showRetained(final String uid) async {
    _retainedShownFor = uid;
    final cubit = context.read<AuthCubit>();
    final choice = await showAdaptiveDialog<_RetainedHistoryChoice>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ClosesWhenAnswered(
        cubit: cubit,
        isOpen: (final auth) => auth.pendingRetainedHistory?.uid == uid,
        child: _NoticeDialog<_RetainedHistoryChoice>(
          title: S.current.accountRetainedHistoryTitle,
          message: S.current.accountRetainedHistoryMessage,
          actions: [
            (_RetainedHistoryChoice.cancel, S.current.accountRetainedHistoryCancel, false),
            (_RetainedHistoryChoice.delete, S.current.accountRetainedHistoryDelete, true),
            (_RetainedHistoryChoice.upload, S.current.accountRetainedHistoryUpload, false),
          ],
        ),
      ),
    );
    _retainedShownFor = null;
    if (cubit.state.pendingRetainedHistory?.uid != uid) return;
    switch (choice) {
      case _RetainedHistoryChoice.upload:
        await cubit.uploadRetainedHistory();
      case _RetainedHistoryChoice.delete:
        await cubit.discardRetainedHistory();
      case _RetainedHistoryChoice.cancel || null:
        await cubit.cancelRetainedHistory();
    }
  }

  @override
  Widget build(final BuildContext context) => BlocListener<AuthCubit, AuthState>(
    listenWhen: (final p, final n) =>
        p.deletedAccountUid != n.deletedAccountUid ||
        p.endedSessionUid != n.endedSessionUid ||
        p.pendingRetainedHistory != n.pendingRetainedHistory,
    listener: (_, final auth) => _onAuth(auth),
    child: widget.child,
  );
}

/// Closes the dialog without an answer once the question was settled elsewhere, e.g. in another browser tab.
class _ClosesWhenAnswered extends StatelessWidget {
  const _ClosesWhenAnswered({required this.cubit, required this.isOpen, required this.child});

  final AuthCubit cubit;
  final bool Function(AuthState auth) isOpen;
  final Widget child;

  @override
  Widget build(final BuildContext context) => BlocListener<AuthCubit, AuthState>(
    bloc: cubit,
    listenWhen: (final p, final n) => isOpen(p) && !isOpen(n),
    listener: (final context, _) {
      // Only this dialog, and not a screen beneath it whose own answer already closed the dialog.
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
    },
    child: child,
  );
}

class _NoticeDialog<T> extends StatelessWidget {
  const _NoticeDialog({required this.title, required this.message, required this.actions});

  final String title;
  final String message;

  /// Value, label and whether the action is destructive; the last one is the default.
  final List<(T, String, bool)> actions;

  @override
  Widget build(final BuildContext context) => AlertDialog.adaptive(
    title: Text(title),
    content: Text(message),
    actions: [
      for (final (index, (value, label, destructive)) in actions.indexed)
        AdaptiveDialogAction(
          onPressed: () => Navigator.of(context).pop(value),
          destructive: destructive,
          isDefault: index == actions.length - 1,
          child: Text(label),
        ),
    ],
  );
}
