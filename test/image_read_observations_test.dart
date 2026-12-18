import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mashin/features/core/core_models.dart';
import 'package:mashin/features/core/core_query_scope.dart';
import 'package:mashin/features/core/image_read_observations.dart';

class _NativeImageReads {
  final observations = ImageReadObservations();
  final pending = <int, Completer<ImageReadSnapshot>>{};

  Future<ImageReadSnapshot> read(
    CoreQueryScope scope, {
    String key = 'cover',
    bool refresh = false,
  }) {
    return observations.read(
      scope: scope,
      requestKey: key,
      refresh: refresh,
      start: (id) {
        final read = Completer<ImageReadSnapshot>();
        pending[id] = read;
        return read.future;
      },
    );
  }
}

void main() {
  const cached = ImageReadSnapshot(hasRefresh: true);
  const updated = ImageReadSnapshot();

  test(
    'local results are routed by ID across identical visible images',
    () async {
      final reads = _NativeImageReads();
      final scopes = List.generate(100, (_) => CoreQueryScope());
      final local = [for (final scope in scopes) reads.read(scope)];
      final ids = reads.pending.keys.toList();
      expect(ids, hasLength(scopes.length));
      for (final (index, id) in ids.indexed.toList().reversed) {
        reads.observations.deliverLocal(
          id,
          ImageReadSnapshot(cacheError: 'local-$index', hasRefresh: true),
        );
        reads.observations.deliverLocal(id, updated);
        reads.pending[id]!.complete(updated);
      }
      for (final (index, result) in (await Future.wait(local)).indexed) {
        expect(result.cacheError, 'local-$index');
        expect(await reads.read(scopes[index], refresh: true), same(updated));
      }
      expect(reads.pending, hasLength(100));
    },
  );

  test(
    'matching phases share a native observation and keep sizes distinct',
    () async {
      final reads = _NativeImageReads();
      final scope = CoreQueryScope();
      final first = reads.read(scope);
      final duplicate = reads.read(scope);
      final large = reads.read(scope, key: 'large');
      final ids = reads.pending.keys.toList();
      expect(ids, hasLength(2));
      reads.observations.deliverLocal(ids.first, cached);
      reads.pending[ids.last]!.complete(updated);
      expect(await first, same(cached));
      expect(await duplicate, same(cached));
      expect(await large, same(updated));
      final refresh = reads.read(scope, refresh: true);
      reads.pending[ids.first]!.complete(updated);
      expect(await refresh, same(updated));
      final next = reads.read(scope);
      expect(reads.pending, hasLength(3));
      reads.pending.values.last.complete(updated);
      expect(await next, same(updated));
    },
  );

  test('cancellation and close detach local and refresh subscribers', () async {
    final reads = _NativeImageReads();
    final first = CoreQueryScope();
    final second = CoreQueryScope();
    final canceled = throwsA(isA<CoreQueryCanceled>());
    final local = expectLater(reads.read(first), canceled);
    final refresh = expectLater(reads.read(second, refresh: true), canceled);
    first.cancel();
    await local;
    await expectLater(reads.read(first), canceled);
    reads.observations.close();
    await refresh;
    await expectLater(reads.read(CoreQueryScope()), canceled);
    expect(reads.pending, hasLength(2));
    for (final entry in reads.pending.entries) {
      reads.observations.deliverLocal(entry.key, cached);
      entry.value.completeError(const CoreQueryCanceled());
    }
  });

  test(
    'a failed refresh is delivered once and the next read can retry',
    () async {
      final reads = _NativeImageReads();
      final scope = CoreQueryScope();
      final local = reads.read(scope);
      reads.observations.deliverLocal(reads.pending.keys.single, cached);
      reads.pending.values.single.completeError(StateError('offline'));
      expect(await local, same(cached));
      await expectLater(reads.read(scope, refresh: true), throwsStateError);
      final retry = reads.read(scope);
      expect(reads.pending, hasLength(2));
      reads.pending.values.last.complete(updated);
      expect(await retry, same(updated));
    },
  );
}
