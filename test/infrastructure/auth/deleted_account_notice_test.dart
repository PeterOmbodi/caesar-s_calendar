import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_value_store.dart';

void main() {
  late Map<String, String> browserStorage;

  DeletedAccountNotices tab() => DeletedAccountNotices(MemoryValueStore(browserStorage));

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

  test('an earlier stored decision wins over a later one', () async {
    await tab().open('u1');
    await tab().decide('u1', LocalHistoryDecision.keep);

    expect(await tab().decide('u1', LocalHistoryDecision.delete), LocalHistoryDecision.keep);
  });

  test('a decision outlives a closed tab until applied', () async {
    await tab().open('u1');
    await tab().decide('u1', LocalHistoryDecision.delete);

    expect((await tab().current())?.decision, LocalHistoryDecision.delete);
  });

  test('postponing keeps the question open with its time, exactly', () async {
    final at = DateTime.fromMicrosecondsSinceEpoch(1765700000123456);
    await tab().open('u1');

    await tab().postpone('u1', at);

    final notice = await tab().current();
    expect(notice?.decision, isNull);
    expect(notice?.postponedAt, at);
  });

  test('postponing does not undo a decision', () async {
    await tab().open('u1');
    await tab().decide('u1', LocalHistoryDecision.delete);

    await tab().postpone('u1', DateTime.now());

    expect((await tab().current())?.decision, LocalHistoryDecision.delete);
  });

  test('deciding after a postpone works', () async {
    await tab().open('u1');
    await tab().postpone('u1', DateTime.now());

    expect(await tab().decide('u1', LocalHistoryDecision.keep), LocalHistoryDecision.keep);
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
