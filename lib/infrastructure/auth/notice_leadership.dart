import 'dart:async';

import 'package:injectable/injectable.dart';

import 'notice_leadership_native.dart' if (dart.library.js_interop) 'notice_leadership_web.dart';

/// Lets one browser tab of a profile at a time ask the deleted-account question; a closed tab hands its turn on.
abstract interface class NoticeLeadership {
  /// Runs [action] while no other tab runs one; the next waiting tab starts once it completes or its tab closes.
  Future<T> runExclusive<T>(final Future<T> Function() action);
}

@LazySingleton(as: NoticeLeadership)
final class PlatformNoticeLeadership implements NoticeLeadership {
  PlatformNoticeLeadership() : _runner = exclusiveRunner();

  final NoticeLeadership _runner;

  @override
  Future<T> runExclusive<T>(final Future<T> Function() action) => _runner.runExclusive(action);
}

/// One app instance: actions simply run one after another.
final class InProcessNoticeLeadership implements NoticeLeadership {
  Future<void> _tail = Future.value();

  @override
  Future<T> runExclusive<T>(final Future<T> Function() action) {
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return previous.then((_) => action()).whenComplete(done.complete);
  }
}
