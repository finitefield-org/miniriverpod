import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  test(
    'reset never restores a cache entry from an in-flight ancestor build',
    () async {
      final parent = ProviderContainer();
      addTearDown(parent.dispose);
      const scope = Scope<int>.required('child');
      final child = ProviderContainer(
        parent: parent,
        overrides: [scope.overrideWithValue(1)],
      );
      addTearDown(child.dispose);
      parent.read(
        Provider<void>((ref) => ref.cacheSet('key', 'previous session')),
      );
      final gate = Completer<String>();
      var first = true;
      final source = AsyncProvider<String>((ref) {
        if (first) {
          first = false;
          ref.cacheSet('key', 'tentative');
          return gate.future;
        }
        return ref.cache<String>('key') ?? 'clean';
      });
      final sub = child.listen(source, (_, _) {});
      parent.reset();
      expect(sub.read().requireValue, 'clean');
      gate.complete('stale');
      await Future<void>.delayed(Duration.zero);
      expect(sub.read().requireValue, 'clean');
    },
  );

  test(
    'an evicted async build cannot create a child node after reset',
    () async {
      final parent = ProviderContainer();
      addTearDown(parent.dispose);
      const scope = Scope<int>.required('child');
      final child = ProviderContainer(
        parent: parent,
        overrides: [scope.overrideWithValue(1)],
      );
      addTearDown(child.dispose);
      final gate = Completer<void>();
      var builds = 0;
      final source = AsyncProvider<int>((ref) async {
        builds++;
        await gate.future;
        return ref.scope(scope);
      });
      child.read(source);
      parent.reset();
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(builds, 1);
      expect(await child.read(source.future), 1);
    },
  );

  test(
    'a late child refresh error cannot evict a newer parent build',
    () async {
      const scope = Scope<int>.required('tenant');
      final parent = ProviderContainer(overrides: [scope.overrideWithValue(1)]);
      addTearDown(parent.dispose);
      final child = ProviderContainer(
        parent: parent,
        overrides: [scope.overrideWithValue(2)],
      );
      addTearDown(child.dispose);
      final finish = Completer<void>();
      final localized = Completer<void>();
      var builds = 0;
      final source = AsyncProvider<int>((ref) async {
        final build = ++builds;
        if (build == 2) {
          await Future<void>.value();
          try {
            ref.scope(scope);
          } finally {
            localized.complete();
            await finish.future;
            throw StateError('cleanup failed');
          }
        }
        return build;
      });
      parent.read(source);
      await Future<void>.delayed(Duration.zero);
      final refresh = child.refreshValue(source);
      await localized.future;
      parent.invalidate(source);
      await Future<void>.delayed(Duration.zero);
      final fresh = parent.read(source).requireValue;
      finish.complete();
      expect(await refresh, child.read(source).requireValue);
      expect(parent.read(source).requireValue, fresh);
    },
  );

  test('invalidate releases an unwatched pending build after its delay', () {
    fakeAsync((clock) {
      final container = ProviderContainer();
      final gate = Completer<int>();
      var disposed = 0;
      final source = AsyncProvider<int>(
        (ref) {
          ref.onDispose(() => disposed++);
          return gate.future;
        },
        autoDispose: true,
        autoDisposeDelay: const Duration(seconds: 1),
      );
      final sub = container.listen(source, (_, _) {});
      sub.close();
      container.invalidate(source);
      expect(disposed, 1);
      clock.elapse(const Duration(milliseconds: 999));
      expect(disposed, 1);
      clock.elapse(const Duration(milliseconds: 1));
      expect(disposed, 2);
      gate.complete(1);
      clock.flushMicrotasks();
      container.dispose();
    });
  });

  for (final select in [false, true]) {
    test(
      'a failed post-await watch retains its recovery edge (select=$select)',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        var ready = false;
        final source = Provider<int>((_) {
          if (!ready && !select) throw StateError('unavailable');
          return ready ? 5 : 0;
        }, autoDispose: true);
        final target = select
            ? source.select((n) {
                if (n == 0) throw StateError('empty');
                return n;
              })
            : source;
        final fallback = Completer<int>();
        var attempts = 0;
        final derived = AsyncProvider<int>((ref) async {
          attempts++;
          await Future<void>.value();
          try {
            return ref.watch<int>(target);
          } on StateError {
            return fallback.future;
          }
        });
        final sub = container.listen(derived, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        expect(sub.read(), isA<AsyncLoading<int>>());
        ready = true;
        container.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(attempts, 2);
        expect(sub.read(), const AsyncData<int>(5));
        fallback.complete(0);
        await Future<void>.delayed(Duration.zero);
        expect(sub.read(), const AsyncData<int>(5));
      },
    );
  }
}
