import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/infrastructure/firebase/firebase_bootstrap.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showAppCheckStatus(final BuildContext context) =>
    showAdaptiveDialog<void>(context: context, builder: (_) => const _AppCheckStatusDialog());

class _AppCheckStatusDialog extends StatefulWidget {
  const _AppCheckStatusDialog();

  @override
  State<_AppCheckStatusDialog> createState() => _AppCheckStatusDialogState();
}

class _AppCheckStatusDialogState extends State<_AppCheckStatusDialog> {
  final Future<String> _status = FirebaseBootstrap.appCheckStatus();

  @override
  Widget build(final BuildContext context) => AlertDialog.adaptive(
    title: const Text('App Check'),
    content: FutureBuilder(
      future: _status,
      builder: (final context, final snapshot) =>
          snapshot.hasData ? SelectableText(snapshot.data!) : const Center(child: CircularProgressIndicator.adaptive()),
    ),
    actions: [AdaptiveDialogAction(onPressed: () => Navigator.of(context).pop(), child: Text(S.current.ok))],
  );
}
