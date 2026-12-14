import 'dart:js_interop';

import 'package:caesar_puzzle/infrastructure/auth/notice_leadership.dart';

NoticeLeadership exclusiveRunner() => _WebLocksLeadership();

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _LockManager? get locks;
}

extension type _LockManager._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> request(final JSString name, final JSFunction callback);
}

/// The browser grants the lock to one tab of the profile at a time and releases it when that tab closes.
final class _WebLocksLeadership implements NoticeLeadership {
  static const _lockName = 'caesar-deleted-account-notice';

  // Without Web Locks (old browsers) every tab may ask; the stored decision still keeps them consistent.
  final _fallback = InProcessNoticeLeadership();

  @override
  Future<T> runExclusive<T>(final Future<T> Function() action) async {
    final locks = _navigator.locks;
    if (locks == null) return _fallback.runExclusive(action);
    late T result;
    Future<JSAny?> holdLock() async {
      result = await action();
      return null;
    }

    JSPromise<JSAny?> granted(final JSAny? lock) => holdLock().toJS;
    await locks.request(_lockName.toJS, granted.toJS).toDart;
    return result;
  }
}
