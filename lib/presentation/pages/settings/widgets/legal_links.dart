import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const _privacyPolicyBase = 'https://peterombodi.github.io/caesar-privacy-policy/';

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

/// Opens the privacy policy in the browser; shows a message when it cannot be opened.
Future<void> openPrivacyPolicy(final BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final uri = privacyPolicyUri(
    platform: defaultTargetPlatform,
    isWeb: kIsWeb,
    locale: Localizations.localeOf(context),
  );
  var didLaunch = false;
  try {
    didLaunch = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception catch (e) {
    debugPrint('Privacy policy not opened: $e');
  }
  if (!didLaunch) {
    messenger?.showSnackBar(SnackBar(content: Text(S.current.privacyPolicyOpenError)));
  }
}
