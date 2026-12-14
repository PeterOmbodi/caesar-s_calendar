import 'dart:async';

import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:caesar_puzzle/presentation/pages/settings/widgets/account_section_sheet.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [AuthState.prompt] on any screen, one dialog at a time: the next question opens once the shown one closes.
class AccountNotices extends StatefulWidget {
  const AccountNotices({super.key, required this.child});

  final Widget child;

  @override
  State<AccountNotices> createState() => _AccountNoticesState();
}

enum _DeletedAccountChoice { keep, delete }

enum _RetainedHistoryChoice { upload, delete, cancel }

class _AccountNoticesState extends State<AccountNotices> {
  AuthPrompt? _shown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showNext();
    });
  }

  void _showNext() {
    if (_shown != null) return;
    final cubit = context.read<AuthCubit>();
    final prompt = cubit.state.prompt;
    if (prompt == null) return;
    _shown = prompt;
    unawaited(
      _show(cubit, prompt).whenComplete(() {
        _shown = null;
        if (mounted) _showNext();
      }),
    );
  }

  Future<void> _show(final AuthCubit cubit, final AuthPrompt prompt) async {
    bool stillAsked() => cubit.state.prompt == prompt;
    switch (prompt) {
      case CloudReplacePrompt():
        final replace = await _ask<bool>(
          cubit,
          prompt,
          title: S.current.accountCloudReplaceTitle,
          message: S.current.accountCloudReplaceMessage,
          actions: [
            (false, S.current.accountCloudReplaceCancel, false),
            (true, S.current.accountCloudReplaceContinue, false),
          ],
        );
        if (!stillAsked()) return;
        await ((replace ?? false) ? cubit.confirmCloudReplace() : cubit.cancelCloudReplace());
      case RetainedHistoryPrompt():
        final choice = await _ask<_RetainedHistoryChoice>(
          cubit,
          prompt,
          title: S.current.accountRetainedHistoryTitle,
          message: S.current.accountRetainedHistoryMessage,
          dismissible: false,
          actions: [
            (_RetainedHistoryChoice.cancel, S.current.accountRetainedHistoryCancel, false),
            (_RetainedHistoryChoice.delete, S.current.accountRetainedHistoryDelete, true),
            (_RetainedHistoryChoice.upload, S.current.accountRetainedHistoryUpload, false),
          ],
        );
        if (!stillAsked()) return;
        await switch (choice) {
          _RetainedHistoryChoice.upload => cubit.uploadRetainedHistory(),
          _RetainedHistoryChoice.delete => cubit.discardRetainedHistory(),
          _RetainedHistoryChoice.cancel || null => cubit.cancelRetainedHistory(),
        };
      case AccountDeletedPrompt():
        final choice = await _ask<_DeletedAccountChoice>(
          cubit,
          prompt,
          title: S.current.accountDeletedTitle,
          message: S.current.accountDeletedMessage,
          actions: [
            (_DeletedAccountChoice.delete, S.current.accountDeletedDeleteLocal, true),
            (_DeletedAccountChoice.keep, S.current.accountDeletedKeep, false),
          ],
        );
        if (!stillAsked()) return;
        switch (choice) {
          case _DeletedAccountChoice.keep:
            await cubit.keepDeletedAccountHistory();
          case _DeletedAccountChoice.delete:
            await cubit.deleteDeletedAccountHistory();
          case null:
            cubit.postponeDeletedAccountDecision();
        }
      case SessionEndedPrompt():
        final signIn = await _ask<bool>(
          cubit,
          prompt,
          title: S.current.accountSessionEndedTitle,
          message: S.current.accountSessionEndedMessage,
          actions: [
            (false, S.current.accountSessionEndedLater, false),
            (true, S.current.accountSessionEndedSignIn, false),
          ],
        );
        if (!stillAsked()) return;
        cubit.dismissEndedSession();
        if ((signIn ?? false) && mounted) await showAccountSectionSheet(context);
    }
  }

  Future<T?> _ask<T>(
    final AuthCubit cubit,
    final AuthPrompt prompt, {
    required final String title,
    required final String message,
    required final List<(T, String, bool)> actions,
    final bool dismissible = true,
  }) => showAdaptiveDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    builder: (_) => _ClosesWhenAnswered(
      cubit: cubit,
      prompt: prompt,
      child: _NoticeDialog<T>(title: title, message: message, actions: actions),
    ),
  );

  @override
  Widget build(final BuildContext context) => BlocListener<AuthCubit, AuthState>(
    listenWhen: (final p, final n) => p.prompt != n.prompt,
    listener: (_, _) => _showNext(),
    child: widget.child,
  );
}

/// Closes the dialog without an answer once its question is settled elsewhere or a more urgent one replaces it.
class _ClosesWhenAnswered extends StatelessWidget {
  const _ClosesWhenAnswered({required this.cubit, required this.prompt, required this.child});

  final AuthCubit cubit;
  final AuthPrompt prompt;
  final Widget child;

  @override
  Widget build(final BuildContext context) => BlocListener<AuthCubit, AuthState>(
    bloc: cubit,
    listenWhen: (final p, final n) => p.prompt == prompt && n.prompt != prompt,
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
