import 'dart:async';

/// Strictly serializes async operations in FIFO order so stateful ASP.NET
/// WebForms (__VIEWSTATE + server session) never collide across concurrent tabs.
class OperationQueue {
  Future<void> _tail = Future<void>.value();
  int _pending = 0;

  int get pendingCount => _pending;

  Future<T> run<T>(Future<T> Function() action) {
    _pending++;
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _pending--;
      }
    });
    return completer.future;
  }
}
