import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_value_store.dart';

void main() {
  late Map<String, String> browserStorage;

  DeletedAccountNotices tab() =>
      DeletedAccountNotices.withSettle(MemoryValueStore(browserStorage), const Duration(milliseconds: 20));

  setUp(() => browserStorage = {});

  test('a repeated event keeps one notice and its decision', () async {
    final notices = tab();
    await notices.open('u1');
    await notices.decide('u1', LocalHistoryDecision.keep);

    await notices.open('u1');

    expect((await notices.current())?.decision, LocalHistoryDecision.keep);
  });

  test('every tab shares one question', () async {
    await tab().open('u1');
    await tab().open('u1');

    expect((await tab().current())?.uid, 'u1');
  });

  test('tabs deciding at the same moment follow the same decision', () async {
    final first = tab();
    final second = tab();
    await first.open('u1');

    final decisions = await Future.wait([
      first.decide('u1', LocalHistoryDecision.delete),
      second.decide('u1', LocalHistoryDecision.keep),
    ]);

    expect(decisions.toSet(), hasLength(1));
    expect(decisions.first, (await tab().current())?.decision);
  });

  test('a later tab adopts the stored decision instead of its own', () async {
    await tab().open('u1');
    await tab().decide('u1', LocalHistoryDecision.keep);

    expect(await tab().decide('u1', LocalHistoryDecision.delete), LocalHistoryDecision.keep);
  });

  test('a decision outlives a closed tab until applied', () async {
    await tab().open('u1');
    await tab().decide('u1', LocalHistoryDecision.delete);

    final reopened = await tab().current();

    expect(reopened?.decision, LocalHistoryDecision.delete);
  });

  test('a stale answer about another account decides nothing', () async {
    await tab().open('u2');

    expect(await tab().decide('u1', LocalHistoryDecision.delete), isNull);
    expect((await tab().current())?.decision, isNull);
  });

  test('closing for another account leaves the notice', () async {
    await tab().open('u2');

    await tab().close('u1');

    expect((await tab().current())?.uid, 'u2');
  });

  test('unreadable storage counts as no notice', () async {
    browserStorage['deleted_account_notice'] = '{oops';

    expect(await tab().current(), isNull);
  });
}
