import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/presentation/widgets/adaptive_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const _privacyPolicyBase = 'https://peterombodi.github.io/caesar-privacy-policy/';
const _webVersionUri = 'https://peterombodi.github.io/caesar-s_calendar/';

/// The published privacy policy: the iOS edition on iOS, the general one elsewhere; Ukrainian or English.
@visibleForTesting
Uri privacyPolicyUri({
  required final TargetPlatform platform,
  required final bool isWeb,
  required final Locale locale,
}) {
  final edition = !isWeb && platform == TargetPlatform.iOS ? 'ios/' : '';
  final language = locale.languageCode == 'uk' ? 'ua' : 'en';
  return Uri.parse('$_privacyPolicyBase$edition$language/');
}

Future<void> openPrivacyPolicy(final BuildContext context) => openExternalLink(
  context,
  privacyPolicyUri(platform: defaultTargetPlatform, isWeb: kIsWeb, locale: Localizations.localeOf(context)),
  errorTitle: S.current.privacyPolicy,
  errorMessage: S.current.privacyPolicyOpenError,
);

Future<void> openWebVersion(final BuildContext context) => openExternalLink(
  context,
  Uri.parse(_webVersionUri),
  errorTitle: S.current.accountOpenWebVersion,
  errorMessage: S.current.accountOpenWebVersionError,
);

/// A failure is shown in a dialog: a snack bar would stay hidden under the settings drawer or a sheet.
Future<void> openExternalLink(
  final BuildContext context,
  final Uri uri, {
  required final String errorTitle,
  required final String errorMessage,
}) async {
  var didLaunch = false;
  try {
    didLaunch = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception catch (e) {
    debugPrint('Link not opened: $e');
  }
  if (didLaunch || !context.mounted) {
    return;
  }
  await showAdaptiveDialog<void>(
    context: context,
    builder: (final dialogContext) => AlertDialog.adaptive(
      title: Text(errorTitle),
      content: Text(errorMessage),
      actions: [AdaptiveDialogAction(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(S.current.ok))],
    ),
  );
}
