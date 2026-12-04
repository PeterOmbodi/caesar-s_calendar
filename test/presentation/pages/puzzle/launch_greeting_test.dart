import 'dart:async';

import 'package:caesar_puzzle/presentation/pages/puzzle/launch_greeting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> steps;
  late bool isActive;
  late Completer<void> startCard;

  LaunchGreeting greeting({final String? initialCode}) => LaunchGreeting(
    showStartCard: () {
      steps.add('start card');
      return startCard.future;
    },
    initialLinkCode: () async => initialCode,
    openLobby: (final code) async => steps.add('lobby $code'),
    showRaceIntro: () async => steps.add('race intro'),
    isActive: () => isActive,
  );

  setUp(() {
    steps = [];
    isActive = true;
    startCard = Completer<void>()..complete();
  });

  test('a launch without a link ends with the race note', () async {
    final launch = greeting();
    await launch.run();
    expect(steps, ['start card', 'race intro']);
    expect(launch.isDone, isTrue);
  });

  test('a room link opens its lobby and the race note is not shown over it', () async {
    await greeting(initialCode: 'AB12C').run();
    expect(steps, ['start card', 'lobby AB12C']);
  });

  test('a link that comes while the first-run card is open is kept, not lost', () async {
    startCard = Completer<void>();
    final launch = greeting();
    final running = launch.run();
    expect(launch.holdEarlyLink('ZX98Y'), isTrue);
    startCard.complete();
    await running;
    expect(steps, ['start card', 'lobby ZX98Y']);
  });

  test('a link that came during the card wins over the launching one', () async {
    startCard = Completer<void>();
    final launch = greeting(initialCode: 'OLD11');
    final running = launch.run();
    launch.holdEarlyLink('NEW22');
    startCard.complete();
    await running;
    expect(steps, ['start card', 'lobby NEW22']);
  });

  test('after the greeting a link is left to the screen to open', () async {
    final launch = greeting();
    await launch.run();
    expect(launch.holdEarlyLink('AB12C'), isFalse);
    expect(steps, ['start card', 'race intro']);
  });

  test('runs once per launch', () async {
    final launch = greeting();
    await launch.run();
    await launch.run();
    expect(steps, ['start card', 'race intro']);
  });

  test('a screen gone during the card shows nothing more', () async {
    startCard = Completer<void>();
    final launch = greeting(initialCode: 'AB12C');
    final running = launch.run();
    isActive = false;
    startCard.complete();
    await running;
    expect(steps, ['start card']);
  });
}
