import 'package:caesar_puzzle/generated/l10n.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/presentation/auth/auth_failure_message.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const shown = <AuthFailure>[
    AuthUnavailableFailure(),
    AuthPopupFailure(),
    AuthNetworkFailure(),
    AuthUnknownFailure(),
    AuthAccountSwitchRequiredFailure(AuthProviderKind.google),
    AccountDeletionFailure(AccountDeletionStage.reauthentication),
    AccountDeletionFailure(AccountDeletionStage.preparation),
    AccountDeletionFailure(AccountDeletionStage.cloudCleanup),
    AccountDeletionFailure(AccountDeletionStage.appleRevoke),
    AccountDeletionFailure(AccountDeletionStage.authDeletion),
    AccountDeletionFailure(AccountDeletionStage.localCleanup),
    AccountDeletionFailure(AccountDeletionStage.localCleanup, retriedOnLaunch: false),
    AccountDeletionWrongUserFailure(),
    AccountDeletionUnsupportedFailure(),
    AccountDeletionIncompleteFailure(),
  ];

  test('cancellation shows nothing', () async {
    final s = await S.load(const Locale('en'));

    expect(const AuthCanceledFailure().localizedMessage(s), isNull);
  });

  test('every other failure has its own English message', () async {
    final s = await S.load(const Locale('en'));

    final messages = [for (final failure in shown) failure.localizedMessage(s)];

    expect(messages, everyElement(isNotEmpty));
    expect(messages.toSet(), hasLength(shown.length), reason: 'each failure explains its own situation');
  });

  test('messages are translated, not English fallbacks', () async {
    // Messages follow the last loaded locale.
    final en = await S.load(const Locale('en'));
    final english = [for (final failure in shown) failure.localizedMessage(en)];

    for (final locale in S.delegate.supportedLocales.where((final l) => l.languageCode != 'en')) {
      final s = await S.load(locale);
      for (final (index, failure) in shown.indexed) {
        expect(failure.localizedMessage(s), isNot(english[index]), reason: '$failure in ${locale.languageCode}');
      }
    }
  });
}
