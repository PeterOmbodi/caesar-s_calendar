import 'dart:async';

import 'package:caesar_puzzle/infrastructure/auth/notice_leadership.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('runs one action at a time, in order', () async {
    final leadership = InProcessNoticeLeadership();
    final firstHolds = Completer<void>();
    final log = <String>[];

    final first = leadership.runExclusive(() async {
      log.add('first starts');
      await firstHolds.future;
      log.add('first ends');
    });
    final second = leadership.runExclusive(() async => log.add('second'));
    await pumpEventQueue();
    expect(log, ['first starts']);

    firstHolds.complete();
    await Future.wait([first, second]);

    expect(log, ['first starts', 'first ends', 'second']);
  });

  test('a failed action passes the turn on', () async {
    final leadership = InProcessNoticeLeadership();

    await expectLater(leadership.runExclusive<void>(() async => throw StateError('closed')), throwsStateError);

    expect(await leadership.runExclusive(() async => 1), 1);
  });
}
