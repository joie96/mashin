import 'dart:async';

import 'core_models.dart';
import 'core_query_scope.dart';

typedef _ReadKey = (CoreQueryScope, String);

class _PendingImageRead {
  // Either phase may be the only one awaited by the subscriber.
  _PendingImageRead(this.id) {
    local.future.ignore();
    completed.future.ignore();
  }

  final int id;
  final local = Completer<ImageReadSnapshot>();
  final completed = Completer<ImageReadSnapshot>();
  late final void Function() unregister;

  // A read with no refresh returns its terminal value as the local result.
  void complete(ImageReadSnapshot snapshot) {
    if (!local.isCompleted) local.complete(snapshot);
    if (!completed.isCompleted) completed.complete(snapshot);
  }

  void fail(Object error, StackTrace stack) {
    if (!local.isCompleted) local.completeError(error, stack);
    if (!completed.isCompleted) completed.completeError(error, stack);
  }
}

/// Routes local image events by native observation ID. Only the same subscriber
/// and request may consume a pending refresh. The bridge owns native cancellation.
class ImageReadObservations {
  static int _nextId = 0;
  final _byRequest = <_ReadKey, _PendingImageRead>{};
  final _byId = <int, _PendingImageRead>{};
  bool _isClosed = false;

  // Complete subscribers even when the bridge stops delivering native events.
  void close() {
    _isClosed = true;
    for (final pending in _byRequest.values) {
      pending.unregister();
      pending.fail(const CoreQueryCanceled(), StackTrace.current);
    }
    _byRequest.clear();
    _byId.clear();
  }

  /// The key is the serialized request without scheduling priority or phase.
  Future<ImageReadSnapshot> read({
    required CoreQueryScope scope,
    required String requestKey,
    required bool refresh,
    required Future<ImageReadSnapshot> Function(int observationId) start,
  }) async {
    if (_isClosed || scope.isCanceled) throw const CoreQueryCanceled();
    final key = (scope, requestKey);
    final pending = _byRequest[key] ?? _start(key, start);
    try {
      final result = await (refresh
          ? pending.completed.future
          : pending.local.future);
      if (refresh || !result.hasRefresh) _release(key, pending);
      return result;
    } catch (_) {
      _release(key, pending);
      rethrow;
    }
  }

  // Local and terminal results can arrive before the view requests the refresh.
  void deliverLocal(int observationId, ImageReadSnapshot snapshot) {
    final pending = _byId.remove(observationId);
    if (pending == null || pending.local.isCompleted) return;
    pending.local.complete(snapshot);
  }

  _PendingImageRead _start(
    _ReadKey key,
    Future<ImageReadSnapshot> Function(int observationId) start,
  ) {
    final pending = _PendingImageRead(++_nextId);
    _byRequest[key] = pending;
    _byId[pending.id] = pending;
    pending.unregister = key.$1.registerCancellation(() {
      _release(key, pending);
      pending.fail(const CoreQueryCanceled(), StackTrace.current);
    });
    unawaited(
      Future.sync(
        () => start(pending.id),
      ).then(pending.complete, onError: pending.fail),
    );
    return pending;
  }

  // Another request for the same image may have started before a waiter resumes.
  void _release(_ReadKey key, _PendingImageRead pending) {
    if (!identical(_byRequest[key], pending)) return;
    _byRequest.remove(key);
    _byId.remove(pending.id);
    pending.unregister();
  }
}
