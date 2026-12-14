import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> sentences(final S s) => [
    s.accountDeleteMessage,
    s.accountDeleteLocalHistoryOption,
    s.accountDeletedMessage,
    s.accountSessionEndedMessage,
    s.accountRetainedHistoryMessage,
  ];

  test('the deletion dialogs are translated, not English fallbacks', () async {
    final english = sentences(await S.load(const Locale('en')));

    for (final locale in S.delegate.supportedLocales.where((final l) => l.languageCode != 'en')) {
      final texts = sentences(await S.load(locale));
      for (final (index, text) in texts.indexed) {
        expect(text, isNot(english[index]), reason: '${locale.languageCode} #$index');
        expect(text, isNotEmpty);
      }
    }
  });

  test('the deletion dialog no longer promises to clear this device', () async {
    final s = await S.load(const Locale('en'));

    expect(s.accountDeleteMessage, isNot(contains('this device')));
    expect(s.accountDeleteLocalHistoryOption, contains('this device'));
  });
}
