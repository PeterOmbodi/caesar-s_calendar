import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Pops whether the history on this device is deleted too, or null when canceled. Off by default.
class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.message, required this.confirmLabel});

  final String message;
  final String confirmLabel;

  static Future<bool?> show(
    final BuildContext context, {
    required final String message,
    required final String confirmLabel,
  }) => showAdaptiveDialog<bool>(
    context: context,
    builder: (_) => DeleteAccountDialog(message: message, confirmLabel: confirmLabel),
  );

  /// For an Apple account where its access cannot be revoked, so deletion would only end in an error.
  static Future<void> showAppleUnsupported(final BuildContext context) => showAdaptiveDialog<void>(
    context: context,
    builder: (_) => const _AppleUnsupportedDialog(),
  );

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _AppleUnsupportedDialog extends StatelessWidget {
  const _AppleUnsupportedDialog();

  @override
  Widget build(final BuildContext context) => AlertDialog.adaptive(
    title: Text(S.current.accountDeleteAction),
    content: Text(S.current.accountDeleteAppleWebMessage),
    actions: [
      AdaptiveDialogAction(
        onPressed: () => Navigator.of(context).pop(),
        isDefault: true,
        child: Text(S.current.ok),
      ),
    ],
  );
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  bool _deleteLocalHistory = false;

  @override
  Widget build(final BuildContext context) => AlertDialog.adaptive(
    title: Text(S.current.accountDeleteTitle),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.message),
        const SizedBox(height: 12),
        _LocalHistoryOption(
          value: _deleteLocalHistory,
          onChanged: (final value) => setState(() => _deleteLocalHistory = value),
        ),
      ],
    ),
    actions: [
      AdaptiveDialogAction(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(S.current.historySessionDialogCancel),
      ),
      AdaptiveDialogAction(
        onPressed: () => Navigator.of(context).pop(_deleteLocalHistory),
        destructive: true,
        child: Text(widget.confirmLabel),
      ),
    ],
  );
}

class _LocalHistoryOption extends StatelessWidget {
  const _LocalHistoryOption({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(final BuildContext context) => MergeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Row(
        children: [
          Checkbox.adaptive(value: value, onChanged: (final checked) => onChanged(checked ?? false)),
          const SizedBox(width: 4),
          Expanded(child: Text(S.current.accountDeleteLocalHistoryOption, textAlign: TextAlign.start)),
        ],
      ),
    ),
  );
}
