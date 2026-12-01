import 'package:caesar_puzzle/presentation/pages/settings/widgets/external_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const base = 'https://peterombodi.github.io/caesar-privacy-policy/';

  String uri(final TargetPlatform platform, {final bool isWeb = false, final String language = 'en'}) =>
      privacyPolicyUri(platform: platform, isWeb: isWeb, locale: Locale(language)).toString();

  test('iOS opens the iOS edition', () {
    expect(uri(TargetPlatform.iOS), '${base}ios/en/');
    expect(uri(TargetPlatform.iOS, language: 'uk'), '${base}ios/ua/');
  });

  test('Android and the web open the general edition', () {
    expect(uri(TargetPlatform.android), '${base}en/');
    expect(uri(TargetPlatform.android, language: 'uk'), '${base}ua/');
    expect(uri(TargetPlatform.iOS, isWeb: true), '${base}en/');
  });

  test('other languages fall back to English', () {
    expect(uri(TargetPlatform.android, language: 'de'), '${base}en/');
  });
}
