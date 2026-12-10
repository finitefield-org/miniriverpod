import 'dart:async';
import 'dart:collection';
import 'package:flutter_test/flutter_test.dart';
import 'package:fake_async/fake_async.dart';

import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  group('AsyncValue', () {
    test('accessors and requireValue behavior', () {
      final st = StackTrace.current;
      final loading = AsyncLoading<int>(previous: 1);
      final data = AsyncData<int>(2);
      final error = AsyncError<int>(StateError('boom'), st, previous: 3);

      expect(loading.isLoading, isTrue);
      expect(loading.hasError, isFalse);
      expect(loading.valueOrNull, isNull);
      expect(loading.value, 1);
      expect(loading.asData, isNull);
      expect(loading.asError, isNull);

      expect(data.isLoading, isFalse);
      expect(data.hasError, isFalse);
      expect(data.valueOrNull, 2);
      expect(data.value, 2);
      expect(data.asData, isNotNull);
      expect(data.asError, isNull);
      expect(data.requireValue, 2);

      expect(error.isLoading, isFalse);
      expect(error.hasError, isTrue);
      expect(error.valueOrNull, isNull);
      expect(error.value, 3);
      expect(error.asData, isNull);
      expect(error.asError, isNotNull);
      expect(error.error, isA<StateError>());
      expect(error.stackTrace, st);

      final loadingNoPrev = AsyncLoading<int>();
      final errorNoPrev = AsyncError<int>(StateError('nope'), st);
      expect(() => loadingNoPrev.requireValue, throwsA(isA<StateError>()));
      expect(() => errorNoPrev.requireValue, throwsA(isA<StateError>()));
    });
  });

  group('Provider (sync)', () {
    test('sync build throws and can recover on next read', () {
      var shouldThrow = true;
      var builds = 0;
      final p = Provider<int>((_) {
        builds++;
        if (shouldThrow) {
          throw StateError('boom');
        }
        return builds;
      });
      final c = ProviderContainer();

      expect(() => c.read(p), throwsA(isA<StateError>()));

      shouldThrow = false;
      expect(c.read(p), 2);

      c.dispose();
    });

    test('invalidate keeps previous value when rebuild throws', () {
      var shouldThrow = false;
      final p = Provider<int>((_) {
        if (shouldThrow) {
          throw StateError('boom');
        }
        return 1;
      });
      final c = ProviderContainer();

      expect(c.read(p), 1);

      shouldThrow = true;
      expect(() => c.invalidate(p), throwsA(isA<StateError>()));
      expect(c.read(p), 1);

      c.dispose();
    });
    test('read / invalidate / refresh', () async {
      var built = 0;
      var disposed = 0;

      final p = Provider<int>(
        (ref) {
          built++;
          ref.onDispose(() => disposed++);
          return 1;
        },
      );

      final c = ProviderContainer();
      expect(c.read(p), 1);
      expect(built, 1);

      // invalidate → 同期ビルドが走る
      c.invalidate(p);
      expect(c.read(p), 1);
      expect(built, 2);

      // refresh → 値を返す
      final v = c.refresh(p);
      expect(v, 1);
      expect(built, 3);

      // 同期Providerは invalidate/refresh で onDispose が呼ばれる（rebuild時）
      expect(disposed, 2); // invalidate + refresh で 2回
      c.dispose();
    });

    test('autoDispose: watcher=0 で遅延破棄 & 再購読で再build', () {
      fakeAsync((fa) {
        var built = 0;
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            built++;
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 50),
        );

        final c = ProviderContainer();
        // 購読開始
        final cancel = c.listen<int>(p, (_, _) {});
        // 即解除 → 遅延破棄スケジュール
        cancel.close();

        // まだ遅延中
        expect(disposed, 0);
        fa.elapse(const Duration(milliseconds: 49));
        expect(disposed, 0);

        // 遅延経過 → 破棄
        fa.elapse(const Duration(milliseconds: 2));
        expect(disposed, 1);

        // 再購読で再build
        final cancel2 = c.listen<int>(p, (_, _) {});
        cancel2.close();
        expect(built, 2);

        c.dispose();
      });
    });

    test('autoDispose: read only schedules delayed dispose', () {
      fakeAsync((fa) {
        var built = 0;
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            built++;
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        expect(c.read(p), 0);
        expect(built, 1);
        expect(disposed, 0);

        fa.elapse(const Duration(milliseconds: 9));
        expect(disposed, 0);

        fa.elapse(const Duration(milliseconds: 2));
        expect(disposed, 1);

        expect(c.read(p), 0);
        expect(built, 2);

        c.dispose();
      });
    });

    test('autoDispose: re-listen during delay cancels scheduled dispose', () {
      fakeAsync((fa) {
        var built = 0;
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            built++;
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 50),
        );

        final c = ProviderContainer();
        final sub1 = c.listen<int>(p, (_, _) {});
        sub1.close();

        fa.elapse(const Duration(milliseconds: 30));
        final sub2 = c.listen<int>(p, (_, _) {});

        fa.elapse(const Duration(milliseconds: 30));
        expect(disposed, 0);
        expect(built, 1);

        sub2.close();
        fa.elapse(const Duration(milliseconds: 50));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDispose: keepAlive prevents disposal until link closes', () {
      fakeAsync((fa) {
        var disposed = 0;
        late KeepAliveLink link;
        final p = Provider<int>(
          (ref) {
            link = ref.keepAlive();
            ref.onDispose(() => disposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        final cancel = c.listen<int>(p, (_, _) {});
        cancel.close();

        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 0);

        link.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDispose: listener keeps alive after keepAlive link closes', () {
      fakeAsync((fa) {
        var disposed = 0;
        late KeepAliveLink link;
        final p = Provider<int>(
          (ref) {
            link = ref.keepAlive();
            ref.onDispose(() => disposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        final sub = c.listen<int>(p, (_, _) {});

        link.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 0);

        sub.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDispose: keepAlive reference count requires all closes', () {
      fakeAsync((fa) {
        var disposed = 0;
        late KeepAliveLink link1;
        late KeepAliveLink link2;
        final p = Provider<int>(
          (ref) {
            link1 = ref.keepAlive();
            link2 = ref.keepAlive();
            ref.onDispose(() => disposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        final cancel = c.listen<int>(p, (_, _) {});
        cancel.close();

        link1.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 0);

        link2.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDispose: keepAlive during build prevents disposal until closed', () {
      fakeAsync((fa) {
        var disposed = 0;
        late KeepAliveLink link;
        final p = Provider<int>(
          (ref) {
            link = ref.keepAlive();
            ref.onDispose(() => disposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        expect(c.read(p), 1);

        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 0);

        link.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDispose: keepAlive closed during build does not keep alive', () {
      fakeAsync((fa) {
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            final link = ref.keepAlive();
            link.close();
            ref.onDispose(() => disposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        expect(c.read(p), 1);

        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('notifier returns provider instance with correct type', () {
      final p = _CounterProvider();
      final c = ProviderContainer();

      final _CounterProvider notifier = c.read(p.notifier);
      expect(identical(notifier, p), isTrue);

      c.dispose();
    });

    test('notifier returns overridden provider instance', () {
      final p = _CounterProvider();
      final override = _CounterProvider();
      final c = ProviderContainer(
        overrides: [p.overrideWith(override)],
      );

      final _CounterProvider notifier = c.read(p.notifier);
      expect(identical(notifier, override), isTrue);

      c.dispose();
    });

    test('overrideWithValue works with function-typed values', () {
      final p = Provider<int Function()>((ref) => () => 1);
      final c = ProviderContainer(
        overrides: [p.overrideWithValue(() => 2)],
      );

      final fn = c.read(p);
      expect(fn(), 2);

      c.invalidate(p);
      final fn2 = c.read(p);
      expect(fn2(), 2);

      c.dispose();
    });

    test('listen with fireImmediately reports initial value', () {
      final p = Provider<int>((_) => 10);
      final c = ProviderContainer();
      final events = <String>[];

      final sub = c.listen<int>(p, (prev, next) {
        events.add('$prev->$next');
      }, fireImmediately: true);

      expect(events, ['null->10']);

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately uses initial previous', () async {
      var value = 0;
      final p = Provider<int>((_) => value);
      final c = ProviderContainer();
      final events = <String>[];

      final sub = c.listen<int>(p, (prev, next) {
        events.add('$prev->$next');
      });

      value = 1;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);

      expect(events, ['0->1']);

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately keeps first previous for sync', () async {
      var value = 0;
      final p = Provider<int>((_) => value);
      final c = ProviderContainer();
      final events = <String>[];

      final sub = c.listen<int>(p, (prev, next) {
        events.add('$prev->$next');
      });

      value = 1;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(events, ['0->1']);

      value = 2;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(events, ['0->1', '1->2']);

      sub.close();
      c.dispose();
    });

    test('ProviderSubscription.close can be called twice safely', () {
      final p = Provider<int>((_) => 1);
      final c = ProviderContainer();
      final sub = c.listen<int>(p, (prev, next) {});

      sub.close();
      expect(() => sub.close(), returnsNormally);

      c.dispose();
    });

    test('autoDisposeDelay zero disposes immediately after listen close', () {
      fakeAsync((fa) {
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final c = ProviderContainer();

        final sub = c.listen<int>(p, (prev, next) {});
        sub.close();

        fa.elapse(Duration.zero);
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('invalidate on unread provider rebuilds and keeps latest value', () {
      var builds = 0;
      final p = Provider<int>((_) => ++builds);
      final c = ProviderContainer();

      c.invalidate(p);
      expect(builds, 2);
      expect(c.read(p), 2);

      c.dispose();
    });
  });

  group('Dependencies', () {
    test('watch rebuilds when dependency changes', () async {
      var base = 0;
      final a = Provider<int>((_) => base);
      final b = Provider<int>((ref) => ref.watch(a) + 1);
      final c = ProviderContainer();

      expect(c.read(b), 1);

      base = 41;
      c.invalidate(a);
      await Future<void>.delayed(Duration.zero);

      expect(c.read(b), 42);
      c.dispose();
    });

    test('read does not register dependency', () async {
      var base = 0;
      final a = Provider<int>((_) => base);
      final b = Provider<int>((ref) => ref.read(a) + 1);
      final c = ProviderContainer();

      expect(c.read(b), 1);

      base = 41;
      c.invalidate(a);
      await Future<void>.delayed(Duration.zero);

      expect(c.read(b), 1);

      c.invalidate(b);
      expect(c.read(b), 42);

      c.dispose();
    });

    test('AsyncProvider watch rebuilds when dependency changes', () async {
      var base = 0;
      final a = Provider<int>((_) => base);
      final b = AsyncProvider<int>((ref) async => ref.watch(a) + 1);
      final c = ProviderContainer();

      expect(await c.read(b.future), 1);
      expect((c.read(b) as AsyncData<int>).value, 1);

      base = 41;
      c.invalidate(a);
      await Future<void>.delayed(Duration.zero);

      expect(await c.read(b.future), 42);
      expect((c.read(b) as AsyncData<int>).value, 42);

      c.dispose();
    });
  });

  group('Overrides', () {
    test('overrideWith throws on unsupported override', () {
      final p = Provider<int>((_) => 1);
      expect(() => p.overrideWith('bad'), throwsA(isA<ArgumentError>()));
    });

    test('AsyncProvider overrideWith throws on unsupported override', () {
      final p = AsyncProvider<int>((_) async => 1);
      expect(() => p.overrideWith('bad'), throwsA(isA<ArgumentError>()));
    });

    test('overrides affect dependent providers', () {
      final a = Provider<int>((_) => 1);
      final b = Provider<int>((ref) => ref.watch(a) + 1);
      final c = ProviderContainer(
        overrides: [a.overrideWithValue(10)],
      );

      expect(c.read(b), 11);
      c.dispose();
    });

    test('overrideWith async builder preserves autoDispose settings', () {
      fakeAsync((fa) {
        var disposed = 0;
        final p = AsyncProvider<int>(
          (_) async => 1,
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );
        final c = ProviderContainer(
          overrides: [
            p.overrideWith((ref) async {
              ref.onDispose(() => disposed++);
              return 2;
            }),
          ],
        );

        final sub = c.listen<AsyncValue<int>>(p, (prev, next) {});
        sub.close();

        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('overrideWith uses no-arg sync builder', () {
      var called = 0;
      final p = Provider<int>((_) => 1);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(() {
            called++;
            return 7;
          }),
        ],
      );

      expect(c.read(p), 7);
      c.invalidate(p);
      expect(c.read(p), 7);
      expect(called, 2);

      c.dispose();
    });

    test('overrideWith uses no-arg async builder', () async {
      var called = 0;
      final p = AsyncProvider<int>((_) async => 1);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(() async {
            called++;
            return 8;
          }),
        ],
      );

      expect(await c.read(p.future), 8);
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(await c.read(p.future), 8);
      expect(called, 2);

      c.dispose();
    });

    test('AsyncProvider overrideWithValue injects AsyncValue', () async {
      final p = AsyncProvider<int>((_) async => 1);
      final c = ProviderContainer(
        overrides: [p.overrideWithValue(const AsyncData<int>(7))],
      );

      expect((c.read(p) as AsyncData<int>).value, 7);
      await expectLater(c.read(p.future), completion(7));

      c.dispose();
    });

    test('AsyncProvider overrideWithBuild uses provided builder', () async {
      final p = AsyncProvider<int>((_) async => 1);
      var called = 0;
      final c = ProviderContainer(
        overrides: [
          p.overrideWithBuild((ref, notifier) {
            called++;
            expect(identical(notifier, p), isTrue);
            return const AsyncData<int>(9);
          }),
        ],
      );

      expect((c.read(p) as AsyncData<int>).value, 9);
      await expectLater(c.read(p.future), completion(9));
      expect(called, 1);

      c.dispose();
    });

    test('overrideWithBuild (sync) passes notifier and preserves autoDispose', () {
      fakeAsync((fa) {
        var disposed = 0;
        var called = 0;
        final p = Provider<int>(
          (_) => 1,
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );
        final c = ProviderContainer(
          overrides: [
            p.overrideWithBuild((ref, notifier) {
              called++;
              expect(identical(notifier, p), isTrue);
              ref.onDispose(() => disposed++);
              return 7;
            }),
          ],
        );

        expect(c.read(p), 7);
        expect(called, 1);

        final sub = c.listen<int>(p, (prev, next) {});
        sub.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('notifier reads overridden provider instance', () {
      final p = _CounterProvider();
      final override = _CounterProvider();
      final c = ProviderContainer(
        overrides: [p.overrideWith(override)],
      );

      final _CounterProvider notifier = c.read(p.notifier);
      expect(identical(notifier, override), isTrue);

      c.dispose();
    });

    test('notifier uses matching override for family args only', () {
      final p1 = _FamilyProvider(1);
      final p2 = _FamilyProvider(2);
      final override1 = _FamilyProvider(1);
      final c = ProviderContainer(
        overrides: [p1.overrideWith(override1)],
      );

      final _FamilyProvider n1 = c.read(p1.notifier);
      final _FamilyProvider n2 = c.read(p2.notifier);

      expect(identical(n1, override1), isTrue);
      expect(identical(n2, p2), isTrue);

      c.dispose();
    });

    test('AsyncProvider notifier reads overridden provider instance', () {
      final p = _AsyncFamilyProvider(1);
      final override = _AsyncFamilyProvider(1);
      final c = ProviderContainer(
        overrides: [
          ProviderOverride<AsyncValue<int>>(
            p,
            override,
          ),
        ],
      );

      final _AsyncFamilyProvider notifier = c.read(p.notifier);
      expect(identical(notifier, override), isTrue);

      c.dispose();
    });

    test('refresh/invalidate run against overrides', () async {
      var originalBuilds = 0;
      var overrideBuilds = 0;
      final p = Provider<int>((_) => ++originalBuilds);
      final override = Provider<int>((_) => ++overrideBuilds);
      final c = ProviderContainer(overrides: [p.overrideWith(override)]);

      expect(c.read(p), 1);
      expect(originalBuilds, 0);
      expect(overrideBuilds, 1);

      final v = c.refresh(p);
      expect(v, 2);
      expect(originalBuilds, 0);
      expect(overrideBuilds, 2);

      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(p), 3);
      expect(originalBuilds, 0);
      expect(overrideBuilds, 3);

      c.dispose();
    });

    test('overrideWithValue preserves autoDispose (sync)', () {
      fakeAsync((fa) {
        final observer = _RecordingObserver();
        final p = Provider<int>(
          (_) => 1,
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );
        final c = ProviderContainer(
          observers: [observer],
          overrides: [p.overrideWithValue(2)],
        );

        final sub = c.listen<int>(p, (prev, next) {});
        sub.close();

        fa.elapse(const Duration(milliseconds: 9));
        expect(observer.disposeCount, 0);

        fa.elapse(const Duration(milliseconds: 2));
        expect(observer.disposeCount, 1);

        c.dispose();
      });
    });

    test('overrideWithValue preserves autoDispose (async)', () {
      fakeAsync((fa) {
        final observer = _RecordingObserver();
        final p = AsyncProvider<int>(
          (_) async => 1,
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );
        final c = ProviderContainer(
          observers: [observer],
          overrides: [p.overrideWithValue(const AsyncData<int>(2))],
        );

        final sub = c.listen<AsyncValue<int>>(p, (prev, next) {});
        sub.close();

        fa.elapse(const Duration(milliseconds: 9));
        expect(observer.disposeCount, 0);

        fa.elapse(const Duration(milliseconds: 2));
        expect(observer.disposeCount, 1);

        c.dispose();
      });
    });
  });

  group('AsyncProvider (future)', () {
    test('listen fireImmediately reports loading snapshot', () {
      final p = AsyncProvider<int>(
        (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 1;
        },
      );
      final c = ProviderContainer();
      final events = <AsyncValue<int>?>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add(prev);
        events.add(next);
      }, fireImmediately: true);

      expect(events.length, 2);
      expect(events.first, isNull);
      expect(events.last, isA<AsyncLoading<int>>());

      sub.close();
      c.dispose();
    });

    test('listen fireImmediately uses null previous for AsyncProvider', () async {
      final completer = Completer<int>();
      final p = AsyncProvider<int>((_) => completer.future);
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      }, fireImmediately: true);

      expect(events.length, 1);
      expect(events.first.$1, isNull);
      expect(events.first.$2, isA<AsyncLoading<int>>());

      completer.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(events.length, 2);
      expect(events.last.$1, isA<AsyncLoading<int>>());
      expect(events.last.$2, isA<AsyncData<int>>());

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately uses loading as previous', () async {
      final completer = Completer<int>();
      final p = AsyncProvider<int>((_) => completer.future);
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      });

      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);

      completer.complete(2);
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 1);
      expect(events.first.$1, isA<AsyncLoading<int>>());
      expect(events.first.$2, isA<AsyncData<int>>());
      expect((events.first.$2 as AsyncData<int>).value, 2);

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately keeps previous after first async data', () async {
      var value = 0;
      final p = AsyncProvider<int>((_) async => value);
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      });

      await Future<void>.delayed(Duration.zero);
      expect(events.length, 1);
      expect(events.first.$1, isA<AsyncLoading<int>>());
      expect(events.first.$2, isA<AsyncData<int>>());

      value = 1;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(events.length, 3);
      expect(events[1].$1, isA<AsyncData<int>>());
      expect(events[1].$2, isA<AsyncData<int>>());
      expect((events[1].$2 as AsyncData<int>).isRefreshing, true);
      expect(events[2].$1, isA<AsyncData<int>>());
      expect(events[2].$2, isA<AsyncData<int>>());

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately after AsyncData starts silent and keeps previous', () async {
      var value = 0;
      final p = AsyncProvider<int>((_) async => value);
      final c = ProviderContainer();

      await c.read(p.future);
      expect((c.read(p) as AsyncData<int>).value, 0);

      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];
      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      });

      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);

      value = 1;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 2);
      expect(events.first.$1, isA<AsyncData<int>>());
      expect(events.first.$2, isA<AsyncData<int>>());
      expect((events.first.$2 as AsyncData<int>).isRefreshing, true);

      expect(events.last.$1, isA<AsyncData<int>>());
      expect(events.last.$2, isA<AsyncData<int>>());
      expect((events.last.$2 as AsyncData<int>).value, 1);

      sub.close();
      c.dispose();
    });

    test('listen without fireImmediately uses AsyncError as previous', () async {
      var shouldThrow = true;
      final p = AsyncProvider<int>((_) {
        if (shouldThrow) {
          throw StateError('boom');
        }
        return 1;
      });
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      });

      expect(events, isEmpty);

      shouldThrow = false;
      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 2);
      expect(events.first.$1, isA<AsyncError<int>>());
      expect(events.first.$2, isA<AsyncLoading<int>>());
      expect(events.last.$1, isA<AsyncLoading<int>>());
      expect(events.last.$2, isA<AsyncData<int>>());

      sub.close();
      c.dispose();
    });

    test('sync build returns AsyncData and future completes immediately', () async {
      final p = AsyncProvider<int>((_) => 7);
      final c = ProviderContainer();

      final s0 = c.read(p);
      expect(s0, isA<AsyncData<int>>());
      expect((s0 as AsyncData<int>).value, 7);

      final fut = c.read(p.future);
      expect(fut, completion(7));
      await fut;

      c.dispose();
    });

    test('initial loading then data; future selector completes', () async {
      final p = AsyncProvider<int>(
        (ref) async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 42;
        },
      );

      final c = ProviderContainer();

      // 初期は Loading
      final s0 = c.read(p);
      expect(s0, isA<AsyncLoading<int>>());

      // future selector は完了時に 42
      final fut = c.read(p.future);
      expect(fut, completion(42));

      // 完了後は Data(42)
      await fut;
      final s1 = c.read(p);
      expect(s1, isA<AsyncData<int>>());
      expect((s1 as AsyncData<int>).value, 42);

      c.dispose();
    });

    test('invalidate on unread AsyncProvider ignores initial build', () async {
      var builds = 0;
      final completers = <Completer<int>>[];
      final p = AsyncProvider<int>((_) {
        builds++;
        final completer = Completer<int>();
        completers.add(completer);
        return completer.future;
      });
      final c = ProviderContainer();

      c.invalidate(p);
      expect(builds, 2);

      completers.first.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(p), isA<AsyncLoading<int>>());

      completers.last.complete(2);
      await Future<void>.delayed(Duration.zero);
      final state = c.read(p) as AsyncData<int>;
      expect(state.value, 2);

      c.dispose();
    });

    test('override provides overridden async value', () async {
      final p = AsyncProvider<int>((_) async => 1);
      final c = ProviderContainer(
        overrides: [
          ProviderOverride<AsyncValue<int>>(
            p,
            Provider<AsyncValue<int>>((_) => const AsyncData<int>(7)),
          ),
        ],
      );

      expect(await c.read(p.future), 7);
      expect((c.read(p) as AsyncData<int>).value, 7);
      c.dispose();
    });

    test('future error sets AsyncError and future completes with error', () async {
      final p = AsyncProvider<int>(
        (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          throw StateError('boom');
        },
      );

      final c = ProviderContainer();
      expect(c.read(p), isA<AsyncLoading<int>>());

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));
      final s = c.read(p);
      expect(s, isA<AsyncError<int>>());
      expect((s as AsyncError<int>).error, isA<StateError>());

      c.dispose();
    });

    test('invalidate from error uses previous when available', () async {
      var shouldFail = true;
      final p = AsyncProvider<int>((_) async {
        if (shouldFail) {
          throw StateError('boom');
        }
        return 3;
      });
      final c = ProviderContainer();

      c.read(p);
      await Future<void>.delayed(Duration.zero);
      final err = c.read(p) as AsyncError<int>;
      expect(err.previous, isNull);

      // keepPrevious=true but previous is null -> Loading(previous: null)
      shouldFail = false;
      c.invalidate(p, keepPrevious: true);
      final loading = c.read(p) as AsyncLoading<int>;
      expect(loading.previous, isNull);

      await Future<void>.delayed(Duration.zero);
      expect((c.read(p) as AsyncData<int>).value, 3);

      // Force error again.
      shouldFail = true;
      // keepPrevious=false still carries previous if available.
      c.invalidate(p, keepPrevious: false);
      final loading2 = c.read(p) as AsyncLoading<int>;
      expect(loading2.previous, 3);
      await Future<void>.delayed(Duration.zero);
      final err2 = c.read(p) as AsyncError<int>;
      expect(err2.previous, 3);

      c.dispose();
    });

    test('invalidate after AsyncError does not keep previous', () async {
      var shouldFail = false;
      var count = 0;
      final p = AsyncProvider<int>((_) {
        if (shouldFail) {
          throw StateError('boom');
        }
        return ++count;
      });
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];
      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      }, fireImmediately: true);

      expect(events.length, 1);
      expect(events.first.$2, isA<AsyncData<int>>());

      // Transition to AsyncError with previous preserved from AsyncData.
      shouldFail = true;
      c.invalidate(p, keepPrevious: true);
      await Future<void>.delayed(Duration.zero);
      expect(events.length, 3);
      expect(events[1].$2, isA<AsyncData<int>>());
      expect((events[1].$2 as AsyncData<int>).isRefreshing, true);
      expect(events.last.$2, isA<AsyncError<int>>());
      expect((events.last.$2 as AsyncError<int>).previous, 1);

      // While in AsyncError, invalidate should not keep previous.
      events.clear();
      shouldFail = false;
      c.invalidate(p, keepPrevious: true);
      await Future<void>.delayed(Duration.zero);

      expect(events.length, 2);
      expect(events.first.$2, isA<AsyncLoading<int>>());
      expect((events.first.$2 as AsyncLoading<int>).previous, isNull);
      expect(events.last.$2, isA<AsyncData<int>>());
      expect((events.last.$2 as AsyncData<int>).value, 2);

      sub.close();
      c.dispose();
    });

    test('sync throw sets AsyncError without passing through loading', () async {
      final p = AsyncProvider<int>((_) {
        throw StateError('boom');
      });
      final c = ProviderContainer();

      final s = c.read(p);
      expect(s, isA<AsyncError<int>>());
      expect((s as AsyncError<int>).error, isA<StateError>());

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));

      c.dispose();
    });

    test('initial error has null previous', () async {
      final p = AsyncProvider<int>((_) async {
        throw StateError('boom');
      });
      final c = ProviderContainer();

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));
      final s = c.read(p);
      expect(s, isA<AsyncError<int>>());
      expect((s as AsyncError<int>).previous, isNull);

      c.dispose();
    });

    test('listen fireImmediately reports initial AsyncError', () async {
      final p = AsyncProvider<int>((_) {
        throw StateError('boom');
      });
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      }, fireImmediately: true);

      expect(events.length, 1);
      expect(events.first.$1, isNull);
      expect(events.first.$2, isA<AsyncError<int>>());

      sub.close();
      c.dispose();
    });

    test('fireImmediately reports loading then error transition', () async {
      final p = AsyncProvider<int>((_) async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('boom');
      });
      final c = ProviderContainer();
      final events = <(AsyncValue<int>?, AsyncValue<int>)>[];

      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {
        events.add((prev, next));
      }, fireImmediately: true);

      expect(events.length, 1);
      expect(events.first.$1, isNull);
      expect(events.first.$2, isA<AsyncLoading<int>>());

      await Future<void>.delayed(Duration.zero);
      expect(events.length, 2);
      expect(events.last.$1, isA<AsyncLoading<int>>());
      expect(events.last.$2, isA<AsyncError<int>>());

      sub.close();
      c.dispose();
    });

    test('refreshValue keepPrevious=true / false', () async {
      var count = 0;
      final p = AsyncProvider<int>(
        (ref) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return ++count;
        },
      );
      final c = ProviderContainer();

      // 初回 fetch
      await c.read(p.future); // 1
      expect((c.read(p) as AsyncData<int>).value, 1);

      // keepPrevious=true → Refreshingで前値を抱えたまま
      final f1 = c.refreshValue(p, keepPrevious: true);
      final s1 = c.read(p);
      expect(s1, isA<AsyncData<int>>());
      expect((s1 as AsyncData<int>).isRefreshing, true);
      expect(s1.value, 1);
      final v1 = await f1;
      expect(v1, 2);
      expect((c.read(p) as AsyncData<int>).value, 2);

      // keepPrevious=false → Loadingに戻る
      final f2 = c.refreshValue(p, keepPrevious: false);
      final s2 = c.read(p);
      expect(s2, isA<AsyncLoading<int>>());
      final v2 = await f2;
      expect(v2, 3);
      expect((c.read(p) as AsyncData<int>).value, 3);

      c.dispose();
    });

    test('refreshValue on unread AsyncProvider uses latest build', () async {
      var builds = 0;
      final completers = <Completer<int>>[];
      final p = AsyncProvider<int>((_) {
        builds++;
        final completer = Completer<int>();
        completers.add(completer);
        return completer.future;
      });
      final c = ProviderContainer();

      final future = c.refreshValue(p, keepPrevious: true);
      expect(builds, 2);

      completers.first.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(p), isA<AsyncLoading<int>>());

      completers.last.complete(2);
      expect(await future, 2);
      await Future<void>.delayed(Duration.zero);
      final state = c.read(p) as AsyncData<int>;
      expect(state.value, 2);

      c.dispose();
    });

    test('refreshValue keepPrevious ties future to latest refresh', () async {
      var buildCount = 0;
      final completers = <Completer<int>>[];
      final p = AsyncProvider<int>(
        (ref) {
          buildCount++;
          if (buildCount == 1) return 0;
          final completer = Completer<int>();
          completers.add(completer);
          return completer.future;
        },
      );
      final c = ProviderContainer();

      expect((c.read(p) as AsyncData<int>).value, 0);

      final f1 = c.refreshValue(p, keepPrevious: true);
      final f2 = c.refreshValue(p, keepPrevious: true);
      final latest = c.read(p.future);

      completers[1].complete(2);
      expect(await latest, 2);
      expect((c.read(p) as AsyncData<int>).value, 2);

      completers[0].complete(1);
      await Future<void>.delayed(Duration.zero);
      expect((c.read(p) as AsyncData<int>).value, 2);

      expect(await f2, 2);
      expect(await f1, 1);

      c.dispose();
    });

    test('isRefreshing keeps previous and future waits for fresh data', () async {
      var built = 0;
      final completer = Completer<int>();
      final p = AsyncProvider<int>(
        (ref) {
          built++;
          if (built == 1) return 1;
          return completer.future;
        },
      );
      final c = ProviderContainer();

      final s0 = c.read(p) as AsyncData<int>;
      expect(s0.value, 1);

      c.invalidate(p, keepPrevious: true);
      final s1 = c.read(p) as AsyncData<int>;
      expect(s1.isRefreshing, true);
      expect(s1.value, 1);

      final f = c.read(p.future);
      var completed = false;
      f.then((_) => completed = true);
      await Future<void>.delayed(Duration.zero);
      expect(completed, false);

      completer.complete(2);
      expect(await f, 2);

      final s2 = c.read(p) as AsyncData<int>;
      expect(s2.isRefreshing, false);
      expect(s2.value, 2);

      c.dispose();
    });

    test('refreshValue error keeps previous and reports providerDidFail', () async {
      var built = 0;
      final p = AsyncProvider<int>(
        (_) async {
          built++;
          if (built == 1) return 1;
          throw StateError('boom');
        },
      );
      final observer = _RecordingObserver();
      final c = ProviderContainer(observers: [observer]);

      await c.read(p.future);
      expect((c.read(p) as AsyncData<int>).value, 1);

      await expectLater(
        c.refreshValue(p, keepPrevious: true),
        throwsA(isA<StateError>()),
      );

      final s = c.read(p);
      expect(s, isA<AsyncError<int>>());
      expect((s as AsyncError<int>).previous, 1);
      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, p), isTrue);

      c.dispose();
    });

    test('future selector completes with error from current AsyncError', () async {
      final p = AsyncProvider<int>((_) async {
        throw StateError('boom');
      });
      final c = ProviderContainer();

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));
      expect(c.read(p), isA<AsyncError<int>>());

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));

      c.dispose();
    });

    test('autoDispose: watcher=0 delay disposes and re-listen rebuilds', () {
      fakeAsync((fa) {
        var built = 0;
        var disposed = 0;
        final p = AsyncProvider<int>(
          (ref) {
            built++;
            ref.onDispose(() => disposed++);
            return built;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 50),
        );

        final c = ProviderContainer();
        final sub = c.listen<AsyncValue<int>>(p, (prev, next) {});
        sub.close();

        expect(disposed, 0);
        fa.elapse(const Duration(milliseconds: 49));
        expect(disposed, 0);

        fa.elapse(const Duration(milliseconds: 2));
        expect(disposed, 1);

        final sub2 = c.listen<AsyncValue<int>>(p, (prev, next) {});
        expect(built, 2);

        sub2.close();
        c.dispose();
      });
    });

    test('autoDispose: read only schedules delayed dispose', () {
      fakeAsync((fa) {
        var built = 0;
        var disposed = 0;
        final p = AsyncProvider<int>(
          (ref) {
            built++;
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        expect(c.read(p), isA<AsyncData<int>>());
        expect(built, 1);
        expect(disposed, 0);

        fa.elapse(const Duration(milliseconds: 9));
        expect(disposed, 0);

        fa.elapse(const Duration(milliseconds: 2));
        expect(disposed, 1);

        expect(c.read(p), isA<AsyncData<int>>());
        expect(built, 2);

        c.dispose();
      });
    });

    test('autoDispose: keepAlive prevents disposal until link closes', () {
      fakeAsync((fa) {
        var disposed = 0;
        late KeepAliveLink link;
        final p = AsyncProvider<int>(
          (ref) {
            link = ref.keepAlive();
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        expect(c.read(p), isA<AsyncData<int>>());

        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 0);

        link.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(disposed, 1);

        c.dispose();
      });
    });

    test('autoDisposeDelay zero disposes immediately after listen close', () {
      fakeAsync((fa) {
        var disposed = 0;
        final p = AsyncProvider<int>(
          (ref) {
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final c = ProviderContainer();

        final sub = c.listen<AsyncValue<int>>(p, (prev, next) {});
        sub.close();

        fa.elapse(Duration.zero);
        expect(disposed, 1);

        c.dispose();
      });
    });
  });

  group('AsyncProvider (stream emit + strict dispose)', () {
    test('emit updates; invalidate cancels and rebinds', () async {
      // Stream を外から操作できるように保持
      final controllers = <StreamController<int>>[];
      var disposed = 0;

      final p = AsyncProvider<int>(
        (ref) {
          final ctrl = StreamController<int>();
          controllers.add(ctrl);
          ref.onDispose(() {
            disposed++;
            // 安全のため close
            unawaited(ctrl.close());
          });
          ref.emit(ctrl.stream);
          // 初期値（同期）を返すことで Loading を避ける
          return 0;
        },
      );

      final c = ProviderContainer();
      final vals = <int?>[];

      final cancel = c.listen<AsyncValue<int>>(p, (_, s) {
        vals.add(s.valueOrNull);
      });

      // 初期値は listen で通知されない（Riverpod互換）
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(vals, isEmpty);

      // emit(1)
      controllers.last.add(1);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(vals.last, 1);

      // invalidate → 古いstream購読は解放される（onDisposeも呼ばれる）
      c.invalidate(p, keepPrevious: true);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(disposed, greaterThanOrEqualTo(1));

      // 新しい stream に emit(7)
      controllers.last.add(7);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(vals.last, 7);

      cancel.close();
      c.dispose();
    });

    test('emit can rebind after stream closes', () async {
      final p = AsyncProvider<int>((_) => 0);
      final token = p.mutation<void>(#reemit);
      final c = ProviderContainer();
      final values = <int?>[];

      c.read(p);
      final sub = c.listen<AsyncValue<int>>(p, (_, next) {
        values.add(next.valueOrNull);
      });

      Call<void, AsyncValue<int>> reemit() => p.mutate(token, (ref) async {
        final ctrl1 = StreamController<int>();
        ref.emit(ctrl1.stream);
        ctrl1.add(1);
        await ctrl1.close();
        await Future<void>.delayed(Duration.zero);

        final ctrl2 = StreamController<int>();
        ref.emit(ctrl2.stream);
        ctrl2.add(2);
        await ctrl2.close();
        await Future<void>.delayed(Duration.zero);
      });

      await c.invoke(reemit());
      await Future<void>.delayed(Duration.zero);

      expect(values.contains(1), isTrue);
      expect(values.last, 2);

      sub.close();
      c.dispose();
    });

    test('emit error keeps previous data', () async {
      final ctrl = StreamController<int>();
      final p = AsyncProvider<int>(
        (ref) {
          ref.emit(ctrl.stream);
          return 0;
        },
      );
      final c = ProviderContainer();

      expect((c.read(p) as AsyncData<int>).value, 0);
      ctrl.add(2);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect((c.read(p) as AsyncData<int>).value, 2);

      ctrl.addError(ArgumentError('bad'));
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final s = c.read(p);
      expect(s, isA<AsyncError<int>>());
      expect((s as AsyncError<int>).previous, 2);

      await ctrl.close();
      c.dispose();
    });

    test('emit continues after error (cancelOnError=false)', () async {
      final ctrl = StreamController<int>();
      final p = AsyncProvider<int>(
        (ref) {
          ref.emit(ctrl.stream);
          return 0;
        },
      );
      final c = ProviderContainer();
      final values = <int?>[];

      final sub = c.listen<AsyncValue<int>>(p, (_, next) {
        values.add(next.valueOrNull);
      });

      await Future<void>.delayed(Duration.zero);
      expect(values, isEmpty);

      ctrl.add(1);
      await Future<void>.delayed(Duration.zero);
      expect(values.last, 1);

      ctrl.addError(StateError('boom'));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(p), isA<AsyncError<int>>());

      ctrl.add(2);
      await Future<void>.delayed(Duration.zero);
      expect(values.last, 2);

      sub.close();
      await ctrl.close();
      c.dispose();
    });

    test('invalidate keepPrevious=false returns to loading', () async {
      final controllers = <StreamController<int>>[];
      final completer = Completer<int>();
      var buildCount = 0;

      final p = AsyncProvider<int>((ref) {
        buildCount++;
        final ctrl = StreamController<int>();
        controllers.add(ctrl);
        ref.onDispose(() => unawaited(ctrl.close()));
        ref.emit(ctrl.stream);
        if (buildCount == 1) {
          return 0;
        }
        return completer.future;
      });

      final c = ProviderContainer();

      expect((c.read(p) as AsyncData<int>).value, 0);
      controllers.last.add(5);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect((c.read(p) as AsyncData<int>).value, 5);

      c.invalidate(p, keepPrevious: false);
      final loading = c.read(p) as AsyncLoading<int>;
      expect(loading.previous, 5);

      completer.complete(9);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect((c.read(p) as AsyncData<int>).value, 9);

      c.dispose();
    });

    test('emit replaces stream and old stream events are ignored', () async {
      final controllers = <StreamController<int>>[];
      final p = AsyncProvider<int>(
        (ref) {
          final ctrl = StreamController<int>();
          controllers.add(ctrl);
          ref.onDispose(() => unawaited(ctrl.close()));
          ref.emit(ctrl.stream);
          return 0;
        },
      );
      final c = ProviderContainer();
      final values = <int?>[];
      final sub = c.listen<AsyncValue<int>>(p, (_, next) {
        values.add(next.valueOrNull);
      });

      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values, isEmpty);

      controllers.last.add(1);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values.last, 1);

      // Replace stream by invalidating; new controller is created.
      c.invalidate(p, keepPrevious: true);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(controllers.length, 2);

      expect(() => controllers.first.add(9), throwsA(isA<StateError>()));
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values.last, 0);

      controllers.last.add(2);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values.last, 2);

      sub.close();
      c.dispose();
    });

    test('emit called twice in same build keeps only last stream', () async {
      final controllers = <StreamController<int>>[];
      var cancels = 0;
      final p = AsyncProvider<int>(
        (ref) {
          final ctrl1 = StreamController<int>(onCancel: () => cancels++);
          final ctrl2 = StreamController<int>();
          controllers
            ..add(ctrl1)
            ..add(ctrl2);
          ref.onDispose(() {
            unawaited(ctrl1.close());
            unawaited(ctrl2.close());
          });
          ref.emit(ctrl1.stream);
          ref.emit(ctrl2.stream);
          return 0;
        },
      );
      final c = ProviderContainer();
      final values = <int?>[];
      final sub = c.listen<AsyncValue<int>>(p, (_, next) {
        values.add(next.valueOrNull);
      });

      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values, isEmpty);

      await Future<void>.delayed(Duration.zero);
      expect(cancels, 1);

      controllers[0].add(1);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values, isEmpty);

      controllers[1].add(2);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(values.last, 2);

      sub.close();
      c.dispose();
    });

    test('refreshValue keepPrevious keeps refreshing until emit updates', () async {
      final controllers = <StreamController<int>>[];
      final completer = Completer<int>();
      var buildCount = 0;

      final p = AsyncProvider<int>((ref) {
        buildCount++;
        final ctrl = StreamController<int>();
        controllers.add(ctrl);
        ref.onDispose(() => unawaited(ctrl.close()));
        ref.emit(ctrl.stream);
        if (buildCount == 1) {
          return 0;
        }
        return completer.future;
      });

      final c = ProviderContainer();
      expect((c.read(p) as AsyncData<int>).value, 0);

      final f = c.refreshValue(p, keepPrevious: true);
      final s1 = c.read(p) as AsyncData<int>;
      expect(s1.isRefreshing, true);
      expect(s1.value, 0);

      controllers.last.add(5);
      await Future<void>.delayed(Duration.zero);
      final s2 = c.read(p) as AsyncData<int>;
      expect(s2.value, 5);
      expect(s2.isRefreshing, false);

      completer.complete(9);
      await f;
      expect((c.read(p) as AsyncData<int>).value, 9);

      c.dispose();
    });

    test('invalidate ignores stale future completion', () async {
      final completers = <Completer<int>>[];
      var builds = 0;
      final p = AsyncProvider<int>(
        (_) {
          builds++;
          final completer = Completer<int>();
          completers.add(completer);
          return completer.future;
        },
      );
      final c = ProviderContainer();

      c.read(p);
      await Future<void>.delayed(Duration.zero);
      expect(builds, 1);

      c.invalidate(p);
      await Future<void>.delayed(Duration.zero);
      expect(builds, 2);

      completers[0].complete(1);
      await Future<void>.delayed(Duration.zero);
      final firstState = c.read(p);
      expect(firstState, isA<AsyncLoading<int>>());

      completers[1].complete(2);
      await Future<void>.delayed(Duration.zero);
      final finalState = c.read(p) as AsyncData<int>;
      expect(finalState.value, 2);

      c.dispose();
    });
  });

  group('Ref.emit', () {
    test('throws StateError outside AsyncProvider', () {
      final p = Provider<int>((ref) {
        ref.emit(Stream<int>.value(1));
        return 0;
      });
      final c = ProviderContainer();

      expect(() => c.read(p), throwsA(isA<StateError>()));

      c.dispose();
    });

    test('throws CancelledMutation when emit after cancelled', () async {
      final p = AsyncProvider<int>((_) => 0);
      final token = p.mutation<void>(#emitCancel);

      Call<void, AsyncValue<int>> emitAfter(Duration delay) =>
          p.mutate(token, (ref) async {
        await Future<void>.delayed(delay);
        ref.emit(Stream<int>.value(1));
      }, concurrency: Concurrency.restart);

      final c = ProviderContainer();
      c.read(p); // ensure node exists

      final f1 = c.invoke(emitAfter(const Duration(milliseconds: 30)));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(emitAfter(const Duration(milliseconds: 5)));

      await expectLater(f1, throwsA(isA<CancelledMutation>()));
      await f2;

      c.dispose();
    });

    test('emit keeps throwing CancelledMutation after cancellation', () async {
      final p = AsyncProvider<int>((_) => 0);
      final token = p.mutation<void>(#emitCancelRepeat);
      final errors = <Object>[];

      Call<void, AsyncValue<int>> emitTwiceAfter(Duration delay) =>
          p.mutate(token, (ref) async {
        await Future<void>.delayed(delay);
        try {
          ref.emit(Stream<int>.value(1));
        } catch (e) {
          errors.add(e);
        }
        try {
          ref.emit(Stream<int>.value(2));
        } catch (e) {
          errors.add(e);
        }
        if (errors.isNotEmpty) {
          throw errors.first;
        }
      }, concurrency: Concurrency.restart);

      final c = ProviderContainer();
      c.read(p);

      final f1 = c.invoke(emitTwiceAfter(const Duration(milliseconds: 30)));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(emitTwiceAfter(const Duration(milliseconds: 5)));

      await expectLater(f1, throwsA(isA<CancelledMutation>()));
      await f2;

      expect(errors.length, 2);
      expect(errors.every((e) => e is CancelledMutation), isTrue);

      c.dispose();
    });
  });

  group('Ref cancellation', () {
    test('isCancelled and checkCancelled reflect restart cancellation', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<void>(#cancelRef);
      final events = <String>[];

      Call<void, int> slow() => p.mutate(token, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        events.add('slow:${ref.isCancelled}');
        try {
          ref.checkCancelled();
          events.add('slow-check:ok');
        } catch (e) {
          events.add('slow-check:${e.runtimeType}');
          rethrow;
        }
      }, concurrency: Concurrency.restart);

      Call<void, int> fast() => p.mutate(token, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        events.add('fast:${ref.isCancelled}');
        ref.checkCancelled();
        events.add('fast-check:ok');
      }, concurrency: Concurrency.restart);

      final c = ProviderContainer();
      c.read(p);

      final f1 = c.invoke(slow());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(fast());

      await expectLater(f1, throwsA(isA<CancelledMutation>()));
      await f2;

      expect(events, contains('slow:true'));
      expect(
        events.any((e) => e.startsWith('slow-check:CancelledMutation')),
        isTrue,
      );
      expect(events, contains('fast:false'));
      expect(events, contains('fast-check:ok'));

      c.dispose();
    });
  });

  group('onDispose buffering during build', () {
    test('sync Provider: onDispose registered before node is created', () {
      var disposed = 0;
      final p = Provider<int>(
        (ref) {
          // ノード登録前に onDispose を呼ぶ
          ref.onDispose(() => disposed++);
          return 123;
        },
      );
      final c = ProviderContainer();
      expect(c.read(p), 123);
      // invalidate で onDispose が発火
      c.invalidate(p);
      expect(disposed, 1);
      c.dispose();
    });
  });

  group('Ref.mounted', () {
    test('mounted turns false when onDispose fires', () {
      Ref<int>? captured;
      bool? mountedAtDispose;
      final p = Provider<int>(
        (ref) {
          captured ??= ref;
          ref.onDispose(() {
            mountedAtDispose = ref.mounted;
          });
          return 1;
        },
      );

      final c = ProviderContainer();
      expect(c.read(p), 1);
      expect(captured?.mounted, true);

      c.invalidate(p);
      expect(mountedAtDispose, false);
      expect(captured?.mounted, false);

      c.dispose();
    });

    test('mounted turns false when container disposes', () {
      Ref<int>? captured;
      final p = Provider<int>((ref) {
        captured ??= ref;
        return 1;
      });

      final c = ProviderContainer();
      expect(c.read(p), 1);
      expect(captured?.mounted, true);

      c.dispose();
      expect(captured?.mounted, false);
    });
  });

  group('Ref.state', () {
    test('state write triggers dependent rebuild', () async {
      final owner = Provider<int>((_) => 0);
      final dep = Provider<int>((ref) => ref.watch(owner) + 1);
      final token = owner.mutation<int>(#set);

      Call<int, int> setTo(int value) => owner.mutate(token, (ref) async {
        ref.state = value;
        return value;
      });

      final c = ProviderContainer();
      expect(c.read(dep), 1);

      await c.invoke(setTo(41));
      await Future<void>.delayed(Duration.zero);

      expect(c.read(dep), 42);

      c.dispose();
    });

    test('state write inside AsyncProvider notifies listeners', () async {
      final p = AsyncProvider<int>((ref) async {
        await Future<void>.delayed(Duration.zero);
        ref.state = const AsyncData<int>(1);
        return 2;
      });
      final c = ProviderContainer();
      final updates = <AsyncValue<int>>[];

      final sub = c.listen<AsyncValue<int>>(p, (_, next) {
        updates.add(next);
      }, fireImmediately: true);

      expect(updates.length, 1);
      expect(updates.first, isA<AsyncLoading<int>>());

      await Future<void>.delayed(Duration.zero);
      expect(
        updates.any(
          (e) => e is AsyncData<int> && e.value == 1,
        ),
        isTrue,
      );

      await c.read(p.future);
      await Future<void>.delayed(Duration.zero);

      final last = updates.last;
      expect(last, isA<AsyncData<int>>());
      expect((last as AsyncData<int>).value, 2);

      sub.close();
      c.dispose();
    });
  });

  group('Ref.cache', () {
    test('cacheSet stores and cache reads within container', () {
      const key = 'message';
      var builds = 0;
      final p = Provider<String>((ref) {
        builds++;
        final cached = ref.cache<String>(key);
        if (cached != null) {
          return cached;
        }
        ref.cacheSet<String>(key, 'hello');
        return 'hello';
      });

      final c = ProviderContainer();
      expect(c.read(p), 'hello');
      expect(c.read(p), 'hello');
      expect(builds, 1);

      c.invalidate(p);
      expect(c.read(p), 'hello');
      expect(builds, 2);

      c.dispose();
    });

    test('cache is container-scoped and does not survive dispose', () {
      const key = 'message';
      var builds = 0;
      final p = Provider<String>((ref) {
        builds++;
        final cached = ref.cache<String>(key);
        if (cached != null) {
          return cached;
        }
        ref.cacheSet<String>(key, 'v$builds');
        return 'v$builds';
      });

      final c1 = ProviderContainer();
      expect(c1.read(p), 'v1');
      expect(c1.read(p), 'v1');

      final c2 = ProviderContainer();
      expect(c2.read(p), 'v2');

      c1.dispose();
      final c3 = ProviderContainer();
      expect(c3.read(p), 'v3');

      c2.dispose();
      c3.dispose();
    });
  });

  group('Scope', () {
    test('getScope returns injected value', () {
      final token = Scope<String>.required('message');
      final c = ProviderContainer(
        overrides: [token.overrideWithValue('hello')],
      );
      expect(c.getScope(token), 'hello');
      c.dispose();
    });

    test('getScope throws when missing', () {
      final token = Scope<String>.required('missing');
      final c = ProviderContainer();
      expect(() => c.getScope(token), throwsA(isA<StateError>()));
      c.dispose();
    });

    test('override order uses last value', () {
      final token = Scope<String>.required('order');
      final c = ProviderContainer(
        overrides: [
          token.overrideWithValue('first'),
          token.overrideWithValue('second'),
        ],
      );
      expect(c.getScope(token), 'second');
      c.dispose();
    });
  });

  group('ProviderKey args hashing', () {
    test('null args and non-null args create distinct keys', () {
      final p1 = Provider<int>((_) => 0);
      final p2 = _ArgsProvider(const {}, const []);

      expect(p1.key, isNot(p2.key));
    });

    test('Map args order does not affect key; List order does', () {
      final p1 = _ArgsProvider({'a': 1, 'b': 2}, [1, 2]);
      final p2 = _ArgsProvider({'b': 2, 'a': 1}, [1, 2]);
      final p3 = _ArgsProvider({'a': 1, 'b': 2}, [2, 1]);

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });

    test('Record positional args hash by values', () {
      final p1 = _RecordPositionalProvider((1, 2));
      final p2 = _RecordPositionalProvider((1, 2));
      final p3 = _RecordPositionalProvider((2, 1));

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });

    test('Record named args use record hash (order does not affect key)', () {
      final p1 = _RecordNamedProvider((a: 1, b: 2));
      final p2 = _RecordNamedProvider((b: 2, a: 1));
      final p3 = _RecordNamedProvider((a: 1, b: 3));

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });

    test('Record empty uses record hash and stays stable', () {
      final p1 = _RecordEmptyProvider(());
      final p2 = _RecordEmptyProvider(());

      expect(p1.key, p2.key);
    });

    test('Record with more than 12 positional fields falls back to record hash', () {
      final record = (
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
      );
      final p1 = _RecordPositionalProvider(record);
      final p2 = _RecordPositionalProvider(record);

      expect(p1.key, p2.key);
    });

    test('Record mixed named/positional uses record hash', () {
      final p1 = _RecordMixedProvider((1, a: 2));
      final p2 = _RecordMixedProvider((1, a: 2));
      final p3 = _RecordMixedProvider((1, a: 3));

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });

    test('Map with non-string keys uses stable hash', () {
      final p1 = _ArgsProvider({2: 1, 1: 2}, [1, 2]);
      final p2 = _ArgsProvider({1: 2, 2: 1}, [1, 2]);
      final p3 = _ArgsProvider({1: 2, 2: 2}, [1, 2]);

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });

    test('nested args hash stays stable across ordering and copies', () {
      final nested1 = {
        'list': [
          {'a': 1, 'b': [2, 3]},
          (4, 5),
        ],
        'map': {
          'x': {'y': 9, 'z': [10]},
        },
      };
      final nested2 = {
        'map': {
          'x': {'z': [10], 'y': 9},
        },
        'list': [
          {'b': [2, 3], 'a': 1},
          (4, 5),
        ],
      };
      final nested3 = {
        'list': [
          {'a': 1, 'b': [2, 4]},
          (4, 5),
        ],
        'map': {
          'x': {'y': 9, 'z': [10]},
        },
      };

      final p1 = _ArgsProvider(nested1, [1, 2]);
      final p2 = _ArgsProvider(nested2, [1, 2]);
      final p3 = _ArgsProvider(nested3, [1, 2]);

      expect(p1.key, p2.key);
      expect(p1.key, isNot(p3.key));
    });
  });

  group('family args (node identity & overrides)', () {
    test('same args share the same Provider node', () {
      _FamilyProvider.builds.clear();
      final p1 = _FamilyProvider(1);
      final p2 = _FamilyProvider(1);
      final c = ProviderContainer();

      expect(c.read(p1), 1);
      expect(_FamilyProvider.builds[1], 1);

      expect(c.read(p2), 1);
      expect(_FamilyProvider.builds[1], 1);

      c.dispose();
    });

    test('different args keep Provider nodes isolated', () {
      _FamilyProvider.builds.clear();
      final p1 = _FamilyProvider(1);
      final p2 = _FamilyProvider(2);
      final c = ProviderContainer();

      expect(c.read(p1), 1);
      expect(c.read(p2), 2);
      expect(_FamilyProvider.builds[1], 1);
      expect(_FamilyProvider.builds[2], 1);

      c.invalidate(p1);
      expect(_FamilyProvider.builds[1], 2);
      expect(_FamilyProvider.builds[2], 1);

      c.dispose();
    });

    test('override applies to same-args Provider instances only', () {
      _FamilyProvider.builds.clear();
      final p1 = _FamilyProvider(1);
      final p1b = _FamilyProvider(1);
      final p2 = _FamilyProvider(2);
      final c = ProviderContainer(
        overrides: [p1.overrideWithValue(10)],
      );

      expect(c.read(p1), 10);
      expect(c.read(p1b), 10);
      expect(c.read(p2), 2);
      expect(_FamilyProvider.builds[1], isNull);
      expect(_FamilyProvider.builds[2], 1);

      c.dispose();
    });

    test('same args share the same AsyncProvider node', () async {
      _AsyncFamilyProvider.builds.clear();
      final p1 = _AsyncFamilyProvider(1);
      final p2 = _AsyncFamilyProvider(1);
      final c = ProviderContainer();

      expect((c.read(p1) as AsyncData<int>).value, 1);
      expect(_AsyncFamilyProvider.builds[1], 1);

      expect((c.read(p2) as AsyncData<int>).value, 1);
      expect(_AsyncFamilyProvider.builds[1], 1);

      c.dispose();
    });

    test('override applies to same-args AsyncProvider instances only', () {
      _AsyncFamilyProvider.builds.clear();
      final p1 = _AsyncFamilyProvider(1);
      final p1b = _AsyncFamilyProvider(1);
      final p2 = _AsyncFamilyProvider(2);
      final c = ProviderContainer(
        overrides: [
          ProviderOverride<AsyncValue<int>>(
            p1,
            Provider<AsyncValue<int>>((_) => const AsyncData<int>(10)),
          ),
        ],
      );

      expect((c.read(p1) as AsyncData<int>).value, 10);
      expect((c.read(p1b) as AsyncData<int>).value, 10);
      expect((c.read(p2) as AsyncData<int>).value, 2);
      expect(_AsyncFamilyProvider.builds[1], isNull);
      expect(_AsyncFamilyProvider.builds[2], 1);

      c.dispose();
    });
  });

  group('ProviderObserver', () {
    test('reports add/update/dispose for autoDispose provider', () {
      fakeAsync((fa) {
        final observer = _RecordingObserver();
        var counter = 0;
        final p = Provider<int>(
          (ref) => ++counter,
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer(observers: [observer]);
        final sub = c.listen<int>(p, (_, _) {});

        expect(observer.adds, [1]);
        expect(observer.updates, isEmpty);

        c.invalidate(p);
        fa.flushMicrotasks();
        expect(observer.updates, ['1->2']);

        sub.close();
        fa.elapse(const Duration(milliseconds: 11));
        expect(observer.disposeCount, 1);

        c.dispose();
      });
    });

    test('dispose notifies mutation token autoDispose', () {
      fakeAsync((fa) {
        final observer = _RecordingObserver();
        final p = Provider<int>((_) => 0);
        final token = p.mutation<int>(#disposeToken);
        final c = ProviderContainer(observers: [observer]);

        final sub = c.listen<MutationState<int>>(token, (prev, next) {});
        expect(observer.adds.length, 1);

        sub.close();
        fa.elapse(Duration.zero);

        expect(observer.disposeCount, 1);

        c.dispose();
      });
    });

    test('dispose notifies all providers', () {
      final observer = _RecordingObserver();
      final p1 = Provider<int>((_) => 1);
      final p2 = Provider<int>((_) => 2);
      final c = ProviderContainer(observers: [observer]);

      expect(c.read(p1), 1);
      expect(c.read(p2), 2);
      expect(observer.adds, [1, 2]);

      c.dispose();
      expect(observer.disposeCount, 2);
    });

    test('invalidate dependency triggers dependent update notification', () async {
      final observer = _RecordingObserver();
      var base = 0;
      final a = Provider<int>((_) => base);
      final b = Provider<int>((ref) => ref.watch(a) + 1);
      final c = ProviderContainer(observers: [observer]);

      expect(c.read(b), 1);
      expect(observer.adds, [0, 1]);
      expect(observer.updates, isEmpty);

      final sub = c.listen<int>(b, (_, _) {});
      base = 41;
      c.invalidate(a);
      await Future<void>.delayed(Duration.zero);

      expect(observer.updates, ['1->42']);
      sub.close();
      c.dispose();
    });

    test('override provider is reported in didAddProvider', () {
      final observer = _RecordingObserver();
      final original = Provider<int>((_) => 1);
      final override = Provider<int>((_) => 7);
      final c = ProviderContainer(
        observers: [observer],
        overrides: [original.overrideWith(override)],
      );

      expect(c.read(original), 7);
      expect(observer.adds, [7]);

      c.dispose();
    });

    test('didAddProvider reports last override value', () {
      final observer = _RecordingObserver();
      final original = Provider<int>((_) => 0);
      final override1 = Provider<int>((_) => 1);
      final override2 = Provider<int>((_) => 2);
      final c = ProviderContainer(
        observers: [observer],
        overrides: [
          original.overrideWith(override1),
          original.overrideWith(override2),
        ],
      );

      expect(c.read(original), 2);
      expect(observer.adds, [2]);

      c.dispose();
    });

    test('providerDidFail reports AsyncProvider errors', () async {
      final observer = _RecordingObserver();
      final p = AsyncProvider<int>((_) async {
        throw StateError('boom');
      });
      final c = ProviderContainer(observers: [observer]);

      await expectLater(c.read(p.future), throwsA(isA<StateError>()));
      await Future<void>.delayed(Duration.zero);

      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, p), isTrue);
      expect(observer.fails.single.error, isA<StateError>());

      c.dispose();
    });

    test('providerDidFail reports mutation errors', () async {
      final observer = _RecordingObserver();
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#fail);
      final c = ProviderContainer(observers: [observer]);

      Call<int, int> fail() => p.mutate(token, (_) async {
        throw StateError('bad');
      });

      await expectLater(c.invoke(fail()), throwsA(isA<StateError>()));
      await Future<void>.delayed(Duration.zero);

      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, token), isTrue);
      expect(observer.fails.single.error, isA<StateError>());

      c.dispose();
    });

    test('providerDidFail does not report sync Provider build errors', () {
      final observer = _RecordingObserver();
      var shouldThrow = true;
      final p = Provider<int>((_) {
        if (shouldThrow) {
          throw StateError('boom');
        }
        return 1;
      });
      final c = ProviderContainer(observers: [observer]);

      expect(() => c.read(p), throwsA(isA<StateError>()));
      expect(observer.fails, isEmpty);

      shouldThrow = false;
      expect(c.read(p), 1);

      shouldThrow = true;
      expect(() => c.invalidate(p), throwsA(isA<StateError>()));
      expect(observer.fails, isEmpty);

      c.dispose();
    });

    test('async updates report loading/data/refreshing/error transitions', () async {
      final observer = _UpdateObserver();
      final completer = Completer<int>();
      var builds = 0;
      final p = AsyncProvider<int>((_) {
        builds++;
        if (builds == 1) return completer.future;
        throw StateError('boom');
      });
      final c = ProviderContainer(observers: [observer]);
      final sub = c.listen<AsyncValue<int>>(p, (prev, next) {});

      expect(observer.updates, isEmpty);

      completer.complete(1);
      await Future<void>.delayed(Duration.zero);

      expect(observer.updates.length, 1);
      final first = observer.updates[0];
      expect(first.$1, isA<AsyncLoading<int>>());
      expect(first.$2, isA<AsyncData<int>>());

      c.invalidate(p, keepPrevious: true);
      await Future<void>.delayed(Duration.zero);

      expect(observer.updates.length, 3);
      final second = observer.updates[1];
      expect(second.$1, isA<AsyncData<int>>());
      expect(second.$2, isA<AsyncData<int>>());
      expect((second.$2 as AsyncData<int>).isRefreshing, true);

      final third = observer.updates[2];
      expect(third.$1, isA<AsyncData<int>>());
      expect(third.$2, isA<AsyncError<int>>());
      expect((third.$2 as AsyncError<int>).previous, 1);

      sub.close();
      c.dispose();
    });

    test('providerDidFail reports ref.emit stream errors', () async {
      final observer = _RecordingObserver();
      final ctrl = StreamController<int>();
      final p = AsyncProvider<int>((ref) {
        ref.emit(ctrl.stream);
        return 0;
      });
      final c = ProviderContainer(observers: [observer]);

      expect((c.read(p) as AsyncData<int>).value, 0);

      ctrl.add(1);
      await Future<void>.delayed(Duration.zero);

      ctrl.addError(StateError('boom'));
      await Future<void>.delayed(Duration.zero);

      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, p), isTrue);
      expect(observer.fails.single.error, isA<StateError>());

      await ctrl.close();
      c.dispose();
    });

    test('fireImmediately triggers didUpdateProvider', () {
      final observer = _RecordingObserver();
      final p = Provider<int>((_) => 10);
      final c = ProviderContainer(observers: [observer]);

      final sub = c.listen<int>(p, (prev, next) {}, fireImmediately: true);

      expect(observer.updates, ['null->10']);

      sub.close();
      c.dispose();
    });
  });

  group('ProviderContainer lifecycle', () {
    test('dispose makes container unusable', () {
      final p = Provider<int>((_) => 0);
      final c = ProviderContainer();

      expect(c.read(p), 0);
      c.dispose();

      expect(() => c.read(p), throwsA(isA<StateError>()));
      expect(() => c.listen<int>(p, (prev, next) {}), throwsA(isA<StateError>()));
      expect(() => c.invalidate(p), throwsA(isA<StateError>()));
      expect(() => c.refresh(p), throwsA(isA<StateError>()));
    });

    test('dispose cancels autoDispose timer without double dispose', () {
      fakeAsync((fa) {
        var disposed = 0;
        final p = Provider<int>(
          (ref) {
            ref.onDispose(() => disposed++);
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 50),
        );

        final c = ProviderContainer();
        final sub = c.listen<int>(p, (prev, next) {});
        sub.close();

        c.dispose();
        expect(disposed, 1);

        fa.elapse(const Duration(milliseconds: 60));
        expect(disposed, 1);
      });
    });

    test('dispose cancels stream subscription but does not cancel mutation', () async {
      var disposed = 0;
      var streamCancelled = 0;
      final ctrl = StreamController<int>(onCancel: () => streamCancelled++);
      final p = AsyncProvider<int>(
        (ref) {
          ref.onDispose(() {
            disposed++;
            unawaited(ctrl.close());
          });
          ref.emit(ctrl.stream);
          return 0;
        },
      );
      final owner = Provider<int>((_) => 0);
      final token = owner.mutation<int>(#disposeMutation);
      final completer = Completer<int>();

      Call<int, int> pending() =>
          owner.mutate(token, (_) async => completer.future);

      final c = ProviderContainer();
      c.listen<AsyncValue<int>>(p, (prev, next) {});
      await Future<void>.delayed(Duration.zero);

      final f = c.invoke(pending());
      c.dispose();

      completer.complete(1);
      await expectLater(f, completion(1));
      expect(disposed, 1);
      expect(streamCancelled, 1);
    });
  });

  group('Ref.listen helper', () {
    test('fires initial value and auto-cancels when owner disposes', () async {
      var targetVal = 0;
      final target = Provider<int>((ref) => targetVal);
      final events = <int>[];
      final parent = Provider<int>((ref) {
        ref.listen<int>(target, (_, next) => events.add(next));
        return ref.watch(target);
      }, autoDispose: true, autoDisposeDelay: Duration.zero);

      final c = ProviderContainer();
      final parentCancel = c.listen<int>(parent, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(events, isEmpty);

      final updates = <int>[];
      final updateCancel = c.listen<int>(target, (_, next) => updates.add(next));

      parentCancel.close();
      await Future<void>.delayed(Duration.zero);

      targetVal = 1;
      c.invalidate(target);
      await Future<void>.delayed(Duration.zero);

      expect(updates, contains(1));
      expect(events, isEmpty); // no event after parent disposed

      updateCancel.close();
      c.dispose();
    });

    test('fireImmediately reports initial value and stops after dispose', () async {
      var targetVal = 0;
      final target = Provider<int>((ref) => targetVal);
      final events = <String>[];
      final parent = Provider<int>((ref) {
        ref.listen<int>(
          target,
          (prev, next) => events.add('$prev->$next'),
          fireImmediately: true,
        );
        return ref.watch(target);
      }, autoDispose: true, autoDisposeDelay: Duration.zero);

      final c = ProviderContainer();
      final parentCancel = c.listen<int>(parent, (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(events, ['null->0']);

      parentCancel.close();
      await Future<void>.delayed(Duration.zero);

      targetVal = 1;
      c.invalidate(target);
      await Future<void>.delayed(Duration.zero);

      expect(events, ['null->0']);

      c.dispose();
    });

    test('fireImmediately matches ProviderContainer.listen for Provider', () async {
      var targetVal = 0;
      final target = Provider<int>((ref) => targetVal);

      final containerEvents = <String>[];
      final refEvents = <String>[];

      final parent = Provider<int>((ref) {
        ref.listen<int>(
          target,
          (prev, next) => refEvents.add('$prev->$next'),
          fireImmediately: true,
        );
        return ref.watch(target);
      }, autoDispose: true, autoDisposeDelay: Duration.zero);

      final c = ProviderContainer();
      final parentSub = c.listen<int>(parent, (prev, next) {});
      final containerSub = c.listen<int>(
        target,
        (prev, next) => containerEvents.add('$prev->$next'),
        fireImmediately: true,
      );

      await Future<void>.delayed(Duration.zero);
      expect(refEvents, containerEvents);

      parentSub.close();
      containerSub.close();
      c.dispose();
    });

    test('fireImmediately matches ProviderContainer.listen for AsyncProvider', () async {
      final completer = Completer<int>();
      final target = AsyncProvider<int>((_) => completer.future);

      final containerEvents = <String>[];
      final refEvents = <String>[];

      final parent = Provider<int>((ref) {
        ref.listen<AsyncValue<int>>(
          target,
          (prev, next) =>
              refEvents.add('${prev.runtimeType}->${next.runtimeType}'),
          fireImmediately: true,
        );
        return 0;
      }, autoDispose: true, autoDisposeDelay: Duration.zero);

      final c = ProviderContainer();
      final parentSub = c.listen<int>(parent, (prev, next) {});
      final containerSub = c.listen<AsyncValue<int>>(
        target,
        (prev, next) =>
            containerEvents.add('${prev.runtimeType}->${next.runtimeType}'),
        fireImmediately: true,
      );

      await Future<void>.delayed(Duration.zero);
      expect(refEvents, containerEvents);

      completer.complete(1);
      await Future<void>.delayed(Duration.zero);
      expect(refEvents, containerEvents);

      parentSub.close();
      containerSub.close();
      c.dispose();
    });
  });

  group('Concurrency', () {
    test('queue: executes sequentially in order', () async {
      final counter = Provider<int>((ref) => 0);

      final mutQueue = counter.mutation<int>(#q);

      Call<int, int> addQ(int v, Duration delay) =>
          counter.mutate(mutQueue, (ref) async {
            await Future<void>.delayed(delay);
            final next = ref.watch(counter) + v;
            ref.state = next;
            return next;
          }, concurrency: Concurrency.queue);

      final c = ProviderContainer();
      final seen = <int>[];
      final cancelCounter = c.listen<int>(
        counter,
        (_, next) => seen.add(next),
      );
      final states = <String>[];
      final cancelMut = c.listen<MutationState<int>>(mutQueue, (_, s) {
        states.add(s.runtimeType.toString());
      });

      final f1 = c.invoke(addQ(1, const Duration(milliseconds: 30)));
      final f2 = c.invoke(addQ(1, const Duration(milliseconds: 10)));
      final f3 = c.invoke(addQ(1, const Duration(milliseconds: 5)));

      final r = await Future.wait<int>([f1, f2, f3]);
      expect(r, [1, 2, 3]);
      expect(c.read(counter), 3);

      // 観測順は 1 → 2 → 3（初期値は通知されない）
      expect(seen, [1, 2, 3]);

      // すべてのイベント配送が終わるのを待つ（マイクロタスク一巡）
      await Future<void>.delayed(const Duration(milliseconds: 1));

      // MutationState の検証
      // 初期通知はないため Idle が最初に来るとは限らない
      final ms = states.where((e) => e != 'IdleMutationState<int>').toList();

      // 少なくとも最初は Pending、最後は Success で終わるはず
      expect(ms.first.startsWith('PendingMutationState'), isTrue);
      expect(ms.last.startsWith('SuccessMutationState'), isTrue);

      // 成功は必ず3件（呼び出し回数ぶん）
      final successCount = ms
          .where((e) => e.startsWith('SuccessMutationState'))
          .length;
      expect(successCount, 3);

      // Pending は環境依存で 2～3件（即時通知との競合で稀に1件落ちる）
      final pendingCount = ms
          .where((e) => e.startsWith('PendingMutationState'))
          .length;
      expect(pendingCount, inInclusiveRange(2, 3));

      cancelCounter.close();
      cancelMut.close();
      c.dispose();
    });

    test('queue: error does not stop subsequent runs', () async {
      final counter = Provider<int>((ref) => 0);
      final mutQueue = counter.mutation<int>(#queueError);

      Call<int, int> fail() => counter.mutate(mutQueue, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        throw StateError('boom');
      }, concurrency: Concurrency.queue);

      Call<int, int> succeed() => counter.mutate(mutQueue, (ref) async {
        final next = ref.watch(counter) + 1;
        ref.state = next;
        return next;
      }, concurrency: Concurrency.queue);

      final c = ProviderContainer();

      final f1 = c.invoke(fail());
      final f2 = c.invoke(succeed());

      await expectLater(f1, throwsA(isA<StateError>()));
      expect(await f2, 1);
      expect(c.read(counter), 1);

      c.dispose();
    });

    test('restart: newer run cancels previous one', () async {
      final p = Provider<int>((ref) => 0);
      final mut = p.mutation<void>(#restart);

      Call<void, int> setAfter(Duration delay, int value) =>
          p.mutate(mut, (ref) async {
            await Future<void>.delayed(delay);
            // 古い実行はここで cancel される可能性あり
            // ref.state は cancel 済みだと CancelledMutation を投げる
            ref.state = value;
          }, concurrency: Concurrency.restart);

      final c = ProviderContainer();
      // ノードを先に生成しておく（ref.state が書けるように）
      expect(c.read(p), 0);

      // A(長い) → B(短い) の順で発火。Bが有効、Aは Cancelled。
      final fA = c.invoke(setAfter(const Duration(milliseconds: 60), 1));
      // すぐにB
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final fB = c.invoke(setAfter(const Duration(milliseconds: 10), 2));

      // A は Cancelled、B は成功
      await expectLater(fA, throwsA(isA<CancelledMutation>()));
      await fB;

      expect(c.read(p), 2);
      c.dispose();
    });

    test('restart clears queue with DroppedMutation and ignores cancelled', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#restartQueue);

      Call<int, int> slowQueue() => p.mutate(token, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        ref.state = 1;
        return 1;
      }, concurrency: Concurrency.queue);

      Call<int, int> fastQueue() => p.mutate(token, (ref) async {
        ref.state = 2;
        return 2;
      }, concurrency: Concurrency.queue);

      Call<int, int> restart() => p.mutate(token, (ref) async {
        ref.state = 3;
        return 3;
      }, concurrency: Concurrency.restart);

      final c = ProviderContainer();
      c.read(p);

      final states = <MutationState<int>>[];
      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next);
      });

      final f1 = c.invoke(slowQueue());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(fastQueue());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f3 = c.invoke(restart());

      final f2Expect = expectLater(f2, throwsA(isA<DroppedMutation>()));
      final f1Expect = expectLater(f1, throwsA(isA<CancelledMutation>()));

      expect(await f3, 3);
      await f1Expect;
      await f2Expect;
      await Future<void>.delayed(Duration.zero);

      expect(states.any((s) => s is ErrorMutationState<int>), isFalse);

      sub.close();
      c.dispose();
    });

    test('dropLatest: when busy, new calls are dropped', () async {
      final p = Provider<int>((ref) => 0);
      final mut = p.mutation<void>(#drop);

      Call<void, int> incSlow(Duration delay) => p.mutate(mut, (ref) async {
        await Future<void>.delayed(delay);
        ref.state = ref.watch(p) + 1;
      }, concurrency: Concurrency.dropLatest);

      final c = ProviderContainer();

      // 1本目を開始（長め）
      final f1 = c.invoke(incSlow(const Duration(milliseconds: 60)));

      // 実行中に2本目 → drop
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await expectLater(
        c.invoke(incSlow(const Duration(milliseconds: 10))),
        throwsA(isA<DroppedMutation>()),
      );

      await f1;
      expect(c.read(p), 1);
      c.dispose();
    });
  });

  group('MutationToken', () {
    test('listen fireImmediately reports Idle state', () {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#idle);
      final c = ProviderContainer();
      final events = <MutationState<int>?>[];

      final sub = c.listen<MutationState<int>>(token, (prev, next) {
        events.add(prev);
        events.add(next);
      }, fireImmediately: true);

      expect(events.length, 2);
      expect(events.first, isNull);
      expect(events.last, isA<IdleMutationState<int>>());

      sub.close();
      c.dispose();
    });

    test('autoDispose resets to Idle after disposal', () {
      fakeAsync((fa) {
        final p = Provider<int>((_) => 0);
        final token = p.mutation<int>(#autoDispose);
        final c = ProviderContainer();

        final sub = c.listen<MutationState<int>>(token, (prev, next) {});
        c.invoke(p.mutate(token, (_) async => 1));
        fa.flushMicrotasks();

        expect(c.read(token), isA<SuccessMutationState<int>>());

        sub.close();
        fa.elapse(Duration.zero);

        expect(c.read(token), isA<IdleMutationState<int>>());

        c.dispose();
      });
    });


    test('listen fireImmediately uses null previous for MutationToken', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#fire);
      final c = ProviderContainer();
      final events = <(MutationState<int>?, MutationState<int>)>[];

      final sub = c.listen<MutationState<int>>(token, (prev, next) {
        events.add((prev, next));
      }, fireImmediately: true);

      expect(events.length, 1);
      expect(events.first.$1, isNull);
      expect(events.first.$2, isA<IdleMutationState<int>>());

      final call = p.mutate(token, (_) async => 1);
      await c.invoke(call);
      await Future<void>.delayed(Duration.zero);

      expect(events.any((e) => e.$2 is PendingMutationState<int>), isTrue);
      expect(events.any((e) => e.$2 is SuccessMutationState<int>), isTrue);

      sub.close();
      c.dispose();
    });

    test('initial state is Idle and errors update state', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#state);
      final c = ProviderContainer();
      final sub = c.listen<MutationState<int>>(token, (prev, next) {});

      expect(c.read(token), isA<IdleMutationState<int>>());

      final call = p.mutate(token, (_) async {
        throw StateError('fail');
      });
      await expectLater(c.invoke(call), throwsA(isA<StateError>()));
      await Future<void>.delayed(Duration.zero);

      expect(c.read(token), isA<ErrorMutationState<int>>());
      sub.close();
      c.dispose();
    });

    test('restart does not emit error from cancelled run', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#restartError);
      final c = ProviderContainer();

      final states = <MutationState<int>>[];
      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next);
      });

      Call<int, int> failAfter(Duration delay) => p.mutate(token, (ref) async {
        await Future<void>.delayed(delay);
        throw StateError('old');
      }, concurrency: Concurrency.restart);

      Call<int, int> succeedAfter(Duration delay, int value) =>
          p.mutate(token, (ref) async {
            await Future<void>.delayed(delay);
            return value;
          }, concurrency: Concurrency.restart);

      final f1 = c.invoke(failAfter(const Duration(milliseconds: 30)));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(succeedAfter(const Duration(milliseconds: 10), 1));

      await expectLater(f1, throwsA(isA<StateError>()));
      expect(await f2, 1);
      await Future<void>.delayed(Duration.zero);

      expect(
        states.any((s) => s is ErrorMutationState<int>),
        isFalse,
      );
      expect(
        states.any((s) => s is SuccessMutationState<int>),
        isTrue,
      );

      sub.close();
      c.dispose();
    });

    test('dropLatest does not emit error state for dropped call', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#dropState);
      final c = ProviderContainer();

      final states = <MutationState<int>>[];
      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next);
      });

      final completer = Completer<int>();
      Call<int, int> slow() => p.mutate(token, (_) async {
        return completer.future;
      }, concurrency: Concurrency.dropLatest);

      Call<int, int> fast() => p.mutate(token, (_) async {
        return 1;
      }, concurrency: Concurrency.dropLatest);

      final f1 = c.invoke(slow());
      await Future<void>.delayed(Duration.zero);

      await expectLater(c.invoke(fast()), throwsA(isA<DroppedMutation>()));
      await Future<void>.delayed(Duration.zero);

      expect(c.read(token), isA<PendingMutationState<int>>());
      expect(states.any((s) => s is ErrorMutationState<int>), isFalse);

      completer.complete(1);
      expect(await f1, 1);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(token), isA<SuccessMutationState<int>>());

      sub.close();
      c.dispose();
    });

    test('restart cancelled run does not update state', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#restartCancel);
      final c = ProviderContainer();

      final states = <MutationState<int>>[];
      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next);
      });

      Call<int, int> slow() => p.mutate(token, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        return 1;
      }, concurrency: Concurrency.restart);

      Call<int, int> fast() => p.mutate(token, (ref) async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return 2;
      }, concurrency: Concurrency.restart);

      final f1 = c.invoke(slow());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final f2 = c.invoke(fast());

      await expectLater(f1, throwsA(isA<CancelledMutation>()));
      expect(await f2, 2);
      await Future<void>.delayed(Duration.zero);

      expect(states.any((s) => s is ErrorMutationState<int>), isFalse);
      final current = c.read(token);
      expect(current, isA<SuccessMutationState<int>>());
      expect((current as SuccessMutationState<int>).value, 2);

      sub.close();
      c.dispose();
    });

    test('concurrent: pending -> success state transitions', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#concurrentSuccess);
      final c = ProviderContainer();
      final states = <String>[];

      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next.runtimeType.toString());
      }, fireImmediately: true);

      final completer = Completer<int>();
      Call<int, int> pendingThenSuccess() => p.mutate(token, (_) async {
        return completer.future;
      }, concurrency: Concurrency.concurrent);

      final f = c.invoke(pendingThenSuccess());
      await Future<void>.delayed(Duration.zero);
      completer.complete(1);
      await f;
      await Future<void>.delayed(Duration.zero);

      final nonIdle = states.where((s) => !s.startsWith('Idle')).toList();
      expect(nonIdle.first.startsWith('PendingMutationState'), isTrue);
      expect(nonIdle.last.startsWith('SuccessMutationState'), isTrue);

      sub.close();
      c.dispose();
    });

    test('concurrent: pending -> error state transitions', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#concurrentError);
      final c = ProviderContainer();
      final states = <String>[];

      final sub = c.listen<MutationState<int>>(token, (_, next) {
        states.add(next.runtimeType.toString());
      }, fireImmediately: true);

      Call<int, int> fail() => p.mutate(token, (_) async {
        await Future<void>.delayed(Duration.zero);
        throw StateError('boom');
      }, concurrency: Concurrency.concurrent);

      await expectLater(c.invoke(fail()), throwsA(isA<StateError>()));
      await Future<void>.delayed(Duration.zero);

      final nonIdle = states.where((s) => !s.startsWith('Idle')).toList();
      expect(nonIdle.first.startsWith('PendingMutationState'), isTrue);
      expect(nonIdle.last.startsWith('ErrorMutationState'), isTrue);

      sub.close();
      c.dispose();
    });
  });

  group('invalidate keepPrevious edge', () {
    test('AsyncProvider keepPrevious=false with null previous stays loading', () {
      final p = AsyncProvider<int>(
        (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          return 1;
        },
      );
      final c = ProviderContainer();

      final first = c.read(p);
      expect(first, isA<AsyncLoading<int>>());
      expect((first as AsyncLoading<int>).previous, isNull);

      c.invalidate(p, keepPrevious: false);
      final second = c.read(p);
      expect(second, isA<AsyncLoading<int>>());
      expect((second as AsyncLoading<int>).previous, isNull);

      c.dispose();
    });
  });

  group('AsyncProvider sync throw on invalidate/refresh', () {
    test('invalidate reports AsyncError with previous and didFail', () {
      var shouldThrow = false;
      var count = 0;
      final p = AsyncProvider<int>((_) {
        if (shouldThrow) {
          throw StateError('boom');
        }
        return ++count;
      });
      final observer = _RecordingObserver();
      final c = ProviderContainer(observers: [observer]);

      expect((c.read(p) as AsyncData<int>).value, 1);

      shouldThrow = true;
      c.invalidate(p, keepPrevious: true);
      final s = c.read(p) as AsyncError<int>;
      expect(s.previous, 1);
      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, p), isTrue);

      c.dispose();
    });

    test('refreshValue reports AsyncError with previous and didFail', () async {
      var shouldThrow = false;
      var count = 0;
      final p = AsyncProvider<int>((_) {
        if (shouldThrow) {
          throw StateError('boom');
        }
        return ++count;
      });
      final observer = _RecordingObserver();
      final c = ProviderContainer(observers: [observer]);

      expect((c.read(p) as AsyncData<int>).value, 1);

      shouldThrow = true;
      await expectLater(
        c.refreshValue(p, keepPrevious: true),
        throwsA(isA<StateError>()),
      );
      final s = c.read(p) as AsyncError<int>;
      expect(s.previous, 1);
      expect(observer.fails.length, 1);
      expect(identical(observer.fails.single.provider, p), isTrue);

      c.dispose();
    });
  });

  group('v0.1.0 upgrades: AsyncValue nullable requireValue & equality', () {
    test('AsyncData<String?>(null).requireValue returns null and hasValue is true', () {
      const dataNull = AsyncData<String?>(null);
      expect(dataNull.hasValue, isTrue);
      expect(dataNull.isLoading, isFalse);
      expect(dataNull.hasError, isFalse);
      expect(dataNull.requireValue, isNull);

      const loading = AsyncLoading<String?>();
      expect(loading.hasValue, isFalse);
      expect(() => loading.requireValue, throwsStateError);

      final st = StackTrace.current;
      final err = AsyncError<String?>('boom', st);
      expect(err.hasValue, isFalse);
      expect(() => err.requireValue, throwsStateError);

      expect(const AsyncData<int>(42), equals(const AsyncData<int>(42)));
      expect(
        const AsyncData<int>(42, isRefreshing: true),
        isNot(equals(const AsyncData<int>(42))),
      );
      expect(
        const AsyncLoading<int>(previous: 1),
        equals(const AsyncLoading<int>(previous: 1)),
      );
      expect(AsyncError<int>('e', st), equals(AsyncError<int>('e', st)));
    });
  });

  group('v0.1.0 upgrades: ProviderKey collision immunity & Set hashing', () {
    test('distinct args with identical hashCode produce distinct ProviderKeys and isolated nodes', () {
      const a = _CollidingArg('alpha');
      const b = _CollidingArg('beta');
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(b)));

      final pA = _CollidingFamilyProvider(a);
      final pB = _CollidingFamilyProvider(b);

      expect(pA.key.argsHash, equals(pB.key.argsHash));
      expect(pA.key, isNot(equals(pB.key)));

      final c = ProviderContainer();
      expect(c.read(pA), 'val:alpha');
      expect(c.read(pB), 'val:beta');
      c.dispose();
    });

    test('Set args are order-independent in ProviderKey', () {
      final p1 = _RecordPositionalProvider(({1, 2, 3},));
      final p2 = _RecordPositionalProvider(({3, 1, 2},));
      final p3 = _RecordPositionalProvider(({1, 2, 4},));

      expect(p1.key, equals(p2.key));
      expect(p1.key, isNot(equals(p3.key)));
    });
  });

  group('v0.1.0 upgrades: Provider.select & updateShouldNotify', () {
    test('container.read, container.listen, chained select, and custom equals work on Provider.select', () async {
      final form = Provider<({String title, int total, List<int> tags})>(
        (_) => (title: 'Draft', total: 100, tags: [1, 2]),
      );
      final tok = form.mutation<void>(#edit);

      Call<void, ({String title, int total, List<int> tags})> updateTo(
        ({String title, int total, List<int> tags}) next,
      ) => form.mutate(tok, (ref) async {
        ref.state = next;
      });

      final c = ProviderContainer();
      expect(c.read(form.select((s) => s.title)), 'Draft');

      // Chained select
      final titleLen = form.select((s) => s.title).select((t) => t.length);
      expect(c.read(titleLen), 5);

      final titleEvents = <(String?, String)>[];
      final subTitle = c.listen<String>(
        form.select((s) => s.title),
        (prev, next) => titleEvents.add((prev, next)),
      );

      final tagsEvents = <int>[];
      final subTags = c.listen<List<int>>(
        form.select(
          (s) => s.tags,
          equals: (prev, next) =>
              prev.length == next.length &&
              List<bool>.generate(prev.length, (i) => prev[i] == next[i]).every((x) => x),
        ),
        (_, next) => tagsEvents.add(next.length),
      );

      // Update total only -> neither title nor tags listener fires
      await c.invoke(updateTo((title: 'Draft', total: 250, tags: [1, 2])));
      await Future<void>.delayed(Duration.zero);
      expect(titleEvents, isEmpty);
      expect(tagsEvents, isEmpty);

      // Update title -> title listener fires, tags listener stays quiet
      await c.invoke(updateTo((title: 'Issued', total: 250, tags: [1, 2])));
      await Future<void>.delayed(Duration.zero);
      expect(titleEvents, [('Draft', 'Issued')]);
      expect(c.read(titleLen), 6);
      expect(tagsEvents, isEmpty);

      // Update tags content -> tags listener fires
      await c.invoke(updateTo((title: 'Issued', total: 250, tags: [1, 2, 3])));
      await Future<void>.delayed(Duration.zero);
      expect(tagsEvents, [3]);

      subTitle.close();
      subTags.close();
      c.dispose();
    });

    test('Ref.watch(provider.select(...)) only rebuilds derived provider when selected slice changes', () async {
      final user = Provider<({String name, int clicks})>(
        (_) => (name: 'Alice', clicks: 0),
      );
      final tok = user.mutation<void>(#mut);

      var derivedBuilds = 0;
      final greeting = Provider<String>((ref) {
        derivedBuilds++;
        final name = ref.watch(user.select((u) => u.name));
        return 'Hello, $name';
      });

      final c = ProviderContainer();
      expect(c.read(greeting), 'Hello, Alice');
      expect(derivedBuilds, 1);

      // Increment clicks 3 times without changing name
      for (var i = 1; i <= 3; i++) {
        await c.invoke(
          user.mutate(tok, (ref) async {
            ref.state = (name: 'Alice', clicks: i);
          }),
        );
        await Future<void>.delayed(Duration.zero);
      }
      expect(derivedBuilds, 1);
      expect(c.read(greeting), 'Hello, Alice');

      // Now change name -> greeting rebuilds once
      await c.invoke(
        user.mutate(tok, (ref) async {
          ref.state = (name: 'Bob', clicks: 3);
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(greeting), 'Hello, Bob');
      expect(derivedBuilds, 2);

      c.dispose();
    });

    test('equal state writes do not trigger redundant notifications', () async {
      final counter = Provider<int>((_) => 10);
      final tok = counter.mutation<void>(#set);
      final c = ProviderContainer();
      final seen = <int>[];
      final sub = c.listen<int>(counter, (_, next) => seen.add(next));

      await c.invoke(counter.mutate(tok, (ref) async => ref.state = 10));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);

      await c.invoke(counter.mutate(tok, (ref) async => ref.state = 11));
      await Future<void>.delayed(Duration.zero);
      expect(seen, [11]);

      sub.close();
      c.dispose();
    });
  });

  group('v0.1.0 upgrades: Parent-child ProviderContainer hierarchy', () {
    test('child inherits parent scopes & shared providers while localizing overridden dependencies', () async {
      const tenantScope = Scope<String>.required('tenant');
      const rowScope = Scope<String>.required('row');

      var tenantSessionBuilds = 0;
      final tenantSession = Provider<String>((ref) {
        tenantSessionBuilds++;
        return 'session:${ref.scope(tenantScope)}';
      });

      final placeholderRowId = Provider<int>(
        (_) => throw UnimplementedError('must override rowId in child'),
      );
      final derivedRowLabel = Provider<String>((ref) {
        final session = ref.watch(tenantSession);
        final rowName = ref.scope(rowScope);
        final rowId = ref.watch(placeholderRowId);
        return '$session/$rowName#$rowId';
      });

      final sharedCounter = Provider<int>((_) => 0);
      final incTok = sharedCounter.mutation<int>(#inc);

      final root = ProviderContainer(
        overrides: [tenantScope.overrideWithValue('T-001')],
      );
      final child1 = ProviderContainer(
        parent: root,
        overrides: [
          rowScope.overrideWithValue('RowA'),
          placeholderRowId.overrideWithValue(1),
        ],
      );
      final child2 = ProviderContainer(
        parent: root,
        overrides: [
          rowScope.overrideWithValue('RowB'),
          placeholderRowId.overrideWithValue(2),
        ],
      );

      // Shared provider builds only once on root
      expect(child1.read(tenantSession), 'session:T-001');
      expect(child2.read(tenantSession), 'session:T-001');
      expect(root.read(tenantSession), 'session:T-001');
      expect(tenantSessionBuilds, 1);

      // Derived providers depending on child Scope / UnimplementedError Provider localize cleanly
      expect(child1.read(derivedRowLabel), 'session:T-001/RowA#1');
      expect(child2.read(derivedRowLabel), 'session:T-001/RowB#2');

      // Mutations on shared provider from child update root and all siblings
      await child1.invoke(
        sharedCounter.mutate(incTok, (ref) async {
          final next = ref.state + 5;
          ref.state = next;
          return next;
        }),
      );
      expect(root.read(sharedCounter), 5);
      expect(child2.read(sharedCounter), 5);

      // Disposing child1 does not dispose root's shared nodes
      child1.dispose();
      expect(root.isDisposed, isFalse);
      expect(child2.read(tenantSession), 'session:T-001');
      expect(child2.read(sharedCounter), 5);

      child2.dispose();
      root.dispose();
    });

    test('parent provider update invalidates localized child dependent provider', () async {
      final globalRate = Provider<int>((_) => 2);
      final rateTok = globalRate.mutation<void>(#rate);
      final rowAmount = Provider<int>((_) => throw UnimplementedError());
      final rowTotal = Provider<int>(
        (ref) => ref.watch(globalRate) * ref.watch(rowAmount),
      );

      final root = ProviderContainer();
      final child = ProviderContainer(
        parent: root,
        overrides: [rowAmount.overrideWithValue(10)],
      );

      expect(child.read(rowTotal), 20);

      await root.invoke(
        globalRate.mutate(rateTok, (ref) async {
          ref.state = 3;
        }),
      );
      await Future<void>.delayed(Duration.zero);

      expect(child.read(rowTotal), 30);

      child.dispose();
      root.dispose();
    });
  });

  group('v0.1.0 upgrades: ProviderContainer.reset & post-dispose safety', () {
    test('reset() purges unwatched/keepAlive state, cancels in-flight mutations, and resets watched nodes without previous leak', () async {
      var sessionSeed = 'TenantA';
      var unwatchedDisposed = 0;
      final unwatched = Provider<String>((ref) {
        ref.keepAlive();
        ref.onDispose(() => unwatchedDisposed++);
        return 'secret:$sessionSeed';
      }, autoDispose: true);

      final asyncDoc = AsyncProvider<String>((_) async {
        final captured = sessionSeed;
        await Future<void>.delayed(const Duration(milliseconds: 15));
        return 'doc:$captured';
      });

      final form = Provider<String>((_) => 'init:$sessionSeed');
      final saveTok = form.mutation<String>(#save);
      final saveGate = Completer<void>();

      final c = ProviderContainer();
      expect(c.read(unwatched), 'secret:TenantA');

      // Watch asyncDoc and form
      final docEvents = <AsyncValue<String>>[];
      final subDoc = c.listen<AsyncValue<String>>(
        asyncDoc,
        (_, next) => docEvents.add(next),
      );
      final subTok = c.listen<MutationState<String>>(saveTok, (_, _) {});
      expect(await c.read(asyncDoc.future), 'doc:TenantA');

      // Start an in-flight concurrent mutation that checks cancellation / writes state
      late Ref<String> capturedMutationRef;
      final inflight = c.invoke(
        form.mutate(saveTok, (ref) async {
          capturedMutationRef = ref;
          await saveGate.future;
          ref.state = 'stale-write-from-TenantA';
          return 'done';
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(c.read(saveTok), isA<PendingMutationState<String>>());

      // Switch workspace -> reset container!
      sessionSeed = 'TenantB';
      c.reset();

      // Unwatched keepAlive node was immediately disposed and purged from RAM
      expect(unwatchedDisposed, 1);
      // In-flight pre-reset mutation sees isCancelled == true
      expect(capturedMutationRef.isCancelled, isTrue);
      // Watched mutation token returned to Idle
      expect(c.read(saveTok), isA<IdleMutationState<String>>());
      // Watched AsyncProvider transitioned to AsyncLoading(previous: null) with ZERO TenantA data retained
      final postResetSnap = c.read(asyncDoc);
      expect(postResetSnap, isA<AsyncLoading<String>>());
      expect((postResetSnap as AsyncLoading<String>).previous, isNull);

      // Complete stale mutation -> throws CancelledMutation on state write and does NOT pollute TenantB
      saveGate.complete();
      await expectLater(inflight, throwsA(isA<CancelledMutation>()));
      expect(c.read(form), 'init:TenantB');
      expect(c.read(saveTok), isA<IdleMutationState<String>>());

      // AsyncProvider finishes rebuilding for TenantB
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect((c.read(asyncDoc) as AsyncData<String>).value, 'doc:TenantB');

      subDoc.close();
      subTok.close();
      c.dispose();
    });
  });

  group('Review Round 1 regressions', () {
    test('overridden provider watching dependency updates and notifies dependents across invalidate/reset', () async {
      var seed = 10;
      var localBump = 0;
      final dep = Provider<int>((_) => seed);
      final target = Provider<int>((_) => 0);
      final derived = Provider<int>((ref) => ref.watch(target) * 2);

      var overrideDisposed = 0;
      final c = ProviderContainer(
        overrides: [
          target.overrideWith((ref) {
            ref.onDispose(() => overrideDisposed++);
            return ref.watch(dep) + (++localBump);
          }),
        ],
      );

      final seenDerived = <int>[];
      final sub = c.listen<int>(derived, (_, next) => seenDerived.add(next));
      expect(c.read(derived), 22); // (10 + 1) * 2

      // Updating dep must invalidate overridden target and propagate to derived
      seed = 20;
      c.invalidate(dep);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(target), 22); // 20 + 2
      expect(c.read(derived), 44);
      expect(seenDerived, [44]);
      expect(overrideDisposed, 1);

      // Direct invalidate on overridden target must notify derived
      c.invalidate(target);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(target), 23); // 20 + 3
      expect(c.read(derived), 46);
      expect(seenDerived, [44, 46]);

      // reset() must reset watched overridden target & derived without phantom nodes
      seed = 5;
      localBump = 0;
      c.reset();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(target), 6); // 5 + 1
      expect(c.read(derived), 12);

      sub.close();
      c.dispose();
    });

    test('notifier mutation on overridden subclass instance mutates canonical node', () async {
      final origin = _MutableCounterProvider();
      final override = _MutableCounterProvider();
      final c = ProviderContainer(overrides: [origin.overrideWith(override)]);

      expect(c.read(origin), 0);
      final notifier = c.read(origin.notifier);
      expect(identical(notifier, override), isTrue);

      await c.invoke(notifier.add(7));
      expect(c.read(origin), 7);

      c.dispose();
    });

    test('AsyncProvider subclass supports overrideWith, overrideWithValue, and refreshValue', () async {
      final p1 = _AsyncFamilyProvider(1);
      final p2 = _AsyncFamilyProvider(2);
      final c = ProviderContainer(
        overrides: [
          p1.overrideWith((ref) async => 100),
          p2.overrideWithValue(const AsyncData<int>(200)),
        ],
      );

      expect(await c.read(p1.future), 100);
      expect((c.read(p2) as AsyncData<int>).value, 200);
      expect(await c.refreshValue(p1), 100);
      expect(await c.refreshValue(p2), 200);

      c.dispose();
    });

    test('AsyncProvider with async builder localizes cleanly to child container without parent error', () async {
      const rowScope = Scope<String>.required('row');
      final rowId = Provider<int>((_) => throw UnimplementedError());
      final asyncRow = AsyncProvider<String>((ref) async {
        final name = ref.scope(rowScope);
        final id = ref.watch(rowId);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return '$name#$id';
      });

      final rootObserver = _RecordingObserver();
      final root = ProviderContainer(observers: [rootObserver]);
      final child = ProviderContainer(
        parent: root,
        overrides: [
          rowScope.overrideWithValue('Item'),
          rowId.overrideWithValue(7),
        ],
      );

      expect(await child.read(asyncRow.future), 'Item#7');
      expect((child.read(asyncRow) as AsyncData<String>).value, 'Item#7');
      expect(rootObserver.adds, isEmpty);
      expect(rootObserver.fails, isEmpty);

      child.dispose();
      root.dispose();
    });

    test('AsyncProvider detects dependency updates while initial Future is still loading and ignores stale build deps', () async {
      var base = 1;
      final depA = Provider<int>((_) => base);
      final depB = Provider<int>((_) => 100);
      final gates = <Completer<int>>[];
      var buildNum = 0;

      final asyncProv = AsyncProvider<int>((ref) async {
        final currentBuild = ++buildNum;
        final val = currentBuild == 1 ? ref.watch(depA) : ref.watch(depB);
        final gate = Completer<int>();
        gates.add(gate);
        final extra = await gate.future;
        return val + extra;
      });

      final c = ProviderContainer();
      expect(c.read(asyncProv), isA<AsyncLoading<int>>());
      expect(buildNum, 1);

      // Update depA while build #1 is still awaiting gates[0]
      base = 2;
      c.invalidate(depA);
      await Future<void>.delayed(Duration.zero);

      // Build #2 must have started immediately!
      expect(buildNum, 2);

      // Finish build #2 first
      gates[1].complete(5);
      await Future<void>.delayed(Duration.zero);
      expect((c.read(asyncProv) as AsyncData<int>).value, 105);

      // Now finish stale build #1 -> must NOT overwrite state OR dependencies!
      gates[0].complete(999);
      await Future<void>.delayed(Duration.zero);
      expect((c.read(asyncProv) as AsyncData<int>).value, 105);

      // Updating depA again must NOT trigger rebuild since build #2 only watched depB
      base = 3;
      c.invalidate(depA);
      await Future<void>.delayed(Duration.zero);
      expect(buildNum, 2);

      c.dispose();
    });

    test('refreshValue completing after container.dispose does not throw on closed controller', () async {
      final gate = Completer<int>();
      var count = 0;
      final p = AsyncProvider<int>((_) {
        count++;
        if (count == 1) return 1;
        return gate.future;
      });
      final c = ProviderContainer();
      expect((c.read(p) as AsyncData<int>).value, 1);

      final future = c.refreshValue(p);
      c.dispose();

      gate.complete(2);
      expect(await future, 2);
    });

    test('unmounted build Ref rejects late state/emit writes and cleans up late onDispose', () async {
      late Ref<int> staleSyncRef;
      var builds = 0;
      final syncProv = Provider<int>((ref) {
        builds++;
        if (builds == 1) staleSyncRef = ref;
        return builds * 10;
      });

      final c = ProviderContainer();
      expect(c.read(syncProv), 10);
      c.invalidate(syncProv);
      expect(c.read(syncProv), 20);
      expect(staleSyncRef.mounted, isFalse);

      // Stale build ref cannot corrupt Build #2
      expect(() => staleSyncRef.state = 999, throwsStateError);
      expect(c.read(syncProv), 20);

      // Late onDispose on unmounted ref runs cleanup immediately instead of attaching to Build #2
      var lateCleaned = false;
      staleSyncRef.onDispose(() => lateCleaned = true);
      expect(lateCleaned, isTrue);

      c.dispose();
    });

    test('failed sync Provider build cleans up onDispose, listen, and sets mounted=false', () {
      final source = Provider<int>((_) => 1);
      var cleaned = 0;
      var listenCalls = 0;
      Ref<int>? failedRef;

      final failing = Provider<int>((ref) {
        failedRef = ref;
        ref.onDispose(() => cleaned++);
        ref.listen<int>(source, (_, _) => listenCalls++);
        throw StateError('fail build');
      });

      final c = ProviderContainer();
      expect(() => c.read(failing), throwsStateError);
      expect(cleaned, 1);
      expect(failedRef!.mounted, isFalse);

      c.invalidate(source);
      expect(listenCalls, 0);
      c.dispose();
    });

    test('autoDispose dependency stays alive while watched by live dependent provider', () {
      fakeAsync((fa) {
        var disposedA = 0;
        var disposedB = 0;
        final a = Provider<int>(
          (ref) {
            ref.onDispose(() => disposedA++);
            return 10;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );
        final b = Provider<int>(
          (ref) {
            ref.onDispose(() => disposedB++);
            return ref.watch(a) + 5;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 10),
        );

        final c = ProviderContainer();
        final subB = c.listen<int>(b, (_, _) {});
        expect(c.read(b), 15);

        // Elapsed past autoDisposeDelay -> neither a nor b may dispose while subB is active!
        fa.elapse(const Duration(milliseconds: 50));
        expect(disposedA, 0);
        expect(disposedB, 0);

        // Closing subB disposes b, which releases its watch on a, disposing a too!
        subB.close();
        fa.elapse(const Duration(milliseconds: 25));
        expect(disposedB, 1);
        expect(disposedA, 1);

        c.dispose();
      });
    });

    test('closing ProviderSubscription or KeepAliveLink after dispose/reset does not schedule zombie timers', () {
      fakeAsync((fa) {
        late KeepAliveLink staleLink;
        var session = 1;
        var tenantBDisposed = 0;
        final p = Provider<int>(
          (ref) {
            final s = session;
            if (s == 1) {
              staleLink = ref.keepAlive();
            } else {
              ref.onDispose(() => tenantBDisposed++);
            }
            return s;
          },
          autoDispose: true,
          autoDisposeDelay: const Duration(milliseconds: 20),
        );

        final c = ProviderContainer();
        expect(c.read(p), 1);

        session = 2;
        c.reset();

        // Mount p in session 2 with an active listener, then close staleLink from session 1
        final sub2 = c.listen<int>(p, (_, _) {});
        expect(c.read(p), 2);
        staleLink.close();
        fa.elapse(const Duration(milliseconds: 50));
        expect(tenantBDisposed, 0);

        // Also closing subscription AFTER container.dispose() leaves zero pending timers
        c.dispose();
        expect(tenantBDisposed, 1);
        sub2.close();
        fa.elapse(const Duration(milliseconds: 50));
        expect(tenantBDisposed, 1);
      });
    });

    test('nullable AsyncProvider<String?> holding null preserves AsyncData(null, isRefreshing: true) on keepPrevious', () async {
      var step = 0;
      final gate = Completer<String?>();
      final nullableAsync = AsyncProvider<String?>((_) {
        step++;
        if (step == 1) return null;
        return gate.future;
      });

      final c = ProviderContainer();
      final s0 = c.read(nullableAsync);
      expect(s0, isA<AsyncData<String?>>());
      expect(s0.requireValue, isNull);

      c.invalidate(nullableAsync, keepPrevious: true);
      final s1 = c.read(nullableAsync);
      expect(s1, isA<AsyncData<String?>>());
      expect((s1 as AsyncData<String?>).isRefreshing, isTrue);
      expect(s1.value, isNull);

      gate.complete('loaded');
      await Future<void>.delayed(Duration.zero);
      expect(c.read(nullableAsync).requireValue, 'loaded');

      c.dispose();
    });

    test('chained Provider.select respects upstream custom equals and skips downstream when upstream slice is unchanged', () async {
      final state = Provider<({List<int> items, String note})>(
        (_) => (items: [1, 2], note: 'v1'),
      );
      final tok = state.mutation<void>(#mut);

      var downstreamCalls = 0;
      final wrapped = state
          .select(
            (s) => s.items,
            equals: (a, b) =>
                a.length == b.length &&
                List<bool>.generate(a.length, (i) => a[i] == b[i]).every((x) => x),
          )
          .select((items) {
            downstreamCalls++;
            // Returns a new List instance each time to test upstream gating
            return List<int>.of(items);
          });

      final c = ProviderContainer();
      final events = <List<int>>[];
      final sub = c.listen<List<int>>(wrapped, (_, next) => events.add(next));
      downstreamCalls = 0;

      // Update note with structurally equal items list -> upstream equals returns true -> downstream not called!
      await c.invoke(
        state.mutate(tok, (ref) async {
          ref.state = (items: [1, 2], note: 'v2');
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(downstreamCalls, 0);
      expect(events, isEmpty);

      // Update items content -> upstream changed -> downstream fires!
      await c.invoke(
        state.mutate(tok, (ref) async {
          ref.state = (items: [1, 2, 3], note: 'v2');
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(downstreamCalls, 1);
      expect(events, [
        [1, 2, 3],
      ]);

      sub.close();
      c.dispose();
    });

    test('ProviderObserver.didUpdateProvider fires once per state transition even with multiple listeners and diamond graph rebuilds once', () async {
      final observer = _RecordingObserver();
      var base = 1;
      final a = Provider<int>((_) => base);
      final b = Provider<int>((ref) => ref.watch(a) + 10);
      final d = Provider<int>((ref) => ref.watch(a) + 100);
      var diamondBuilds = 0;
      final e = Provider<int>((ref) {
        diamondBuilds++;
        return ref.watch(b) + ref.watch(d);
      });

      final c = ProviderContainer(observers: [observer]);
      final sub1 = c.listen<int>(a, (_, _) {});
      final sub2 = c.listen<int>(a.select((v) => v * 2), (_, _) {});
      final sub3 = c.listen<int>(a.select((v) => v * 3), (_, _) {});

      expect(c.read(e), 112);
      expect(diamondBuilds, 1);

      base = 2;
      c.invalidate(a);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Observer saw a's 1->2 transition ONCE, not 3 times
      expect(observer.updates, ['1->2']);
      // Diamond node e rebuilt only ONCE for a's change
      expect(c.read(e), 114);
      expect(diamondBuilds, 2);

      sub1.close();
      sub2.close();
      sub3.close();
      c.dispose();
    });

    test('reset() protects post-reset restart/dropLatest runs from pre-reset completion race and avoids double dependent rebuild', () async {
      var tenant = 'A';
      final base = Provider<String>((_) => tenant);
      var derivedBuilds = 0;
      final derived = Provider<String>((ref) {
        derivedBuilds++;
        return 'derived:${ref.watch(base)}';
      });
      final tok = base.mutation<String>(#op);
      final gateA = Completer<String>();
      final gateB = Completer<String>();

      final c = ProviderContainer();
      final subDerived = c.listen<String>(derived, (_, _) {});
      expect(c.read(derived), 'derived:A');
      expect(derivedBuilds, 1);

      // Start Tenant A dropLatest run (runId = 1)
      final runA = c.invoke(
        base.mutate(
          tok,
          (_) => gateA.future,
          concurrency: Concurrency.dropLatest,
        ),
      );

      // Reset for Tenant B
      tenant = 'B';
      c.reset();
      await Future<void>.delayed(Duration.zero);

      // Watched dependent built exactly ONCE during reset (total = 2, no post-microtask double rebuild!)
      expect(c.read(derived), 'derived:B');
      expect(derivedBuilds, 2);

      // Start Tenant B dropLatest run (also gets runId = 1 on fresh concurrency state)
      final runB = c.invoke(
        base.mutate(
          tok,
          (_) => gateB.future,
          concurrency: Concurrency.dropLatest,
        ),
      );

      // Complete stale Tenant A run -> must fail with CancelledMutation and NOT clear Tenant B's active lock!
      gateA.complete('staleA');
      await expectLater(runA, throwsA(isA<CancelledMutation>()));

      // While Tenant B's runB is still active, a second dropLatest call in Tenant B MUST still be dropped!
      await expectLater(
        c.invoke(
          base.mutate(
            tok,
            (_) async => 'shouldDrop',
            concurrency: Concurrency.dropLatest,
          ),
        ),
        throwsA(isA<DroppedMutation>()),
      );

      gateB.complete('freshB');
      expect(await runB, 'freshB');

      subDerived.close();
      c.dispose();
    });

    test('ProviderKey Set/Map deep equality does not collide duplicate deep-equal List elements', () {
      final setA = <List<int>>{[1], [1]};
      final setB = <List<int>>{[1], [2]};
      expect(setA.length, 2);
      expect(setB.length, 2);

      final p1 = _RecordPositionalProvider((setA,));
      final p2 = _RecordPositionalProvider((setB,));
      expect(p1.key, isNot(equals(p2.key)));

      final mapA = <List<int>, String>{[1]: 'x', [1]: 'x'};
      final mapB = <List<int>, String>{[1]: 'x', [2]: 'y'};
      final pm1 = _RecordPositionalProvider((mapA,));
      final pm2 = _RecordPositionalProvider((mapB,));
      expect(pm1.key, isNot(equals(pm2.key)));
    });
  });

  group('Review Round 2 regressions', () {
    test('async mutation on unwatched autoDispose provider pins owner in flight, cleans up call-scoped listen, and auto-disposes afterward', () async {
      var ownerDisposed = 0;
      final owner = Provider<int>(
        (ref) {
          ref.onDispose(() => ownerDisposed++);
          return 0;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );
      final bus = _MutableCounterProvider();
      final tok = owner.mutation<int>(#asyncSave);
      final gate = Completer<void>();
      final callListenEvents = <int>[];
      late Ref<int> capturedCallRef;

      final c = ProviderContainer();
      final fut = c.invoke(
        owner.mutate(tok, (ref) async {
          capturedCallRef = ref;
          ref.listen<int>(bus, (_, next) => callListenEvents.add(next));
          await gate.future;
          ref.state = 99;
          return ref.state;
        }),
      );

      // Give autoDispose timers a chance to fire while mutation is suspended
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(ownerDisposed, 0);
      expect(capturedCallRef.mounted, isTrue);

      await c.invoke(bus.add(5));
      await Future<void>.delayed(Duration.zero);
      expect(callListenEvents, [5]);

      gate.complete();
      expect(await fut, 99);
      expect(capturedCallRef.mounted, isFalse);

      // Call-scoped listener must already be closed when mutation finishes
      await c.invoke(bus.add(7));
      await Future<void>.delayed(Duration.zero);
      expect(callListenEvents, [5]);

      // Unwatched autoDispose owner disposes after mutation releases pin
      expect(ownerDisposed, 1);
      c.dispose();
    });

    test('refreshValue supports covariant upcast AsyncProvider<num> and dynamic AsyncValue closure in overrideWith', () async {
      var step = 1;
      final sub = AsyncProvider<int>((_) async => step * 10);
      final AsyncProvider<num> upcast = sub;
      final c = ProviderContainer();

      final typedUpdates = <AsyncValue<int>>[];
      final subHandle = c.listen<AsyncValue<int>>(sub, (_, next) {
        typedUpdates.add(next);
      });

      expect(await c.read(sub.future), 10);
      step = 2;
      final refreshed = await c.refreshValue(upcast);
      expect(refreshed, 20);
      await Future<void>.delayed(Duration.zero);
      expect(typedUpdates.last, isA<AsyncData<int>>());
      expect(typedUpdates.last.requireValue, 20);

      subHandle.close();
      c.dispose();

      // Dynamic closure returning AsyncValue<int> via overrideWith
      final c2 = ProviderContainer(
        overrides: [sub.overrideWith((ref) => const AsyncData<int>(77))],
      );
      expect(await c2.read(sub.future), 77);
      expect(c2.read(sub), const AsyncData<int>(77));
      c2.dispose();
    });

    test('child container localizing provider inherits ancestor ProviderOverride and sync probe abort rolls back cache and zombie node', () {
      const tenantScope = Scope<String>.required('tenant');
      final base = Provider<String>((ref) => 'orig:${ref.scope(tenantScope)}');
      final overriddenImpl = Provider<String>(
        (ref) => 'override:${ref.scope(tenantScope)}',
      );

      final swallowing = Provider<String>((ref) {
        ref.cacheSet<String>('probeDirty', 'leaked');
        try {
          return 'tenant:${ref.scope(tenantScope)}';
        } catch (_) {
          return 'swallowed';
        }
      });

      final rootObserver = _RecordingObserver();
      final root = ProviderContainer(
        overrides: [
          tenantScope.overrideWithValue('root'),
          base.overrideWith(overriddenImpl),
        ],
        observers: [rootObserver],
      );
      final child = ProviderContainer(
        parent: root,
        overrides: [tenantScope.overrideWithValue('child')],
      );

      // Localized on child while inheriting root's ProviderOverride
      expect(child.read(base), 'override:child');
      expect(identical(child.read(base.notifier), overriddenImpl), isTrue);
      expect(rootObserver.adds, isEmpty);

      // Sync provider catching _LocalizeToChildSignal does not leave zombie node or cache dirt on root
      expect(child.read(swallowing), 'tenant:child');
      expect(rootObserver.adds, isEmpty);
      final cacheInspector = Provider<String?>(
        (ref) => ref.cache<String>('probeDirty'),
      );
      expect(root.read(cacheInspector), isNull);

      child.dispose();
      root.dispose();
    });

    test('container.reset() cancels pending .future without cross-tenant leak and cleanly resets conditional auth dependency graph', () async {
      var tenant = 'TenantA';
      var docCompleter = Completer<String>();
      final asyncDoc = AsyncProvider<String>((_) => docCompleter.future);

      final auth = Provider<String?>((_) => null);
      final loginTok = auth.mutation<void>(#login);
      var profileDisposed = 0;
      final strictProfile = Provider<String>((ref) {
        ref.onDispose(() => profileDisposed++);
        final user = ref.watch(auth);
        if (user == null) {
          throw StateError('unauthenticated');
        }
        return 'profile:$user';
      });
      final dashboard = Provider<String>((ref) {
        final user = ref.watch(auth);
        if (user == null) return 'Guest';
        return ref.watch(strictProfile);
      });

      final c = ProviderContainer();
      final dashValues = <String>[];
      final dashSub = c.listen<String>(
        dashboard,
        (_, next) => dashValues.add(next),
        fireImmediately: true,
      );
      expect(dashValues, ['Guest']);

      // Log in as Alice -> dashboard conditionally mounts strictProfile
      await c.invoke(auth.mutate(loginTok, (ref) async => ref.state = 'Alice'));
      await Future<void>.delayed(Duration.zero);
      expect(c.read(dashboard), 'profile:Alice');

      // Start reading pending .future before reset
      final preResetDocCompleter = docCompleter;
      final preResetFuture = c.read(asyncDoc.future);
      Object? preResetError;
      unawaited(
        preResetFuture.then(
          (_) {},
          onError: (Object e, _) {
            preResetError = e;
          },
        ),
      );

      // Prepare post-reset completer and reset container
      tenant = 'TenantB';
      docCompleter = Completer<String>();
      c.reset();

      // Conditional internal node strictProfile was evicted without throwing StateError
      expect(profileDisposed, 1);
      expect(c.read(dashboard), 'Guest');

      // Completing pre-reset or post-reset completer never leaks TenantB data into preResetFuture
      preResetDocCompleter.complete('secret:TenantA');
      final postResetFuture = c.read(asyncDoc.future);
      docCompleter.complete('doc:$tenant');

      expect(await postResetFuture, 'doc:TenantB');
      await Future<void>.delayed(Duration.zero);
      expect(preResetError, isA<CancelledMutation>());

      dashSub.close();
      c.dispose();
    });

    test('refresh, invalidate, refreshValue, and .notifier schedule autoDispose when unwatched, and failed sync rebuild does not strand closed keepAlive', () async {
      var syncDisposed = 0;
      var syncVal = 0;
      final syncAd = Provider<int>(
        (ref) {
          ref.onDispose(() => syncDisposed++);
          return ++syncVal;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );

      var asyncDisposed = 0;
      var asyncVal = 0;
      final asyncAd = AsyncProvider<int>(
        (ref) async {
          final next = ++asyncVal;
          ref.onDispose(() => asyncDisposed++);
          await Future<void>.delayed(Duration.zero);
          return next;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );

      final c = ProviderContainer();

      expect(c.read(syncAd), 1);
      expect(c.refresh(syncAd), 2);
      // syncDisposed is 1 from refresh's rebuild, and becomes 2 when autoDispose fires
      expect(syncDisposed, 1);
      await Future<void>.delayed(Duration.zero);
      expect(syncDisposed, 2);

      expect(c.read(syncAd), 3);
      c.invalidate(syncAd);
      expect(syncDisposed, 3);
      await Future<void>.delayed(Duration.zero);
      expect(syncDisposed, 4);

      expect(identical(c.read(syncAd.notifier), syncAd), isTrue);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(syncDisposed, 5);

      c.read(asyncAd); // Build #1 (1)
      expect(await c.refreshValue(asyncAd), 2); // Build #2 (2), asyncDisposed=1
      expect(asyncDisposed, 1);
      await Future<void>.delayed(Duration.zero);
      expect(asyncDisposed, 2); // auto-disposed after refreshValue settled!

      c.read(asyncAd); // Build #3 (3)
      c.invalidate(asyncAd); // Build #4 (4), asyncDisposed=3
      expect(asyncDisposed, 3);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(asyncDisposed, 4); // auto-disposed after invalidate settled!

      // Failed sync rebuild after Build #1 closed its KeepAliveLink via onDispose
      var shouldFail = false;
      var keepFailDisposed = 0;
      final keepFail = Provider<int>(
        (ref) {
          if (shouldFail) {
            throw StateError('rebuild failure');
          }
          final link = ref.keepAlive();
          ref.onDispose(link.close);
          ref.onDispose(() => keepFailDisposed++);
          return 1;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );

      expect(c.read(keepFail), 1);
      await Future<void>.delayed(Duration.zero);
      expect(keepFailDisposed, 0); // kept alive by Build #1 link

      shouldFail = true;
      expect(() => c.refresh(keepFail), throwsStateError);
      expect(keepFailDisposed, 1); // Build #1 onDispose ran and closed link

      // Node must not have a stranded _keeps == 1; auto-dispose now fires
      await Future<void>.delayed(Duration.zero);
      shouldFail = false;
      expect(c.read(keepFail), 1); // Fresh Build #3 succeeds

      c.dispose();
    });

    test('mid-flight c.read(mutationToken) preserves PendingMutationState across autoDispose tick', () async {
      final p = Provider<int>((_) => 0);
      final token = p.mutation<int>(#inFlightRead);
      final gate = Completer<int>();
      final c = ProviderContainer();

      final fut = c.invoke(p.mutate(token, (_) => gate.future));
      expect(c.read(token), isA<PendingMutationState<int>>());

      // Let the unwatched MutationToken node auto-dispose while mutation is still running
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Pending state must still be preserved for subsequent reads
      expect(c.read(token), isA<PendingMutationState<int>>());

      gate.complete(123);
      expect(await fut, 123);
      c.dispose();
    });

    test('asymmetric diamond A -> B -> D -> C and A -> C rebuilds C once with zero intermediate glitch', () async {
      final a = _MutableCounterProvider();
      var enableBranch = false;
      final b = Provider<int>((ref) => ref.watch(a) * 10);
      final d = Provider<int>((ref) => ref.watch(b) + 1);
      var cBuilds = 0;
      final cProv = Provider<(int, int)>((ref) {
        cBuilds++;
        final aVal = ref.watch(a);
        if (!enableBranch) {
          return (aVal, -1);
        }
        final dVal = ref.watch(d);
        return (aVal, dVal);
      });

      final container = ProviderContainer();
      final seen = <(int, int)>[];
      // Subscribe C first while enableBranch == false so C precedes B in _dependents[A]
      final sub = container.listen<(int, int)>(
        cProv,
        (_, next) => seen.add(next),
      );
      expect(container.read(cProv), (0, -1));

      enableBranch = true;
      container.invalidate(cProv);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(cProv), (0, 1));
      seen.clear();
      cBuilds = 0;

      // Mutate A: 0 -> 2. Expected: B=20, D=21, C=(2, 21) in 1 single build of C!
      await container.invoke(a.add(2));
      await Future<void>.delayed(Duration.zero);

      expect(cBuilds, 1);
      expect(seen, [(2, 21)]);

      sub.close();
      container.dispose();
    });

    test('chained ProviderSelect avoids baseline drift, sync AsyncProvider didAddProvider reports final initial state, and sub.read() throws after container dispose', () async {
      final counter = _MutableCounterProvider();
      final observer = _RecordingObserver();
      final c = ProviderContainer(observers: [observer]);

      final chained = counter
          .select((v) => v, equals: (prev, next) => (prev - next).abs() < 3)
          .select((v) => v * 10);

      final values = <int>[];
      final selSub = c.listen<int>(chained, (_, next) => values.add(next));

      // Step +2 (0 -> 2): within threshold (< 3), suppressed
      await c.invoke(counter.add(2));
      await Future<void>.delayed(Duration.zero);
      expect(values, isEmpty);

      // Step +2 again (2 -> 4): total delta from baseline 0 is 4 >= 3, MUST fire 40!
      await c.invoke(counter.add(2));
      await Future<void>.delayed(Duration.zero);
      expect(values, [40]);

      // Sync AsyncProvider reports AsyncData / AsyncError in didAddProvider
      observer.adds.clear();
      final syncDataAsync = AsyncProvider<int>((_) => 55);
      final syncErrAsync = AsyncProvider<int>(
        (_) => throw StateError('syncBoom'),
      );
      expect(c.read(syncDataAsync), const AsyncData<int>(55));
      expect(c.read(syncErrAsync), isA<AsyncError<int>>());
      expect(observer.adds.length, 2);
      expect(observer.adds[0], const AsyncData<int>(55));
      expect(observer.adds[1], isA<AsyncError<int>>());

      final plainSub = c.listen<int>(counter, (_, _) {});
      c.dispose();

      // Reading an unclosed subscription after container disposal throws StateError
      expect(() => plainSub.read(), throwsStateError);
      expect(() => selSub.read(), throwsStateError);
    });

    test('AsyncProvider post-await ref.watch pins autoDispose dependency across subsequent await', () async {
      var depDisposed = 0;
      final dep = Provider<int>(
        (ref) {
          ref.onDispose(() => depDisposed++);
          return 7;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );

      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      final asyncP = AsyncProvider<int>(
        (ref) async {
          await gate1.future;
          final v = ref.watch(dep);
          await gate2.future;
          return v * 3;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );

      final c = ProviderContainer();
      final sub = c.listen<AsyncValue<int>>(asyncP, (_, _) {});

      gate1.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      // dep must remain pinned while asyncP awaits gate2
      expect(depDisposed, 0);

      gate2.complete();
      expect(await c.read(asyncP.future), 21);
      expect(depDisposed, 0);

      sub.close();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(depDisposed, 1);

      c.dispose();
    });
  });

  group('Review Round 3 regressions', () {
    test('pre-reset KeepAliveLink and in-flight mutation pin do not decrement post-reset keepAlive on surviving watched autoDispose node', () async {
      var session = 1;
      var disposedCount = 0;
      KeepAliveLink? session1Link;
      KeepAliveLink? session2Link;
      final p = Provider<int>(
        (ref) {
          ref.onDispose(() => disposedCount++);
          if (session == 1) {
            session1Link = ref.keepAlive();
          } else {
            session2Link = ref.keepAlive();
          }
          return session;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );
      final tok = p.mutation<int>(#hold);
      final gateA = Completer<int>();

      final c = ProviderContainer();
      final sub = c.listen<int>(p, (_, _) {});
      expect(c.read(p), 1);

      // Start an in-flight mutation in Session 1 (acquires internal keepAlive pin)
      final futA = c.invoke(p.mutate(tok, (_) => gateA.future));

      // Reset to Session 2 while external listener keeps the same _Node alive
      session = 2;
      c.reset();
      expect(c.read(p), 2);
      disposedCount = 0;

      // Remove external listener; Session 2's session2Link must keep p alive
      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(disposedCount, 0);

      // Close stale Session 1 link and complete Session 1 mutation
      session1Link!.close();
      gateA.complete(1);
      await futA;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // Session 2's keepAlive must NOT have been decremented by Session 1's stale closes!
      expect(disposedCount, 0);

      // Closing Session 2's actual link now disposes p
      session2Link!.close();
      await Future<void>.delayed(Duration.zero);
      expect(disposedCount, 1);

      c.dispose();
    });

    test('watched MutationToken stays Idle after reset(), reads synchronously, and survives override token autoDispose', () async {
      final origin = _MutableCounterProvider();
      final override = _MutableCounterProvider();
      final c = ProviderContainer(
        overrides: [origin.overrideWith(override)],
      );

      final events = <MutationState<int>>[];
      final sub = c.listen<MutationState<int>>(
        origin.addTok,
        (_, next) => events.add(next),
      );

      final gate = Completer<int>();
      final fut1 = c.invoke(
        origin.mutate(origin.addTok, (_) => gate.future),
      );
      // Synchronous read on watched MutationToken immediately reflects Pending
      expect(c.read(origin.addTok), isA<PendingMutationState<int>>());

      // Reset in the exact same synchronous turn must NOT get stuck in Pending
      c.reset();
      await Future<void>.delayed(Duration.zero);
      expect(c.read(origin.addTok), isA<IdleMutationState<int>>());
      gate.complete(1);
      await fut1;

      // Reading override.addTok creates a second autoDispose token node sharing mutKey
      expect(c.read(override.addTok), isA<IdleMutationState<int>>());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      // origin.addTok listener must still receive future mutation updates
      events.clear();
      expect(await c.invoke(origin.add(5)), 5);
      await Future<void>.delayed(Duration.zero);
      expect(events.any((s) => s is PendingMutationState<int>), isTrue);
      expect(events.last, isA<SuccessMutationState<int>>());

      sub.close();
      c.dispose();
    });

    test('parent-child hierarchy cleans up cross-container listen on child.dispose(), survives parent.reset(), tracks .notifier/.future overrides, and localizes post-await & dynamic rebuilds', () async {
      // 1) child.dispose() cleans up cross-container listener & auto-disposes parent node
      var sharedDisposed = 0;
      final shared = Provider<int>(
        (ref) {
          ref.onDispose(() => sharedDisposed++);
          return 1;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );
      final root = ProviderContainer();
      final child1 = ProviderContainer(parent: root);
      final childEvents = <int>[];
      final childSub = child1.listen<int>(
        shared,
        (_, next) => childEvents.add(next),
      );

      child1.dispose();
      expect(() => childSub.read(), throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(sharedDisposed, 1);

      // 2) parent.reset() preserves reactivity of live child-container dependent providers
      var rate = 2;
      final globalRate = Provider<int>((_) => rate);
      const amountScope = Scope<int>.required('amount');
      final rowTotal = Provider<int>(
        (ref) => ref.watch(globalRate) * ref.scope(amountScope),
      );
      final child2 = ProviderContainer(
        parent: root,
        overrides: [amountScope.overrideWithValue(10)],
      );
      final totals = <int>[];
      final totalSub = child2.listen<int>(
        rowTotal,
        (_, next) => totals.add(next),
      );
      expect(child2.read(rowTotal), 20);

      rate = 5;
      root.reset();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(child2.read(rowTotal), 50);
      expect(totals, contains(50));

      // 3) .notifier and read(.future) record delegated origin dependency for child overrides
      final baseCounter = _MutableCounterProvider();
      final mockCounter = _MutableCounterProvider();
      final notifierHelper = Provider<_MutableCounterProvider>(
        (ref) => ref.watch(baseCounter.notifier),
      );
      expect(identical(root.read(notifierHelper), baseCounter), isTrue);

      final child3 = ProviderContainer(
        parent: root,
        overrides: [baseCounter.overrideWith(mockCounter)],
      );
      expect(identical(child3.read(notifierHelper), mockCounter), isTrue);

      // 4) Post-await AsyncProvider reading child-only scope localizes cleanly to child
      const childOnlyScope = Scope<String>.required('childOnly');
      final postAwaitScoped = AsyncProvider<String>((ref) async {
        await Future<void>.delayed(Duration.zero);
        return 'scoped:${ref.scope(childOnlyScope)}';
      });
      final rootObserver = _RecordingObserver();
      final rootB = ProviderContainer(observers: [rootObserver]);
      final childB = ProviderContainer(
        parent: rootB,
        overrides: [childOnlyScope.overrideWithValue('secret')],
      );
      expect(await childB.read(postAwaitScoped.future), 'scoped:secret');
      expect(rootObserver.fails, isEmpty);

      // 5) Dynamic ancestor rebuild adding overridden scope migrates child listener automatically
      var useScope = false;
      const userScope = Scope<String>.required('userScope');
      final greeting = Provider<String>((ref) {
        if (!useScope) return 'Hello All';
        return 'Hello ${ref.scope(userScope)}';
      });
      final rootC = ProviderContainer(
        overrides: [userScope.overrideWithValue('RootUser')],
      );
      final childC = ProviderContainer(
        parent: rootC,
        overrides: [userScope.overrideWithValue('ChildUser')],
      );
      final seenGreetings = <String>[];
      final greetSub = childC.listen<String>(
        greeting,
        (_, next) => seenGreetings.add(next),
      );
      expect(childC.read(greeting), 'Hello All');

      useScope = true;
      rootC.invalidate(greeting);
      await Future<void>.delayed(Duration.zero);
      expect(seenGreetings, ['Hello ChildUser']);
      expect(childC.read(greeting), 'Hello ChildUser');
      expect(rootC.read(greeting), 'Hello RootUser');

      greetSub.close();
      childC.dispose();
      rootC.dispose();
      childB.dispose();
      rootB.dispose();
      child3.dispose();
      totalSub.close();
      child2.dispose();
      root.dispose();
    });

    test('container.dispose() cancels pending .future without deadlock and runs in-flight call-scoped onDispose', () async {
      final neverCompleter = Completer<int>();
      final asyncP = AsyncProvider<int>((_) => neverCompleter.future);
      final owner = Provider<int>((_) => 0);
      final callGate = Completer<void>();
      var callDisposed = false;

      final c = ProviderContainer();
      final pendingFuture = c.read(asyncP.future);
      final callFut = c.invoke(
        owner.run((ref) async {
          ref.onDispose(() => callDisposed = true);
          await callGate.future;
        }),
      );

      await Future<void>.delayed(Duration.zero);
      expect(callDisposed, isFalse);

      c.dispose();

      // Call-scoped onDispose ran immediately upon container.dispose()
      expect(callDisposed, isTrue);
      // Pending .future rejects with CancelledMutation instead of hanging forever
      await expectLater(pendingFuture, throwsA(isA<CancelledMutation>()));

      callGate.complete();
      await callFut;
    });

    test('stale Ref does not poison post-reset cache, rejects post-completion mutation writes/emits, ignores stale mutation stream events, and throws CancelledMutation on state read', () async {
      final apiGates = <Completer<String>>[];
      final currentUser = AsyncProvider<String>((ref) async {
        final cached = ref.cache<String>(#me);
        if (cached != null) return cached;
        final g = Completer<String>();
        apiGates.add(g);
        final u = await g.future;
        ref.cacheSet<String>(#me, u);
        return u;
      });

      final c = ProviderContainer();
      c.read(currentUser); // starts Tenant A fetch (apiGates[0])
      c.reset(); // switch to Tenant B

      // Tenant A's delayed response completes after reset — must NOT poison Tenant B cache!
      apiGates[0].complete('TenantA');
      await Future<void>.delayed(Duration.zero);

      final futB = c.read(currentUser.future);
      apiGates[1].complete('TenantB');
      expect(await futB, 'TenantB');

      // Post-completion mutation Ref rejects late state write and emit
      final syncP = Provider<int>((_) => 0);
      late Ref<int> finishedMutationRef;
      await c.invoke(
        syncP.run((ref) async {
          finishedMutationRef = ref;
        }),
      );
      expect(finishedMutationRef.mounted, isFalse);
      expect(() => finishedMutationRef.state = 5, throwsStateError);

      // Cancelled mutation reading ref.state after reset throws CancelledMutation (not StateError)
      final mutTok = syncP.mutation<int>(#inc);
      final mutGate = Completer<void>();
      final cancelledFut = c.invoke(
        syncP.mutate(mutTok, (ref) async {
          await mutGate.future;
          final cur = ref.state;
          ref.state = cur + 1;
          return ref.state;
        }),
      );
      c.reset();
      mutGate.complete();
      await expectLater(cancelledFut, throwsA(isA<CancelledMutation>()));

      // Mutation-bound ref.emit stream events queued before invalidate are ignored
      final streamP = AsyncProvider<int>((_) => 0);
      final ctrl = StreamController<int>();
      expect(await c.read(streamP.future), 0);
      await c.invoke(
        streamP.run((ref) async {
          ref.emit(ctrl.stream);
        }),
      );
      ctrl.add(999); // queued in microtask before synchronous invalidate
      c.invalidate(streamP, keepPrevious: false);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(streamP), const AsyncData<int>(0));

      await ctrl.close();
      c.dispose();
    });

    test('ProviderSelect diamond and dynamic branching diamond execute glitch-free with single terminal rebuild', () async {
      // 1) ProviderSelect + direct watch diamond
      var pair = (x: 1, y: 1);
      final a = Provider<({int x, int y})>((_) => pair);
      final b = Provider<int>((ref) => ref.watch(a.select((s) => s.x)) * 10);
      var c1Builds = 0;
      final c1 = Provider<(int, int)>((ref) {
        c1Builds++;
        return (ref.watch(a).x, ref.watch(b));
      });

      final container = ProviderContainer();
      final seen1 = <(int, int)>[];
      final sub1 = container.listen<(int, int)>(
        c1,
        (_, next) => seen1.add(next),
      );
      expect(container.read(c1), (1, 10));
      c1Builds = 0;

      pair = (x: 2, y: 1);
      container.refresh(a);
      await Future<void>.delayed(Duration.zero);
      expect(c1Builds, 1);
      expect(seen1, [(2, 20)]);

      // 2) Dynamic dependency branch during _notifyDependents
      var base = 0;
      final rootA = Provider<int>((_) => base);
      final branchB = Provider<int>((ref) => ref.watch(rootA) * 10);
      final branchD = Provider<int>((ref) => ref.watch(rootA) * 100);
      final mid = Provider<int>((ref) {
        final bv = ref.watch(branchB);
        return bv > 0 ? ref.watch(branchD) : -1;
      });
      var c2Builds = 0;
      final c2 = Provider<int>((ref) {
        c2Builds++;
        return ref.watch(mid) + ref.watch(branchD);
      });

      final seen2 = <int>[];
      final sub2 = container.listen<int>(c2, (_, next) => seen2.add(next));
      expect(container.read(c2), -1);
      c2Builds = 0;

      base = 1;
      container.refresh(rootA);
      await Future<void>.delayed(Duration.zero);
      expect(c2Builds, 1);
      expect(seen2, [200]);

      sub1.close();
      sub2.close();
      container.dispose();
    });

    test('ProviderSelect.rebind updates lastSelected under custom equals and stays atomic on selector throw', () async {
      var raw = 10.0;
      final counter = Provider<double>((_) => raw);
      final c = ProviderContainer();
      final updates = <double>[];

      final sel1 = counter.select(
        (v) => v * 1.0,
        equals: (a, b) => (a - b).abs() < 0.5,
      ) as ProviderSelect<double, double>;
      final sub = c.listen<double>(sel1, (_, next) => updates.add(next));
      expect(sub.read(), 10.0);

      // Rebind to * 1.04 -> read() becomes 10.4 (within 0.5 of 10.0, so lastSelected must advance to 10.4)
      final sel2 = counter.select(
        (v) => v * 1.04,
        equals: (a, b) => (a - b).abs() < 0.5,
      ) as ProviderSelect<double, double>;
      expect(sel2.rebind(sub), isTrue);
      expect(sub.read(), closeTo(10.4, 1e-9));

      // Throwing selector during rebind leaves sel2 intact atomically
      final throwingSel = counter.select<double>(
        (_) => throw StateError('bad selector'),
      ) as ProviderSelect<double, double>;
      expect(() => throwingSel.rebind(sub), throwsStateError);
      expect(sub.read(), closeTo(10.4, 1e-9));

      // Mutate raw to 9.5 -> 9.5 * 1.04 = 9.88; |10.4 - 9.88| = 0.52 >= 0.5 -> MUST notify!
      raw = 9.5;
      c.refresh(counter);
      await Future<void>.delayed(Duration.zero);
      expect(updates.length, 1);
      expect(updates.single, closeTo(9.88, 1e-9));

      sub.close();
      c.dispose();
    });

    test('AsyncValue / IdleMutationState equality is symmetric across generic covariance and ProviderKey handles double.nan reflexively', () {
      const aData = AsyncData<int>(42);
      const bData = AsyncData<num>(42);
      expect(aData == bData, isFalse);
      expect(bData == aData, isFalse);

      const aLoad = AsyncLoading<int>(previous: 1);
      const bLoad = AsyncLoading<num>(previous: 1);
      expect(aLoad == bLoad, isFalse);
      expect(bLoad == aLoad, isFalse);

      final st = StackTrace.current;
      final aErr = AsyncError<int>('e', st);
      final bErr = AsyncError<num>('e', st);
      expect(aErr == bErr, isFalse);
      expect(bErr == aErr, isFalse);

      const aIdle = IdleMutationState<int>();
      const bIdle = IdleMutationState<num>();
      expect(aIdle == bIdle, isFalse);
      expect(bIdle == aIdle, isFalse);

      final nan1 = double.parse('NaN');
      final nan2 = 0.0 / 0.0;
      final p1 = _RecordPositionalProvider((nan1,));
      final p2 = _RecordPositionalProvider((nan2,));
      expect(p1.key, equals(p2.key));
      expect(p1.key.hashCode, equals(p2.key.hashCode));
    });

    test('circular sync Provider dependencies throw catchable StateError and container.refresh supports AsyncProvider override on sync Provider', () async {
      late final Provider<int> cycA;
      late final Provider<int> cycB;
      cycA = Provider<int>((ref) => ref.watch(cycB));
      cycB = Provider<int>((ref) => ref.watch(cycA));

      final c = ProviderContainer();
      expect(() => c.read(cycA), throwsStateError);

      var asyncStep = 1;
      final syncAv = Provider<AsyncValue<int>>((_) => const AsyncData<int>(0));
      final asyncOverride = AsyncProvider<int>((_) async => asyncStep * 10);
      final c2 = ProviderContainer(
        overrides: [syncAv.overrideWith(asyncOverride)],
      );
      expect(c2.read(syncAv), isA<AsyncLoading<int>>());
      await Future<void>.delayed(Duration.zero);
      expect(c2.read(syncAv), const AsyncData<int>(10));

      asyncStep = 2;
      expect(c2.refresh(syncAv), const AsyncData<int>(10, isRefreshing: true));
      await Future<void>.delayed(Duration.zero);
      expect(c2.read(syncAv), const AsyncData<int>(20));

      c.dispose();
      c2.dispose();
    });
  });

  group('Review Round 4 regressions', () {
    test('multiple ref.watch calls on same upstream across await preserve earliest depVersion and rebuild out of torn state', () async {
      var pair = (x: 1, y: 10);
      final a = Provider<({int x, int y})>((_) => pair);
      var firstBuild = true;
      final gate = Completer<void>();
      final b = AsyncProvider<(int, int)>((ref) async {
        final x = ref.watch(a.select((s) => s.x));
        if (firstBuild) {
          firstBuild = false;
          await gate.future;
        }
        final y = ref.watch(a.select((s) => s.y));
        return (x, y);
      });

      final c = ProviderContainer();
      final sub = c.listen<AsyncValue<(int, int)>>(b, (_, _) {});

      gate.complete();
      pair = (x: 99, y: 20);
      c.refresh(a);

      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(b), const AsyncData<(int, int)>((99, 20)));

      sub.close();
      c.dispose();
    });

    test('post-await probe eviction handles mid-flight child.dispose() cleanly and balances ancestor ProviderObserver add/dispose', () async {
      var childNodeBuilds = 0;
      final dep = Provider<int>((_) => throw UnimplementedError());
      final gateA = Completer<void>();
      final asyncWithOverride = AsyncProvider<int>((ref) async {
        await gateA.future;
        return ref.watch(dep);
      });

      final rootObs = _RecordingObserver();
      final root = ProviderContainer(observers: [rootObs]);
      final childA = ProviderContainer(
        parent: root,
        overrides: [
          dep.overrideWith((_) {
            childNodeBuilds++;
            return 42;
          }),
        ],
      );

      childA.read(asyncWithOverride);
      expect(rootObs.adds.length, 1);
      childA.dispose();
      gateA.complete();
      await Future<void>.delayed(Duration.zero);

      // Disposed child must NOT resurrect a zombie node, and root observer add/dispose are balanced
      expect(childNodeBuilds, 0);
      expect(rootObs.disposeCount, 1);
      expect(rootObs.fails, isEmpty);

      // Variant B: ScopeOverride when child is disposed mid-flight
      const childOnlyScope = Scope<String>.required('childOnly4');
      final gateB = Completer<void>();
      final asyncWithScope = AsyncProvider<String>((ref) async {
        await gateB.future;
        return ref.scope(childOnlyScope);
      });
      final childB = ProviderContainer(
        parent: root,
        overrides: [childOnlyScope.overrideWithValue('secret')],
      );
      childB.read(asyncWithScope);
      childB.dispose();
      gateB.complete();
      await Future<void>.delayed(Duration.zero);

      expect(rootObs.fails, isEmpty);
      expect(rootObs.adds.length, rootObs.disposeCount);

      root.dispose();
    });

    test('cross-container MutationToken and .notifier subscriptions migrate when origin localizes, and post-await scope sync prevents cross-scope leak', () async {
      const tenantScope = Scope<String>.required('tenant4');
      final gate = Completer<void>();
      final userProv = _ScopedAsyncUserProvider(tenantScope, gate);

      final root = ProviderContainer(
        overrides: [tenantScope.overrideWithValue('Root')],
      );
      final child = ProviderContainer(
        parent: root,
        overrides: [tenantScope.overrideWithValue('Child')],
      );

      final mutEvents = <MutationState<String>>[];
      final userSub = child.listen<AsyncValue<String>>(userProv, (_, _) {});
      final mutSub = child.listen<MutationState<String>>(
        userProv.renameMut,
        (_, next) => mutEvents.add(next),
      );
      final notifSub = child.listen<_ScopedAsyncUserProvider>(
        userProv.notifier,
        (_, _) {},
      );

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(await child.read(userProv.future), 'user:Child');

      // Invoking mutation on child must notify child's migrated renameMut listener
      expect(await child.invoke(userProv.rename('Alice')), 'Alice:Child');
      await Future<void>.delayed(Duration.zero);
      expect(mutEvents.any((e) => e is PendingMutationState<String>), isTrue);
      expect(mutEvents.last, isA<SuccessMutationState<String>>());

      // Post-await ref.scope syncs before ref.state write when root built first
      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      final partialScoped = AsyncProvider<String>((ref) async {
        await gate1.future;
        final t = ref.scope(tenantScope);
        ref.state = AsyncData<String>('partial:$t');
        await gate2.future;
        return 'done:$t';
      });
      final rootSub = root.listen<AsyncValue<String>>(partialScoped, (_, _) {});
      final childSeen = <String>[];
      final childPartialSub = child.listen<AsyncValue<String>>(
        partialScoped,
        (_, next) {
          final v = next.valueOrNull;
          if (v != null) childSeen.add(v);
        },
      );

      gate1.complete();
      await Future<void>.delayed(Duration.zero);
      gate2.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(childSeen.any((v) => v.contains('Root')), isFalse);
      expect(child.read(partialScoped), const AsyncData<String>('done:Child'));

      rootSub.close();
      childPartialSub.close();
      notifSub.close();
      mutSub.close();
      userSub.close();
      child.dispose();
      root.dispose();
    });

    test('throwing selector in isDirty transitions AsyncProvider to AsyncError, schedules autoDispose on initial throw, and does not abort sibling cascade', () async {
      var raw = 'hello';
      String? nullableRaw = raw;
      final src = Provider<String?>((_) => nullableRaw);
      final obs = _RecordingObserver();
      final c = ProviderContainer(observers: [obs]);

      final derivedAsync = AsyncProvider<int>(
        (ref) async => ref.watch(src.select((s) => s!.length)),
      );
      expect(await c.read(derivedAsync.future), 5);

      nullableRaw = null;
      c.invalidate(src);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(derivedAsync), isA<AsyncError<int>>());
      expect(obs.fails.length, 1);

      // Initial selector throw schedules autoDispose on newly ensured upstream node
      var adDisposed = 0;
      final adSrc = Provider<int>(
        (ref) {
          ref.onDispose(() => adDisposed++);
          return 1;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );
      final badWatcher = Provider<int>(
        (ref) => ref.watch(adSrc.select((_) => throw StateError('bad init'))),
      );
      expect(() => c.read(badWatcher), throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(adDisposed, 1);

      // Sibling dependent still updates when another sync dependent throws in cascade
      var n = 1;
      final rootNum = Provider<int>((_) => n);
      final throwingDep = Provider<int>((ref) {
        final v = ref.watch(rootNum);
        if (v > 1) throw StateError('sibling boom');
        return v;
      });
      final healthyDep = Provider<int>((ref) => ref.watch(rootNum) * 10);

      final s1 = c.listen<int>(throwingDep, (_, _) {});
      final s2 = c.listen<int>(healthyDep, (_, _) {});
      expect(c.read(healthyDep), 10);

      final zoneErrors = <Object>[];
      await runZonedGuarded(
        () async {
          n = 2;
          c.refresh(rootNum);
          await Future<void>.delayed(Duration.zero);
        },
        (e, _) => zoneErrors.add(e),
      );

      expect(zoneErrors.single, isA<StateError>());
      expect(c.read(healthyDep), 20);

      s1.close();
      s2.close();
      c.dispose();
    });

    test('listen fireImmediately handles re-entrant cross-container migration and cleans up watcher when callback throws', () async {
      var useScope = false;
      const userScope = Scope<String>.required('reentrantScope');
      final greeting = Provider<String>(
        (ref) => useScope ? 'Hi ${ref.scope(userScope)}' : 'Hello',
      );
      final root = ProviderContainer(
        overrides: [userScope.overrideWithValue('Root')],
      );
      final child = ProviderContainer(
        parent: root,
        overrides: [userScope.overrideWithValue('Child')],
      );

      final seen = <(String?, String)>[];
      final sub = child.listen<String>(
        greeting,
        (prev, next) {
          seen.add((prev, next));
          if (prev == null) {
            useScope = true;
            root.invalidate(greeting);
          }
        },
        fireImmediately: true,
      );
      expect(seen, [(null, 'Hello'), ('Hello', 'Hi Child')]);
      sub.close();

      // Throwing fireImmediately callback must not leak watcher on autoDispose node
      var adDisposed = 0;
      final ad = Provider<int>(
        (ref) {
          ref.onDispose(() => adDisposed++);
          return 7;
        },
        autoDispose: true,
        autoDisposeDelay: Duration.zero,
      );
      expect(
        () => root.listen<int>(
          ad,
          (_, _) => throw StateError('fire boom'),
          fireImmediately: true,
        ),
        throwsStateError,
      );
      await Future<void>.delayed(Duration.zero);
      expect(adDisposed, 1);

      child.dispose();
      root.dispose();
    });

    test('circular sync dependency introduced during rebuild throws StateError, invalidate(mutationToken) resets state without leaking, signed NaN hashes match, and superseded override cleans up mapping', () async {
      // 1) Dynamic cycle introduced during refresh/invalidate
      var introduceCycle = false;
      late final Provider<int> cycA;
      late final Provider<int> cycB;
      cycA = Provider<int>((ref) => introduceCycle ? ref.watch(cycB) + 1 : 0);
      cycB = Provider<int>((ref) => ref.watch(cycA) + 1);

      final c = ProviderContainer();
      expect(c.read(cycA), 0);
      introduceCycle = true;
      expect(() => c.refresh(cycA), throwsStateError);

      // 2) container.invalidate(mutationToken) resets state and does not leak unwatched node
      final obs = _RecordingObserver();
      final counter = _MutableCounterProvider();
      final c2 = ProviderContainer(observers: [obs]);

      // Unwatched invalidate does not allocate a node
      c2.invalidate(counter.addTok);
      expect(obs.adds, isEmpty);

      final tokSub = c2.listen<MutationState<int>>(counter.addTok, (_, _) {});
      await c2.invoke(counter.add(3));
      expect(c2.read(counter.addTok), isA<SuccessMutationState<int>>());

      c2.invalidate(counter.addTok);
      expect(c2.read(counter.addTok), isA<IdleMutationState<int>>());
      tokSub.close();

      // 3) -double.nan vs double.nan produces equal ProviderKey and hashCode
      final posNan = _RecordPositionalProvider((double.nan,));
      final negNan = _RecordPositionalProvider((-double.nan,));
      expect(posNan.key.hashCode, equals(negNan.key.hashCode));
      expect(posNan.key, equals(negNan.key));

      // 4) Duplicate override cleans up superseded _overrideToOriginKey entry
      final origin = Provider<int>((_) => 1);
      final ov1 = Provider<int>((_) => 10);
      final ov2 = Provider<int>((_) => 20);
      final c3 = ProviderContainer(
        overrides: [origin.overrideWith(ov1), origin.overrideWith(ov2)],
      );
      expect(c3.read(origin), 20);
      expect(c3.read(ov1), 10);

      c.dispose();
      c2.dispose();
      c3.dispose();
    });
  });

  group('Review Round 5 regressions', () {
    test(
      'positional Record Provider.args compares const vs growable collections structurally',
      () {
        final constProv = _RecordPositionalProvider((
          const <String>['news', 'tech'],
          const <String, int>{'page': 1},
          const <int>{10, 20},
        ));
        final runtimeProv = _RecordPositionalProvider((
          <String>['news', 'tech'],
          <String, int>{'page': 1},
          <int>{20, 10},
        ));

        expect(constProv.key, equals(runtimeProv.key));
        expect(constProv.key.hashCode, equals(runtimeProv.key.hashCode));

        final nestedConst = _RecordPositionalProvider(((const <String>['a'],),));
        final nestedRuntime = _RecordPositionalProvider(((<String>['a'],),));
        expect(nestedConst.key, equals(nestedRuntime.key));
        expect(nestedConst.key.hashCode, equals(nestedRuntime.key.hashCode));

        final c = ProviderContainer(
          overrides: [constProv.overrideWithValue(99)],
        );
        expect(c.read(runtimeProv), 99);
        c.dispose();
      },
    );

    test(
      'ProviderSelect.rebind handles covariant Selected subtypes safely and chained select preserves baseline on suppressed updates',
      () async {
        var current = 0;
        final source = Provider<int>((_) => current);
        final c = ProviderContainer();

        // 1) Sibling subtype (int -> double) and subtype-to-supertype (int -> num) rebind under ProviderListenable<num>
        final intSelect = source.select<int>((v) => v);
        final doubleSelect =
            source.select<double>((v) => v + 0.5) as ProviderSelect<Object?, num>;
        final numSelect =
            source.select<num>((v) => v) as ProviderSelect<Object?, num>;
        final updatedIntSelect =
            source.select<int>((v) => v + 1) as ProviderSelect<Object?, num>;

        final sub = c.listen<num>(intSelect, (_, _) {});
        expect(doubleSelect.rebind(sub), isFalse);
        expect(numSelect.rebind(sub), isFalse);
        expect(updatedIntSelect.rebind(sub), isTrue);
        expect(sub.read(), 1);
        sub.close();

        // 2) Chained select with custom tolerance equals does not drift baseline on inner suppression
        final chained = source
            .select<int>((v) => v, equals: (a, b) => (a - b).abs() < 2)
            .select<int>((v) => v, equals: (a, b) => (a - b).abs() < 5);

        final events = <(int?, int)>[];
        final chainSub = c.listen<int>(
          chained,
          (prev, next) => events.add((prev, next)),
        );

        // 0 -> 3: outer passes (|0-3|=3 >= 2), inner suppresses (|0-3|=3 < 5)
        current = 3;
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // 3 -> 4: outer suppresses (|3-4|=1 < 2)
        current = 4;
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // 4 -> 6: outer passes (|3-6|=3 >= 2), inner compares against 0 (|0-6|=6 >= 5)
        current = 6;
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, [(0, 6)]);

        chainSub.close();
        c.dispose();
      },
    );

    test(
      '3-level nested ProviderContainer hierarchy (root -> mid -> leaf) probes top-down and localizes at exact owner level',
      () async {
        final midScope = Scope<String>.required('midScope');
        final leafScope = Scope<String>.required('leafScope');

        final globalP = Provider<(String, Object)>((_) => ('global', Object()));
        final midScopedP = Provider<(String, Object)>(
          (ref) => ('mid:${ref.scope(midScope)}', Object()),
        );
        final leafScopedP = Provider<(String, Object)>(
          (ref) => (
            'leaf:${ref.scope(midScope)}:${ref.scope(leafScope)}',
            Object(),
          ),
        );

        final midGate = Completer<void>();
        final midAsyncP = AsyncProvider<String>((ref) async {
          await midGate.future;
          return 'asyncMid:${ref.scope(midScope)}';
        });

        final leafGate = Completer<void>();
        final leafAsyncP = AsyncProvider<String>((ref) async {
          await leafGate.future;
          return 'asyncLeaf:${ref.scope(midScope)}:${ref.scope(leafScope)}';
        });

        final rootObs = _RecordingObserver();
        final midObs = _RecordingObserver();
        final leafObs = _RecordingObserver();

        final root = ProviderContainer(observers: [rootObs]);
        final mid = ProviderContainer(
          parent: root,
          overrides: [midScope.overrideWithValue('M')],
          observers: [midObs],
        );
        final leaf = ProviderContainer(
          parent: mid,
          overrides: [leafScope.overrideWithValue('L')],
          observers: [leafObs],
        );

        // Sync top-down localization & exact node sharing
        final gFromLeaf = leaf.read(globalP);
        final gFromRoot = root.read(globalP);
        expect(gFromLeaf.$1, 'global');
        expect(identical(gFromLeaf.$2, gFromRoot.$2), isTrue);

        final mFromLeaf = leaf.read(midScopedP);
        final mFromMid = mid.read(midScopedP);
        expect(mFromLeaf.$1, 'mid:M');
        expect(identical(mFromLeaf.$2, mFromMid.$2), isTrue);
        expect(() => root.read(midScopedP), throwsStateError);

        final lFromLeaf = leaf.read(leafScopedP);
        final lFromLeaf2 = leaf.read(leafScopedP);
        expect(lFromLeaf.$1, 'leaf:M:L');
        expect(identical(lFromLeaf.$2, lFromLeaf2.$2), isTrue);
        expect(() => mid.read(leafScopedP), throwsStateError);

        // Observer adds occurred only on each provider's true owning container
        expect(rootObs.adds.length, 1);
        expect(midObs.adds.length, 1);
        expect(leafObs.adds.length, 1);

        // Post-await async localization across 3 levels
        final midFut = leaf.read(midAsyncP.future);
        final leafFut = leaf.read(leafAsyncP.future);
        midGate.complete();
        leafGate.complete();

        expect(await midFut, 'asyncMid:M');
        expect(await mid.read(midAsyncP.future), 'asyncMid:M');
        expect(await leafFut, 'asyncLeaf:M:L');

        leaf.dispose();
        mid.dispose();
        root.dispose();
      },
    );

    test(
      'child.refresh, child.invalidate, and child.refreshValue dynamically localize to child, and root.reset() does not cancel localized child .future',
      () async {
        final childScope = Scope<String>.required('childScope');
        var readChildScopeSync = false;
        final dynamicSync = Provider<String>((ref) {
          if (readChildScopeSync) {
            return 'localized:${ref.scope(childScope)}';
          }
          return 'shared';
        });

        var readChildScopeInvalidate = false;
        final dynamicSyncInv = Provider<String>((ref) {
          if (readChildScopeInvalidate) {
            return 'inv:${ref.scope(childScope)}';
          }
          return 'inv-shared';
        });

        var readChildScopeAsync = false;
        final dynamicAsync = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          if (readChildScopeAsync) {
            return 'asyncLocalized:${ref.scope(childScope)}';
          }
          return 'asyncShared';
        });

        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C1')],
        );

        expect(child.read(dynamicSync), 'shared');
        expect(child.read(dynamicSyncInv), 'inv-shared');
        expect(await child.read(dynamicAsync.future), 'asyncShared');

        // 1) child.refresh localizes dynamically
        readChildScopeSync = true;
        expect(child.refresh(dynamicSync), 'localized:C1');
        expect(child.read(dynamicSync), 'localized:C1');

        // 2) child.invalidate localizes dynamically
        readChildScopeInvalidate = true;
        child.invalidate(dynamicSyncInv);
        expect(child.read(dynamicSyncInv), 'inv:C1');

        // 3) child.refreshValue localizes post-await dynamically
        readChildScopeAsync = true;
        expect(await child.refreshValue(dynamicAsync), 'asyncLocalized:C1');
        expect(await child.read(dynamicAsync.future), 'asyncLocalized:C1');

        // 4) root.reset() does not cancel an already-localized child .future
        final step1 = Completer<void>();
        final step2 = Completer<void>();
        final slowChildScoped = AsyncProvider<String>((ref) async {
          await step1.future;
          final s = ref.scope(childScope);
          await step2.future;
          return 'done:$s';
        });

        final fut = child.read(slowChildScoped.future);
        // Complete step1 on root probe -> triggers post-await localization to child,
        // which restarts build on child and awaits step2 (after step1 is already completed).
        step1.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Now slowChildScoped is localized on child and awaiting step2.
        // Resetting root must NOT cancel child's future!
        root.reset();
        step2.complete();
        expect(await fut, 'done:C1');

        child.dispose();
        root.dispose();
      },
    );

    test(
      'container.reset() rebuilds and re-links all remaining watched providers even when an earlier watched sync provider throws',
      () async {
        var depVal = 1;
        final dep = Provider<int>((_) => depVal);

        var beforeRuns = 0;
        final watchedBefore = Provider<int>((_) => ++beforeRuns);

        var shouldFail = false;
        final watchedFailing = Provider<int>((ref) {
          final v = ref.watch(dep);
          if (shouldFail) {
            throw StateError('boom during reset');
          }
          return v * 10;
        });

        var afterRuns = 0;
        final watchedAfter = Provider<int>((ref) {
          afterRuns++;
          return ref.watch(dep) * 100;
        });

        final c = ProviderContainer();
        final subBefore = c.listen<int>(watchedBefore, (_, _) {});
        final subFailing = c.listen<int>(watchedFailing, (_, _) {});
        final afterEvents = <(int?, int)>[];
        final subAfter = c.listen<int>(
          watchedAfter,
          (prev, next) => afterEvents.add((prev, next)),
        );

        expect(beforeRuns, 1);
        expect(afterRuns, 1);

        shouldFail = true;
        depVal = 2;
        expect(() => c.reset(), throwsStateError);

        // Both watchedBefore and watchedAfter rebuilt during reset()
        expect(beforeRuns, 2);
        expect(afterRuns, 2);
        expect(c.read(watchedAfter), 200);

        // Dependency edges for both watchedAfter and watchedFailing remain intact after recovery
        shouldFail = false;
        depVal = 3;
        c.refresh(dep);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(watchedAfter), 300);
        expect(c.read(watchedFailing), 30);
        expect(afterEvents.last, (200, 300));

        subBefore.close();
        subFailing.close();
        subAfter.close();
        c.dispose();
      },
    );
  });

  group('Review Round 6 regressions', () {
    test(
      'cross-container invoke dynamically localizes on scope/provider overrides, unpins post-await ancestor probe, and forwards queued mutations',
      () async {
        // 1) Post-await AsyncProvider invoked on child before build completes
        final tenantScope = Scope<String>.required('r6Tenant');
        final buildGate = Completer<void>();
        final saveGate = Completer<void>();
        final userProv = _R6ScopedAsyncProvider(tenantScope, buildGate);

        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [tenantScope.overrideWithValue('Child')],
        );

        // Start save() on child while buildGate is still pending on root's probe
        final saveFut = child.invoke(
          userProv.saveWithoutScopeRead('Alice', saveGate),
        );
        await Future<void>.delayed(Duration.zero);

        // Resume buildGate -> build hits ref.scope(tenantScope) on root.
        // In-flight child mutation must release root's keepAlive pin so root evicts
        // its probe node cleanly with ZERO providerDidFail on root!
        buildGate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(rootObs.fails, isEmpty);

        // Complete saveGate -> state and MutationState land on child!
        saveGate.complete();
        expect(await saveFut, 'saved:Alice');
        expect(child.read(userProv).valueOrNull, 'saved:Alice');
        expect(
          child.read(userProv.saveTok),
          isA<SuccessMutationState<String>>(),
        );
        expect(root.read(userProv.saveTok), isA<IdleMutationState<String>>());

        // 2) 3-level action controller (build has no deps) with optimistic write & Concurrency.queue
        final midScope = Scope<String>.required('r6Mid');
        final leafScope = Scope<String>.required('r6Leaf');
        final controller = _R6ActionController(midScope, leafScope);

        final mid = ProviderContainer(
          parent: root,
          overrides: [midScope.overrideWithValue('M')],
        );
        final leaf = ProviderContainer(
          parent: mid,
          overrides: [leafScope.overrideWithValue('L')],
        );

        final qGate1 = Completer<void>();
        final qGate2 = Completer<void>();
        final order = <String>[];

        final q1 = leaf.invoke(controller.submitQueued('first', qGate1, order));
        final q2 = leaf.invoke(controller.submitQueued('second', qGate2, order));
        await Future<void>.delayed(Duration.zero);

        qGate1.complete();
        expect(await q1, 'first:M:L');
        // root and mid must remain untouched ('idle' / IdleMutationState)
        expect(root.read(controller), 'idle');
        expect(mid.read(controller), 'idle');
        expect(root.read(controller.submitTok), isA<IdleMutationState<String>>());
        expect(mid.read(controller.submitTok), isA<IdleMutationState<String>>());

        qGate2.complete();
        expect(await q2, 'second:M:L');
        expect(order, ['start:first', 'end:first', 'start:second', 'end:second']);
        expect(leaf.read(controller), 'done:second:M:L');
        expect(
          leaf.read(controller.submitTok),
          isA<SuccessMutationState<String>>(),
        );

        leaf.dispose();
        mid.dispose();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'child.invalidate, child.refresh, and child.refreshValue do not freeze or half-dispose watched ancestor nodes, and surviving ancestor ref.listen stays active',
      () async {
        final tenantScope = Scope<String>.required('r6SharedTenant');
        var useScopeAsync = false;
        final dynamicAsync = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          return useScopeAsync ? 'async:${ref.scope(tenantScope)}' : 'shared';
        });

        var triggerVal = 0;
        final triggerP = Provider<int>((_) => triggerVal);
        var useScopeSync = false;
        final rootSyncListenEvents = <int>[];
        final dynamicSync = Provider<String>((ref) {
          ref.listen<int>(triggerP, (_, next) {
            if (identical(ref.container.getScope(tenantScope), 'Root')) {
              rootSyncListenEvents.add(next);
            }
          });
          return useScopeSync ? 'sync:${ref.scope(tenantScope)}' : 'syncShared';
        });

        final root = ProviderContainer(
          overrides: [tenantScope.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenantScope.overrideWithValue('Child')],
        );

        final rootAsyncSub = root.listen<AsyncValue<String>>(
          dynamicAsync,
          (_, _) {},
        );
        final rootSyncSub = root.listen<String>(dynamicSync, (_, _) {});

        expect(await root.read(dynamicAsync.future), 'shared');
        expect(await child.read(dynamicAsync.future), 'shared');
        expect(child.read(dynamicSync), 'syncShared');

        // Flip async to scoped and call child.refreshValue -> child localizes AND root finishes rebuilding!
        useScopeAsync = true;
        expect(await child.refreshValue(dynamicAsync), 'async:Child');
        expect(await root.read(dynamicAsync.future), 'async:Root');
        expect(
          (root.read(dynamicAsync) as AsyncData<String>).isRefreshing,
          isFalse,
        );

        // Flip sync to scoped and call child.refresh -> child localizes AND root rebuilds with live ref.listen!
        useScopeSync = true;
        expect(child.refresh(dynamicSync), 'sync:Child');
        expect(root.read(dynamicSync), 'sync:Root');

        triggerVal = 7;
        root.refresh(triggerP);
        await Future<void>.delayed(Duration.zero);
        expect(rootSyncListenEvents, [7]);

        // Surviving post-await ancestor node keeps ref.listen active after child probe localizes
        final postGate = Completer<void>();
        final rootPostListenEvents = <int>[];
        final postAsync = AsyncProvider<String>((ref) async {
          ref.listen<int>(triggerP, (_, next) {
            if (ref.container.getScope(tenantScope) == 'Root') {
              rootPostListenEvents.add(next);
            }
          });
          await postGate.future;
          return 'post:${ref.scope(tenantScope)}';
        });

        // Child triggers initial probe on root; root also attaches a watcher while in-flight
        final childPostFut = child.read(postAsync.future);
        final rootPostSub = root.listen<AsyncValue<String>>(postAsync, (_, _) {});
        postGate.complete();

        expect(await childPostFut, 'post:Child');
        expect(await root.read(postAsync.future), 'post:Root');

        triggerVal = 42;
        root.refresh(triggerP);
        await Future<void>.delayed(Duration.zero);
        expect(rootPostListenEvents, [42]);

        rootPostSub.close();
        rootAsyncSub.close();
        rootSyncSub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'permanent _depSub keeps dependent updates ahead of external/cross-container listeners after refresh and flushes pending cascade on ref.read / sub.read',
      () async {
        // 1) Single-container listener reading derived provider after refresh
        var count = 1;
        final a = Provider<int>((_) => count);
        final b = Provider<int>((ref) => ref.watch(a) * 10);

        final c = ProviderContainer();
        expect(c.read(b), 10);

        final seenBFromAListener = <int>[];
        final subB = c.listen<int>(b, (_, _) {});
        final subA = c.listen<int>(a, (_, _) {
          seenBFromAListener.add(c.read(b));
          seenBFromAListener.add(subB.read());
        });

        count = 2;
        c.refresh(a);
        await Future<void>.delayed(Duration.zero);
        expect(seenBFromAListener, [20, 20]);
        subA.close();
        subB.close();

        // 2) Cross-container diamond after root.refresh(a) executes glitch-free in 1 build
        final childScope = Scope<String>.required('r6DiamondScope');
        final child = ProviderContainer(
          parent: c,
          overrides: [childScope.overrideWithValue('C')],
        );
        var diamondBuilds = 0;
        final diamondValues = <String>[];
        final childDiamond = Provider<String>((ref) {
          diamondBuilds++;
          final val =
              '${ref.scope(childScope)}:${ref.watch(a)}:${ref.watch(b)}';
          diamondValues.add(val);
          return val;
        });

        final subDiamond = child.listen<String>(childDiamond, (_, _) {});
        expect(child.read(childDiamond), 'C:2:20');
        diamondBuilds = 0;
        diamondValues.clear();

        count = 3;
        c.refresh(a);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(diamondBuilds, 1);
        expect(diamondValues, ['C:3:30']);
        subDiamond.close();

        // 3) Conditional ref.read(branchD) inside active cascade flushes branchD on demand
        var rootVal = 0;
        final rootA = Provider<int>((_) => rootVal);
        final branchB = Provider<int>((ref) => ref.watch(rootA));
        final branchD = Provider<int>((ref) => ref.watch(rootA) * 100);
        final mid = Provider<int>((ref) {
          final bv = ref.watch(branchB);
          return bv > 0 ? ref.read(branchD) : -1;
        });

        final subMid = c.listen<int>(mid, (_, _) {});
        final subD = c.listen<int>(branchD, (_, _) {});
        expect(c.read(mid), -1);
        expect(c.read(branchD), 0);

        rootVal = 1;
        c.refresh(rootA);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(mid), 100);

        subMid.close();
        subD.close();
        child.dispose();
        c.dispose();
      },
    );

    test(
      'disposed ancestor blocks child probe resurrection, 3-level .future handles intermediate mid reset/dispose, and child re-override preserves superseded ancestor provider identity',
      () async {
        // 1) Disposed ancestor cannot resurrect zombie nodes via child probe
        final rootObs = _RecordingObserver();
        final someScope = Scope<int>.required('r6DisposedScope');
        var zombieBuilt = false;
        final unoverriddenP = Provider<int>((_) {
          zombieBuilt = true;
          return 1;
        });

        final deadRoot = ProviderContainer(observers: [rootObs]);
        final orphanChild = ProviderContainer(
          parent: deadRoot,
          overrides: [someScope.overrideWithValue(1)],
        );
        deadRoot.dispose();

        expect(() => orphanChild.read(unoverriddenP), throwsStateError);
        expect(zombieBuilt, isFalse);
        expect(rootObs.adds, isEmpty);
        orphanChild.dispose();

        // 2) 3-level leaf.read(midAsyncP.future) cancels on mid.reset() and mid.dispose()
        final midScope = Scope<String>.required('r6MidFuture');
        final leafScope = Scope<String>.required('r6LeafFuture');

        var step1 = Completer<void>();
        var step2 = Completer<void>();
        final midAsyncP = AsyncProvider<String>((ref) async {
          await step1.future;
          final s = ref.scope(midScope);
          await step2.future;
          return 'mid:$s';
        });

        final root = ProviderContainer();
        final mid = ProviderContainer(
          parent: root,
          overrides: [midScope.overrideWithValue('M')],
        );
        final leaf = ProviderContainer(
          parent: mid,
          overrides: [leafScope.overrideWithValue('L')],
        );

        final fut1 = leaf.read(midAsyncP.future);
        step1.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // midAsyncP is now localized on mid and awaiting step2.
        // mid.reset() must reject fut1 with CancelledMutation!
        mid.reset();
        await expectLater(fut1, throwsA(isA<CancelledMutation>()));

        // Start a second run, localize to mid, and dispose mid -> rejects without deadlock!
        step1 = Completer<void>();
        step2 = Completer<void>();
        final fut2 = leaf.read(midAsyncP.future);
        step1.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        mid.dispose();
        await expectLater(fut2, throwsA(isA<CancelledMutation>()));
        leaf.dispose();
        root.dispose();

        // 3) Child re-override does not hijack direct reads of superseded ancestor override provider
        final origin = Provider<int>((_) => 1);
        final rootImpl = Provider<int>((_) => 10);
        final childImpl = Provider<int>((_) => 20);

        final pRoot = ProviderContainer(
          overrides: [origin.overrideWith(rootImpl)],
        );
        final pChild = ProviderContainer(
          parent: pRoot,
          overrides: [origin.overrideWith(childImpl)],
        );

        expect(pRoot.read(origin), 10);
        expect(pRoot.read(rootImpl), 10);
        expect(pChild.read(origin), 20);
        expect(pChild.read(childImpl), 20);
        expect(pChild.read(rootImpl), 10);

        pChild.dispose();
        pRoot.dispose();
      },
    );
  });

  group('Review Round 7 regressions', () {
    test(
      'ProviderKey Map/Set deep equality preserves transitivity on deep-equal collection keys, symmetry on custom-equality collections, and O(N) hash-bucketed matching',
      () {
        // 1) Transitivity on Map with distinct deep-equal List keys
        final k1 = <int>[1];
        final k2 = <int>[1];
        final p1 = _RecordPositionalProvider(({k1: 'a', k2: 'b'},));
        final p2 = _RecordPositionalProvider(({k1: 'b', k2: 'a'},));
        final p3 = _RecordPositionalProvider(({<int>[1]: 'b', <int>[1]: 'a'},));

        expect(p1.key.hashCode, equals(p2.key.hashCode));
        expect(p1.key.hashCode, equals(p3.key.hashCode));
        expect(p1.key, equals(p3.key));
        expect(p2.key, equals(p3.key));
        expect(p1.key, equals(p2.key));

        // 2) Symmetry & hash consistency with case-insensitive SplayTreeMap / SplayTreeSet
        final ciMap = SplayTreeMap<String, int>(
          (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
        )..['abc'] = 1;
        final stdMapUpper = <String, int>{'ABC': 1};
        final stdMapLower = <String, int>{'abc': 1};

        final ciMapProv = _RecordPositionalProvider((ciMap,));
        final upperMapProv = _RecordPositionalProvider((stdMapUpper,));
        final lowerMapProv = _RecordPositionalProvider((stdMapLower,));

        expect(ciMapProv.key == upperMapProv.key, isFalse);
        expect(upperMapProv.key == ciMapProv.key, isFalse);
        expect(ciMapProv.key, equals(lowerMapProv.key));
        expect(lowerMapProv.key, equals(ciMapProv.key));

        final ciSet1 = SplayTreeSet<String>(
          (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
        )..add('abc');
        final ciSet2 = SplayTreeSet<String>(
          (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
        )..add('ABC');
        expect(
          _RecordPositionalProvider((ciSet1,)).key ==
              _RecordPositionalProvider((ciSet2,)).key,
          isFalse,
        );

        // 3) >8 element hash-bucketed Set & Map with colliding keys
        final bigSetA = <Object>{
          for (var i = 0; i < 12; i++) _CollidingArg('item-$i'),
        };
        final bigSetB = <Object>{
          for (var i = 11; i >= 0; i--) _CollidingArg('item-$i'),
        };
        final bigMapA = <Object, List<int>>{
          for (var i = 0; i < 12; i++) _CollidingArg('k-$i'): <int>[i, i + 1],
        };
        final bigMapB = <Object, List<int>>{
          for (var i = 11; i >= 0; i--) _CollidingArg('k-$i'): <int>[i, i + 1],
        };
        final bigA = _RecordPositionalProvider((bigSetA, bigMapA));
        final bigB = _RecordPositionalProvider((bigSetB, bigMapB));
        expect(bigA.key, equals(bigB.key));
        expect(bigA.key.hashCode, equals(bigB.key.hashCode));
      },
    );

    test(
      'chained ProviderSelect tracks per-stage accepted baselines across multi-stage updates and rebind updates settled baselines on dynamic parameter changes',
      () async {
        // 1) Multi-stage select where Stage 1 changes (id: 1 -> 2 -> 1) while Stage 2 suppresses step 2 ('Alice' -> 'Alice' -> 'Bob')
        var state = (0, const _R7Item(1, 'Alice'));
        final source = Provider<(int, _R7Item)>((_) => state);
        final labelSelect = source
            .select((s) => s.$2)
            .select((item) => item.label);
        final derived = Provider<String>((ref) => ref.watch(labelSelect));

        final c = ProviderContainer();
        final listenEvents = <(String?, String)>[];
        final sub = c.listen<String>(
          labelSelect,
          (prev, next) => listenEvents.add((prev, next)),
        );
        final derivedSub = c.listen<String>(derived, (_, _) {});
        expect(c.read(derived), 'Alice');

        // Step 2: id 1 -> 2, label stays 'Alice' (stage 1 advances, stage 2 suppresses)
        state = (1, const _R7Item(2, 'Alice'));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(listenEvents, isEmpty);
        expect(c.read(derived), 'Alice');

        // Step 3: id 2 -> 1, label changes 'Alice' -> 'Bob' (must NOT compare against stale id 1!)
        state = (2, const _R7Item(1, 'Bob'));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(listenEvents, [('Alice', 'Bob')]);
        expect(c.read(derived), 'Bob');
        sub.close();
        derivedSub.close();

        // 2) rebind after suppressed update when dynamic threshold parameter changes
        var count = 0;
        final counter = Provider<int>((_) => count);
        final thresholdEvents = <(bool?, bool)>[];
        final threshSub = c.listen<bool>(
          counter.select((v) => v >= 100),
          (prev, next) => thresholdEvents.add((prev, next)),
        );
        expect(threshSub.read(), isFalse);

        // 0 -> 50 (suppressed under threshold = 100)
        count = 50;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);
        expect(thresholdEvents, isEmpty);

        // Rebind to threshold = 40 while settled at count = 50 -> read() is true and baseline advances to true
        final nextSelect =
            counter.select((v) => v >= 40) as ProviderSelect<int, bool>;
        expect(nextSelect.rebind(threshSub), isTrue);
        expect(threshSub.read(), isTrue);

        // 50 -> 30 -> must transition true -> false and notify listener!
        count = 30;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);
        expect(thresholdEvents, [(true, false)]);
        expect(threshSub.read(), isFalse);

        threshSub.close();
        c.dispose();
      },
    );

    test(
      'cross-container Call migration transfers cacheSet, keepAlive, listen, and emit, avoids rollback glitches or ancestor clobbering, and serializes cross-owner token queues',
      () async {
        final tenant = Scope<String>.required('r7CallTenant');
        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        // 1) ref.cacheSet, ref.keepAlive, and ref.listen migrate cleanly from root to child
        var autoDisposedChild = 0;
        final adProv = Provider<String>(
          (ref) {
            ref.onDispose(() {
              if (identical(ref.container, child)) autoDisposedChild++;
            });
            return 'idle';
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );

        final inCallListenLog = <String>[];
        final (cachedInChild, returnedLink) = await child.invoke(
          adProv.run<(String?, KeepAliveLink)>((ref) async {
            ref.cacheSet(#r7Key, 'secretVal');
            final link = ref.keepAlive();
            ref.listen<String>(adProv, (_, next) => inCallListenLog.add(next));
            await Future<void>.delayed(Duration.zero);
            final t = ref.scope(tenant);
            ref.state = 'active:$t';
            await Future<void>.delayed(Duration.zero);
            return (ref.cache<String>(#r7Key), link);
          }),
        );

        expect(cachedInChild, 'secretVal');
        expect(inCallListenLog, ['active:Child']);
        // Verify root cache was rolled back (not polluted)
        final rootSawCache = await root.invoke(
          adProv.run<String?>((ref) async => ref.cache<String>(#r7Key)),
        );
        expect(rootSawCache, isNull);

        // Child node stays alive because keepAlive() migrated to child!
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(autoDisposedChild, 0);
        expect(child.read(adProv), 'active:Child');

        // Closing the migrated KeepAliveLink now disposes child's autoDispose node
        returnedLink.close();
        await Future<void>.delayed(Duration.zero);
        expect(autoDisposedChild, 1);

        // 2) ref.emit inside AsyncProvider.run migrates single-subscription stream to child
        final streamCtrl = StreamController<String>();
        final streamProv = AsyncProvider<String>((_) async => 'init');
        await child.invoke(
          streamProv.run<void>((ref) async {
            ref.emit<String>(streamCtrl.stream);
            streamCtrl.add('before-mig');
            await Future<void>.delayed(Duration.zero);
            final t = ref.scope(tenant);
            streamCtrl.add('after:$t');
            await Future<void>.delayed(Duration.zero);
          }),
        );
        expect(child.read(streamProv).valueOrNull, 'after:Child');
        await streamCtrl.close();

        // 3a) Zero spurious 'saving -> idle -> saving' or duplicate Pending glitch on child listeners
        final glitchProv = _R7GlitchCheckProvider(tenant);
        final childStateEvents = <String>[];
        final childTokEvents = <MutationState<String>>[];
        final cStateSub = child.listen<String>(
          glitchProv,
          (_, next) => childStateEvents.add(next),
        );
        final cTokSub = child.listen<MutationState<String>>(
          glitchProv.saveTok,
          (_, next) => childTokEvents.add(next),
        );

        final saveGate = Completer<void>();
        final saveFut = child.invoke(glitchProv.save(saveGate));
        await Future<void>.delayed(Duration.zero);
        expect(childStateEvents, ['saving']);
        expect(childTokEvents.length, 1);
        expect(childTokEvents.single, isA<PendingMutationState<String>>());

        saveGate.complete();
        expect(await saveFut, 'done:Child');
        await Future<void>.delayed(Duration.zero);

        expect(root.read(glitchProv), 'idle');
        expect(childStateEvents, ['saving', 'done:Child']);
        expect(childTokEvents.length, 2);
        expect(childTokEvents[0], isA<PendingMutationState<String>>());
        expect(childTokEvents[1], isA<SuccessMutationState<String>>());
        cStateSub.close();
        cTokSub.close();

        // 3b) Concurrent independent root state update during await is never clobbered on migration
        final glitchProv2 = _R7GlitchCheckProvider(tenant);
        final saveGate2 = Completer<void>();
        final saveFut2 = child.invoke(glitchProv2.save(saveGate2));
        await Future<void>.delayed(Duration.zero);

        await root.invoke(
          glitchProv2.run<void>((ref) async {
            ref.state = 'root-independent-v2';
          }),
        );
        expect(root.read(glitchProv2), 'root-independent-v2');

        saveGate2.complete();
        expect(await saveFut2, 'done:Child');
        expect(root.read(glitchProv2), 'root-independent-v2');
        expect(child.read(glitchProv2), 'done:Child');

        // 4) Concurrency.queue across distinct call.owner sharing tok.owner serializes without runId collision
        final tokHost = Provider<int>((_) => 0);
        final sharedQueueTok = tokHost.mutation<String>(#sharedQ);
        final childOverriddenWorker = Provider<int>((_) => 1);
        final childWithWorker = ProviderContainer(
          parent: root,
          overrides: [
            tenant.overrideWithValue('ChildW'),
            childOverriddenWorker.overrideWithValue(2),
          ],
        );

        final gateA = Completer<void>();
        final seq = <String>[];
        final runA = childWithWorker.invoke(
          childOverriddenWorker.mutate(
            sharedQueueTok,
            (ref) async {
              seq.add('A:start');
              await gateA.future;
              seq.add('A:end');
              return 'A';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final runB = childWithWorker.invoke(
          tokHost.mutate(
            sharedQueueTok,
            (ref) async {
              seq.add('B:start:${ref.scope(tenant)}');
              seq.add('B:end');
              return 'B';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(seq, ['A:start']);

        gateA.complete();
        expect(await runA, 'A');
        expect(await runB, 'B');
        expect(seq, ['A:start', 'A:end', 'B:start:ChildW', 'B:end']);

        childWithWorker.dispose();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'post-await AsyncProvider probe handles pre-await keepAlive(), user try/catch, cross-container .notifier watchers, and remembers probe override dependencies across sibling children',
      () async {
        final childOnly = Scope<String>.required('r7ChildOnly');
        final tenant = Scope<String>.required('r7Tenant');

        // 1) Pre-await ref.keepAlive() + cross-container .notifier watcher + sibling dependency memory
        var rootBuildAttempts = 0;
        late ProviderContainer root;
        final keepAliveAsync = AsyncProvider<String>(
          (ref) async {
            if (identical(ref.container, root)) {
              rootBuildAttempts++;
            }
            ref.keepAlive();
            await Future<void>.delayed(Duration.zero);
            return 'secret:${ref.scope(childOnly)}';
          },
          autoDispose: true,
        );

        final rootObs = _RecordingObserver();
        root = ProviderContainer(observers: [rootObs]);
        final child1 = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );
        final child2 = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C2')],
        );

        // Attach .notifier listener on child1 BEFORE reading .future (starts probe on root)
        final notifierSub = child1.listen<AsyncProvider<String>>(
          keepAliveAsync.notifier,
          (_, _) {},
        );
        expect(await child1.read(keepAliveAsync.future), 'secret:C1');

        // Zero failures on root, balanced add/dispose on root
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));
        expect(rootBuildAttempts, 1);

        // Sibling child2 localizes immediately WITHOUT re-probing root!
        expect(await child2.read(keepAliveAsync.future), 'secret:C2');
        expect(rootBuildAttempts, 1);
        notifierSub.close();

        // 2) User try/catch around post-await ref.scope does not corrupt root with fallback value
        final caughtAsync = AsyncProvider<String>((ref) async {
          try {
            await Future<void>.delayed(Duration.zero);
            return 'ok:${ref.scope(tenant)}';
          } catch (_) {
            return 'corrupted-fallback';
          }
        });

        final tRoot = ProviderContainer(
          overrides: [tenant.overrideWithValue('root')],
        );
        final tChild = ProviderContainer(
          parent: tRoot,
          overrides: [tenant.overrideWithValue('child')],
        );

        expect(await tChild.read(caughtAsync.future), 'ok:child');
        expect(await tRoot.read(caughtAsync.future), 'ok:root');

        tChild.dispose();
        tRoot.dispose();
        child2.dispose();
        child1.dispose();
        root.dispose();
      },
    );
  });

  group('Review Round 8 regressions', () {
    test(
      '_SelectDepCheck.isDirty and _advanceStages preserve acceptedStages across transient rebuild/selector errors',
      () async {
        // 1) Derived provider throwing transient error after select dependency changes
        var pair = (1, 'init');
        final src = Provider<(int, String)>((_) => pair);
        final derived = Provider<String>((ref) {
          final s = ref.watch(src.select((v) => v.$2));
          if (s == 'bad') {
            throw StateError('transient derived failure');
          }
          return 'ok:$s';
        });

        final c = ProviderContainer();
        expect(c.read(derived), 'ok:init');

        // Trigger transient failure in derived rebuild (delivered via async broadcast cascade)
        final transientErrors = <Object>[];
        await runZonedGuarded(() async {
          pair = (2, 'bad');
          c.invalidate(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => transientErrors.add(e));
        expect(transientErrors.length, 1);
        expect(transientErrors.single, isA<StateError>());

        // Next update to a valid value ('recovered') MUST still detect dirty vs 'init'
        pair = (3, 'recovered');
        c.invalidate(src);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(derived), 'ok:recovered');

        // Another transient error followed by updating to 'final'
        transientErrors.clear();
        await runZonedGuarded(() async {
          pair = (4, 'bad');
          c.invalidate(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => transientErrors.add(e));
        expect(transientErrors.length, 1);

        pair = (5, 'final');
        c.invalidate(src);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(derived), 'ok:final');

        // 2) Chained select where leaf selector throws does not corrupt stage-0 baseline
        var itemPair = (0, const _R7Item(1, 'alpha'));
        final itemSrc = Provider<(int, _R7Item)>((_) => itemPair);
        final events = <String>[];
        final errors = <Object>[];

        await runZonedGuarded(() async {
          final sub = c.listen<String>(
            itemSrc
                .select((s) => s.$2)
                .select((item) {
                  if (item.label == 'explode') {
                    throw StateError('leaf boom');
                  }
                  return item.label;
                }),
            (_, next) => events.add(next),
          );

          // Stage 0 changes id 1 -> 2, leaf throws -> acceptedStages[0] must remain id 1!
          itemPair = (1, const _R7Item(2, 'explode'));
          c.refresh(itemSrc);
          await Future<void>.delayed(Duration.zero);
          expect(events, isEmpty);

          // Now id stays 2 with valid label 'beta': since acceptedStages[0] is still id 1,
          // stage 0 sees 1 != 2 and advances cleanly to 'beta'!
          itemPair = (2, const _R7Item(2, 'beta'));
          c.refresh(itemSrc);
          await Future<void>.delayed(Duration.zero);
          expect(events, ['beta']);

          sub.close();
        }, (e, _) => errors.add(e));

        expect(errors.length, 1);
        expect(errors.single, isA<StateError>());
        c.dispose();
      },
    );

    test(
      'ProviderSelect.rebind preserves multi-stage custom equals baselines when settled and handles in-flight updates after suppressed steps',
      () async {
        // 1) Settled multi-stage custom equals rebind preserves stage-0 accepted baseline
        var rawWord = 'foo';
        final wordProv = Provider<String>((_) => rawWord);
        final c = ProviderContainer();
        final wordEvents = <(String?, String)>[];

        ProviderSelect<String, String> buildSelect(int suffix) {
          return wordProv
                  .select<String>(
                    (s) => s.trim(),
                    equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
                  )
                  .select<String>((t) => '$t:$suffix')
              as ProviderSelect<String, String>;
        }

        final wordSub = c.listen<String>(
          buildSelect(1),
          (prev, next) => wordEvents.add((prev, next)),
        );
        expect(wordSub.read(), 'foo:1');

        // Suppressed stage-0 update ('foo' -> 'FOO'): no listener notification, live read sees 'FOO:1'
        rawWord = 'FOO';
        c.refresh(wordProv);
        await Future<void>.delayed(Duration.zero);
        expect(wordEvents, isEmpty);
        expect(wordSub.read(), 'FOO:1');

        // Rebind while settled with suffix = 2: stage 0 keeps accepted baseline 'foo' (since 'foo' ~= 'FOO'),
        // leaf updates accepted baseline to 'foo:2' while live read projects current 'FOO:2'
        expect(
          buildSelect(2).rebind(
            wordSub,
            (prev, next) => wordEvents.add((prev, next)),
          ),
          isTrue,
        );
        expect(wordSub.read(), 'FOO:2');

        // Subsequent distinct word 'bar' fires ('foo:2', 'bar:2'), proving stage-0 'foo' baseline was preserved!
        rawWord = 'bar';
        c.refresh(wordProv);
        await Future<void>.delayed(Duration.zero);
        expect(wordEvents, [('foo:2', 'bar:2')]);
        wordSub.close();

        // 2) In-flight update queued synchronously after a previously suppressed update + rebind
        var count = 0;
        final counter = Provider<int>((_) => count);
        final threshEvents = <(bool?, bool)>[];

        ProviderSelect<int, bool> buildThresh(int threshold) =>
            counter.select<bool>((v) => v >= threshold)
                as ProviderSelect<int, bool>;

        final threshSub = c.listen<bool>(
          buildThresh(100),
          (prev, next) => threshEvents.add((prev, next)),
        );
        expect(threshSub.read(), isFalse);

        // Step 1: 0 -> 50 (suppressed under threshold = 100) and settle microtask
        count = 50;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);
        expect(threshEvents, isEmpty);

        // Step 2: Queue 50 -> 30 synchronously (in-flight!) and immediately rebind to threshold = 40
        count = 30;
        c.refresh(counter);
        expect(
          buildThresh(40).rebind(
            threshSub,
            (prev, next) => threshEvents.add((prev, next)),
          ),
          isTrue,
        );
        await Future<void>.delayed(Duration.zero);

        // Under threshold=40, settled source 50 projected to true, then in-flight 30 transitioned true -> false!
        expect(threshEvents, [(true, false)]);
        expect(threshSub.read(), isFalse);

        threshSub.close();
        c.dispose();
      },
    );

    test(
      'listen flushes pending diamond cascade nodes before attaching and advances previous even if onData throws',
      () async {
        var rootVal = 1;
        final a = Provider<int>((_) => rootVal);
        final b = Provider<int>((ref) => ref.watch(a) * 10);
        final cNode = Provider<int>((ref) => ref.watch(a) * 100);
        final d = Provider<int>((ref) => ref.watch(b) + ref.watch(cNode));

        final container = ProviderContainer();
        expect(container.read(d), 110);

        final immediatePlain = <int>[];
        final immediateSelect = <int>[];
        ProviderSubscription<int>? plainSub;
        ProviderSubscription<int>? selectSub;

        // Listener on b attaches while d still has a pending cascade update during a's refresh
        final bSub = container.listen<int>(b, (_, next) {
          if (next == 20 && plainSub == null) {
            plainSub = container.listen<int>(
              d,
              (_, v) => immediatePlain.add(v),
              fireImmediately: true,
            );
            selectSub = container.listen<int>(
              d.select((v) => v),
              (_, v) => immediateSelect.add(v),
              fireImmediately: true,
            );
          }
        });

        rootVal = 2;
        container.refresh(a);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Both fireImmediately listeners observed the flushed post-cascade value (220) once, with no stale 110!
        expect(immediatePlain, [220]);
        expect(immediateSelect, [220]);
        bSub.close();
        plainSub?.close();
        selectSub?.close();

        // Exception in onData must still advance `previous` for subsequent events
        var step = 0;
        final p = Provider<int>((_) => step);
        final seen = <(int?, int)>[];
        final caught = <Object>[];

        await runZonedGuarded(() async {
          final sub = container.listen<int>(p, (prev, next) {
            seen.add((prev, next));
            if (next == 1) {
              throw StateError('onData failure at 1');
            }
          });

          step = 1;
          container.refresh(p);
          await Future<void>.delayed(Duration.zero);

          step = 2;
          container.refresh(p);
          await Future<void>.delayed(Duration.zero);

          sub.close();
        }, (e, _) => caught.add(e));

        expect(caught.length, 1);
        expect(seen, [(0, 1), (1, 2)]);

        container.dispose();
      },
    );

    test(
      'transitive _notifyChildMigrationCheck migrates child listeners on derived providers and propagates across 3-level container hierarchies',
      () async {
        final midScope = Scope<String>.required('r8MidScope');
        final leafScope = Scope<String>.required('r8LeafScope');

        final ctrl = Provider<String>((_) => 'idle');
        final derived1 = Provider<String>(
          (ref) => 'd1:${ref.watch(ctrl)}',
        );
        final derived2 = Provider<String>(
          (ref) => 'd2:${ref.watch(derived1)}',
        );

        final root = ProviderContainer(
          overrides: [
            midScope.overrideWithValue('RootM'),
            leafScope.overrideWithValue('RootL'),
          ],
        );
        final mid = ProviderContainer(
          parent: root,
          overrides: [midScope.overrideWithValue('MidM')],
        );
        final leaf = ProviderContainer(
          parent: mid,
          overrides: [leafScope.overrideWithValue('LeafL')],
        );

        final midEvents = <String>[];
        final leafEvents = <String>[];
        final midSelectEvents = <String>[];

        // Initially ctrl, derived1, derived2 have not read any scope -> delegated to root!
        final midSub = mid.listen<String>(
          derived2,
          (_, next) => midEvents.add(next),
        );
        final midSelSub = mid.listen<String>(
          derived2.select((v) => v.toUpperCase()),
          (_, next) => midSelectEvents.add(next),
        );
        final leafSub = leaf.listen<String>(
          derived2,
          (_, next) => leafEvents.add(next),
        );

        // 1) Localize ctrl to `mid` via mid.invoke reading midScope:
        // Both mid's listeners AND leaf's listener (root -> mid) must transitively migrate!
        await mid.invoke(
          ctrl.run<void>((ref) async {
            await Future<void>.delayed(Duration.zero);
            final m = ref.scope(midScope);
            ref.state = 'ctrl:$m';
          }),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(root.read(derived2), 'd2:d1:idle');
        expect(mid.read(derived2), 'd2:d1:ctrl:MidM');
        expect(leaf.read(derived2), 'd2:d1:ctrl:MidM');
        expect(midEvents, ['d2:d1:ctrl:MidM']);
        expect(midSelectEvents, ['D2:D1:CTRL:MIDM']);
        expect(leafEvents, ['d2:d1:ctrl:MidM']);

        // 2) Now localize ctrl further to `leaf` via leaf.invoke reading leafScope:
        // leaf's listener migrates from mid -> leaf while mid stays untouched!
        await leaf.invoke(
          ctrl.run<void>((ref) async {
            await Future<void>.delayed(Duration.zero);
            final l = ref.scope(leafScope);
            ref.state = 'ctrl:$l';
          }),
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(mid.read(derived2), 'd2:d1:ctrl:MidM');
        expect(leaf.read(derived2), 'd2:d1:ctrl:LeafL');
        expect(midEvents, ['d2:d1:ctrl:MidM']);
        expect(
          leafEvents,
          ['d2:d1:ctrl:MidM', 'd2:d1:idle', 'd2:d1:ctrl:LeafL'],
        );

        leafSub.close();
        midSelSub.close();
        midSub.close();
        leaf.dispose();
        mid.dispose();
        root.dispose();
      },
    );

    test(
      'migrateCallOwner restores prior ancestor MutationState instead of resetting ancestor token to IdleMutationState',
      () async {
        final tenant = Scope<String>.required('r8MutTenant');
        final prov = _R7GlitchCheckProvider(tenant);

        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        // 1) Establish SuccessMutationState on root
        final gRoot = Completer<void>()..complete();
        expect(await root.invoke(prov.save(gRoot)), 'done:Root');
        final rootBefore = root.read(prov.saveTok);
        expect(rootBefore, isA<SuccessMutationState<String>>());
        expect((rootBefore as SuccessMutationState<String>).value, 'done:Root');

        // 2) Create a fresh provider whose node hasn't read tenant yet, run on root via non-scope helper,
        // or test with a fresh provider that reads tenant only when flag is set!
        var readScope = false;
        final dynProv = Provider<String>((_) => 'init');
        final dynTok = dynProv.mutation<String>(#dynSave);
        Call<String, String> runDyn(String label, Completer<void> gate) =>
            dynProv.mutate(dynTok, (ref) async {
              await gate.future;
              if (readScope) {
                return '$label:${ref.scope(tenant)}';
              }
              return label;
            });

        // Establish SuccessMutationState('root-v1') on root without reading scope
        expect(
          await root.invoke(runDyn('root-v1', Completer<void>()..complete())),
          'root-v1',
        );
        final rootInitialSuccess = root.read(dynTok);
        expect(rootInitialSuccess, isA<SuccessMutationState<String>>());
        expect(
          (rootInitialSuccess as SuccessMutationState<String>).value,
          'root-v1',
        );

        // Now child invokes runDyn with readScope = true: starts on root (setting Pending on root),
        // then after await reads tenant and migrates to child -> root MUST restore exact prior Success!
        readScope = true;
        final childGate = Completer<void>();
        final childFut = child.invoke(runDyn('child-v2', childGate));
        await Future<void>.delayed(Duration.zero);
        expect(root.read(dynTok), isA<PendingMutationState<String>>());

        childGate.complete();
        expect(await childFut, 'child-v2:Child');
        expect(root.read(dynTok), same(rootInitialSuccess));
        final childSuccess = child.read(dynTok);
        expect(childSuccess, isA<SuccessMutationState<String>>());
        expect(
          (childSuccess as SuccessMutationState<String>).value,
          'child-v2:Child',
        );

        child.dispose();
        root.dispose();
      },
    );

    test(
      '3-level FutureProvider.future re-registers ancestor reset cleanup when intermediate container resets before localization',
      () async {
        final midScope = Scope<String>.required('r8FutureMidScope');
        final gate1 = Completer<void>();
        final gate2 = Completer<void>();

        final midAsync = AsyncProvider<String>((ref) async {
          await gate1.future;
          final m = ref.scope(midScope);
          await gate2.future;
          return 'ok:$m';
        });

        final root = ProviderContainer(
          overrides: [midScope.overrideWithValue('Root')],
        );
        final mid = ProviderContainer(
          parent: root,
          overrides: [midScope.overrideWithValue('Mid')],
        );
        final leaf = ProviderContainer(parent: mid);

        // Start leaf.read(midAsync.future) -> initially probes on root
        Object? caughtError;
        final fut = leaf.read(midAsync.future).then<String?>(
          (v) => v,
          onError: (Object e) {
            caughtError = e;
            return null;
          },
        );
        await Future<void>.delayed(Duration.zero);

        // 1) Reset `mid` while midAsync is still probing on `root`: does NOT cancel yet,
        // and MUST re-register onAncestorCleanup on `mid`!
        mid.reset();
        await Future<void>.delayed(Duration.zero);
        expect(caughtError, isNull);

        // 2) Complete gate1 so midAsync localizes from root to `mid` and pauses at gate2
        gate1.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(caughtError, isNull);

        // 3) Reset `mid` again now that midAsync is owned by `mid` -> fut MUST cancel with CancelledMutation!
        mid.reset();
        await fut;
        expect(caughtError, isA<CancelledMutation>());

        leaf.dispose();
        mid.dispose();
        root.dispose();
      },
    );

    test(
      'post-await _LocalizeToChildSignal rebuilds watched ancestor _AsyncNode instead of leaving ancestor stuck loading or refreshing',
      () async {
        final tenant = Scope<String>.required('r8WatchedAsyncTenant');

        // Case 1: Initial probe on root while root attaches a listener mid-flight
        final gate1 = Completer<void>();
        final asyncP1 = AsyncProvider<String>((ref) async {
          await gate1.future;
          return 'val:${ref.scope(tenant)}';
        });

        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        final childFut = child.read(asyncP1.future);
        await Future<void>.delayed(Duration.zero);

        // Attach listener on root while probe is mid-flight!
        final rootEvents = <AsyncValue<String>>[];
        final rootSub = root.listen<AsyncValue<String>>(
          asyncP1,
          (_, next) => rootEvents.add(next),
        );

        gate1.complete();
        expect(await childFut, 'val:Child');
        expect(await root.read(asyncP1.future), 'val:Root');
        expect(root.read(asyncP1), const AsyncData<String>('val:Root'));
        await Future<void>.delayed(Duration.zero);
        expect(rootEvents.last, const AsyncData<String>('val:Root'));
        rootSub.close();

        // Case 2: child.refreshValue when root already settled without scope, then reads scope on refresh while watched on root
        var readScopeOnRefresh = false;
        final gate2 = Completer<void>();
        var firstRun = true;
        final asyncP2 = AsyncProvider<String>((ref) async {
          if (firstRun) {
            firstRun = false;
            return 'shared-v1';
          }
          await gate2.future;
          if (readScopeOnRefresh) {
            return 'refreshed:${ref.scope(tenant)}';
          }
          return 'shared-v2';
        });

        expect(await root.read(asyncP2.future), 'shared-v1');
        final rootSub2 = root.listen<AsyncValue<String>>(asyncP2, (_, _) {});

        readScopeOnRefresh = true;
        final refreshFut = child.refreshValue(asyncP2);
        await Future<void>.delayed(Duration.zero);

        gate2.complete();
        expect(await refreshFut, 'refreshed:Child');
        expect(await root.read(asyncP2.future), 'refreshed:Root');
        final rootState2 = root.read(asyncP2) as AsyncData<String>;
        expect(rootState2.value, 'refreshed:Root');
        expect(rootState2.isRefreshing, isFalse);

        rootSub2.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'ProviderContainer.reset flushes not-yet-reset watched dependencies on demand so newly added edges never read pre-reset stale state',
      () async {
        var watchY = false;
        late final Provider<String> y;
        final x = Provider<String>((ref) {
          if (watchY) {
            return 'x(${ref.watch(y)})';
          }
          return 'x(standalone)';
        });
        y = Provider<String>((_) => 'y-clean');
        final yTok = y.mutation<void>(#dirtyY);

        final c = ProviderContainer();
        // Watch x first, then y, so x precedes y in _nodes iteration order
        final xSub = c.listen<String>(x, (_, _) {});
        final ySub = c.listen<String>(y, (_, _) {});

        expect(c.read(x), 'x(standalone)');
        expect(c.read(y), 'y-clean');

        // Mutate y to dirty state
        await c.invoke(y.mutate(yTok, (ref) async => ref.state = 'y-dirty'));
        expect(c.read(y), 'y-dirty');

        // Enable x -> y dependency right before reset()
        watchY = true;
        c.reset();

        // x MUST observe post-reset 'y-clean', never pre-reset 'y-dirty'!
        expect(c.read(y), 'y-clean');
        expect(c.read(x), 'x(y-clean)');

        xSub.close();
        ySub.close();
        c.dispose();
      },
    );

    test(
      '_probeEnsureNode schedules autoDispose when dropLatest aborts without watchers and ProviderSelect.rebind returns false after container.dispose',
      () async {
        var rootAutoDisposed = 0;
        late final ProviderContainer root;
        final adProv = Provider<int>(
          (ref) {
            ref.onDispose(() {
              if (identical(ref.container, root)) {
                rootAutoDisposed++;
              }
            });
            return 0;
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final dropTok = adProv.mutation<String>(#dropOp);

        final dummyScope = Scope<int>.required('r8ProbeTrigger');
        root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [dummyScope.overrideWithValue(1)],
        );

        final holdGate = Completer<void>();
        // Start an active mutation on root (retains adProv via Call keepAlive while running)
        final rootRun = root.invoke(
          adProv.mutate(
            dropTok,
            (ref) async {
              await holdGate.future;
              return 'root-done';
            },
            concurrency: Concurrency.dropLatest,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Also test standalone child dropLatest probing a fresh autoDispose provider whose token is busy on root:
        var probeOnlyBuilds = 0;
        var probeOnlyDisposed = 0;
        final probeOnlyAd = Provider<int>(
          (ref) {
            if (identical(ref.container, root)) {
              probeOnlyBuilds++;
            }
            ref.onDispose(() {
              if (identical(ref.container, root)) {
                probeOnlyDisposed++;
              }
            });
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );

        // Child (which has overrides) invokes dropLatest on probeOnlyAd using dropTok (already active on root!):
        // _resolveCallOwner probes probeOnlyAd via _probeEnsureNode on root, then dropLatest immediately throws DroppedMutation!
        await expectLater(
          child.invoke(
            probeOnlyAd.mutate(
              dropTok,
              (ref) async => 'dropped',
              concurrency: Concurrency.dropLatest,
            ),
          ),
          throwsA(isA<DroppedMutation>()),
        );
        expect(probeOnlyBuilds, 1);

        // Allow zero-delay autoDispose timer to fire: probeOnlyAd MUST auto-dispose!
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(probeOnlyDisposed, 1);

        holdGate.complete();
        expect(await rootRun, 'root-done');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(rootAutoDisposed, 1);

        // Verify ProviderSelect subscription reports closed and rejects rebind after container.dispose()
        final selProv = Provider<int>((_) => 10);
        final selSub = child.listen<int>(
          selProv.select((v) => v * 2),
          (_, _) {},
        );
        expect(selSub.closed, isFalse);

        child.dispose();
        expect(selSub.closed, isTrue);
        final nextSel =
            selProv.select<int>((v) => v * 3) as ProviderSelect<int, int>;
        expect(nextSel.rebind(selSub, (_, _) {}), isFalse);
        expect(() => selSub.read(), throwsStateError);

        root.dispose();
      },
    );
  });

  group('Review Round 9 regressions', () {
    test(
      'multi-stage ProviderSelect.rebind tracks per-stage baselines across intermediate transitions when leaf notifications were suppressed',
      () async {
        var state = (0, const _R7Item(1, 'Alice'));
        final source = Provider<(int, _R7Item)>((_) => state);
        final c = ProviderContainer();
        final events = <(bool?, bool)>[];

        ProviderSelect<(int, _R7Item), bool> matchLabel(String target) {
          return source
                  .select((s) => s.$2)
                  .select((item) => item.label == target)
              as ProviderSelect<(int, _R7Item), bool>;
        }

        final sub = c.listen<bool>(
          matchLabel('Charlie'),
          (prev, next) => events.add((prev, next)),
        );
        expect(sub.read(), isFalse);

        // Update 1: id 1 -> 2 ('Delta'): stage 0 advances, stage 1 stays false
        state = (1, const _R7Item(2, 'Delta'));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);

        // Update 2: id 2 -> 1 ('Bob'): stage 0 advances to (1, 'Bob'), stage 1 stays false
        state = (2, const _R7Item(1, 'Bob'));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // Rebind to matchLabel('Bob'): stage 0 already accepted (1, 'Bob'), so leaf baseline becomes true!
        expect(
          matchLabel('Bob').rebind(
            sub,
            (prev, next) => events.add((prev, next)),
          ),
          isTrue,
        );
        expect(sub.read(), isTrue);

        // Update 3: id 1 -> 2 ('Other'): transitions true -> false and MUST notify (true, false)!
        state = (3, const _R7Item(2, 'Other'));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, [(true, false)]);

        sub.close();
        c.dispose();
      },
    );

    test(
      'cross-container invoke handles tokenOwner below stateOwner for ref.state, autoDispose pin, ref.emit, and dynamic stateOwner localization',
      () async {
        final childScope = Scope<String>.required('r9ChildScope');
        var rootSharedDisposed = 0;
        late final ProviderContainer root;
        final sharedState = Provider<String>(
          (ref) {
            ref.onDispose(() {
              if (identical(ref.container, root)) {
                rootSharedDisposed++;
              }
            });
            return 'root-init';
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final sharedTok = sharedState.mutation<String>(#sharedTok);
        final childWorker = Provider<int>((_) => 1);

        root = ProviderContainer(
          overrides: [childScope.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [
            childScope.overrideWithValue('Child'),
            childWorker.overrideWithValue(2),
          ],
        );

        // 1) Active queued run on childWorker using sharedTok places tokenOwner on `child`
        final gateA = Completer<void>();
        final runA = child.invoke(
          childWorker.mutate(
            sharedTok,
            (_) async {
              await gateA.future;
              return 'A';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Queue runB on sharedState (still owned by `root`) without reading childScope:
        // must pin sharedState on `root` and read/write `root`'s state without StateError!
        final holdB = Completer<void>();
        final runB = child.invoke(
          sharedState.mutate(
            sharedTok,
            (ref) async {
              final disposedAtStart = rootSharedDisposed;
              final before = ref.state;
              ref.state = '$before+B';
              await holdB.future;
              await Future<void>.delayed(Duration.zero);
              // Must not have auto-disposed on root while runB is running!
              expect(rootSharedDisposed, disposedAtStart);
              return ref.state;
            },
            concurrency: Concurrency.queue,
          ),
        );
        gateA.complete();
        expect(await runA, 'A');
        await Future<void>.delayed(Duration.zero);
        expect(root.read(sharedState), 'root-init+B');

        holdB.complete();
        expect(await runB, 'root-init+B');
        expect(
          (child.read(sharedTok) as SuccessMutationState<String>).value,
          'root-init+B',
        );

        // 2) While tokenOwner is on `child` and stateOwner starts on `root`, reading childScope
        // after an optimistic ref.state write rolls back `root` and localizes `sharedState` to `child`!
        final gateC = Completer<void>();
        final holdPreC = Completer<void>();
        final preC = child.invoke(
          childWorker.mutate(
            sharedTok,
            (_) async {
              await holdPreC.future;
              return 'preC';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final runC = child.invoke(
          sharedState.mutate(
            sharedTok,
            (ref) async {
              ref.state = 'optimistic';
              await gateC.future;
              final s = ref.scope(childScope);
              ref.state = 'localized:$s';
              return ref.state;
            },
            concurrency: Concurrency.queue,
          ),
        );
        holdPreC.complete();
        expect(await preC, 'preC');
        await Future<void>.delayed(Duration.zero);
        expect(root.read(sharedState), 'optimistic');

        gateC.complete();
        expect(await runC, 'localized:Child');
        // Root rolled back to its pre-runC value ('root-init', since autoDispose reset after runB),
        // while child localized to 'localized:Child'!
        expect(root.read(sharedState), 'root-init');
        expect(child.read(sharedState), 'localized:Child');

        // 3) AsyncProvider ref.emit when tok.owner is overridden on child while call.owner lives on root
        final tokHost = Provider<int>((_) => 0);
        final crossAsyncTok = tokHost.mutation<String>(#crossAsyncEmit);
        final sharedAsync = AsyncProvider<String>((_) async => 'async-init');
        final child2 = ProviderContainer(
          parent: root,
          overrides: [tokHost.overrideWithValue(99)],
        );
        final streamCtrl = StreamController<String>();
        final emitRes = await child2.invoke(
          sharedAsync.mutate(crossAsyncTok, (ref) async {
            ref.emit<String>(streamCtrl.stream);
            streamCtrl.add('emitted-on-root');
            await Future<void>.delayed(Duration.zero);
            return 'ok';
          }),
        );
        expect(emitRes, 'ok');
        expect(root.read(sharedAsync).valueOrNull, 'emitted-on-root');
        await streamCtrl.close();

        child2.dispose();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'local and ancestor-disposed ProviderSubscriptions report closed == true and ProviderSelect.rebind returns false instead of throwing StateError',
      () {
        // 1) Local single-container subscriptions
        final c = ProviderContainer();
        final p = Provider<int>((_) => 10);
        final plainSub = c.listen<int>(p, (_, _) {});
        final selSub = c.listen<int>(p.select((v) => v * 2), (_, _) {});

        expect(plainSub.closed, isFalse);
        expect(selSub.closed, isFalse);

        c.dispose();
        expect(plainSub.closed, isTrue);
        expect(selSub.closed, isTrue);

        final rebound = p.select<int>((v) => v * 3) as ProviderSelect<int, int>;
        expect(rebound.rebind(selSub, (_, _) {}), isFalse);
        expect(() => plainSub.read(), throwsStateError);
        expect(() => selSub.read(), throwsStateError);

        // 2) Delegated child subscription when ancestor owner container is disposed first
        final root = ProviderContainer();
        final child = ProviderContainer(parent: root);
        final childPlainSub = child.listen<int>(p, (_, _) {});
        final childSelSub = child.listen<int>(p.select((v) => v * 2), (_, _) {});

        expect(childPlainSub.closed, isFalse);
        expect(childSelSub.closed, isFalse);

        root.dispose();
        expect(childPlainSub.closed, isTrue);
        expect(childSelSub.closed, isTrue);
        expect(rebound.rebind(childSelSub, (_, _) {}), isFalse);

        child.dispose();
      },
    );

    test(
      'post-await transitive override detection succeeds when initial probing child is disposed mid-flight while sibling child awaits .future',
      () async {
        final rowScope = Scope<String>.required('r9RowScope');
        final extraScope = Scope<String>.required('r9ExtraScope');
        final helper = Provider<String>((ref) => 'h:${ref.scope(rowScope)}');
        final extraHelper = Provider<String>(
          (ref) => 'e:${ref.scope(extraScope)}',
        );
        final gate1 = Completer<void>();
        final asyncRow = AsyncProvider<String>((ref) async {
          await gate1.future;
          return ref.watch(helper);
        });

        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child1 = ProviderContainer(
          parent: root,
          overrides: [rowScope.overrideWithValue('r1')],
        );
        final child2 = ProviderContainer(
          parent: root,
          overrides: [rowScope.overrideWithValue('r2')],
        );

        // child1 starts the async probe on root
        child1.read(asyncRow);
        await Future<void>.delayed(Duration.zero);

        // child2 attaches to root's in-flight node via .future, then child1 disposes mid-flight!
        final fut2 = child2.read(asyncRow.future);
        child1.dispose();

        // Resuming gate1 must localize cleanly to child2 with zero errors on root!
        gate1.complete();
        expect(await fut2, 'h:r2');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        // Disjoint sibling override piggyback: childA overrides rowScope, childB overrides extraScope
        final gate2 = Completer<void>();
        final asyncExtra = AsyncProvider<String>((ref) async {
          await gate2.future;
          return ref.watch(extraHelper);
        });
        final childA = ProviderContainer(
          parent: root,
          overrides: [rowScope.overrideWithValue('rA')],
        );
        final childB = ProviderContainer(
          parent: root,
          overrides: [extraScope.overrideWithValue('eB')],
        );

        childA.read(asyncExtra);
        await Future<void>.delayed(Duration.zero);
        final futB = childB.read(asyncExtra.future);
        childA.dispose();

        gate2.complete();
        expect(await futB, 'e:eB');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        childB.dispose();
        child2.dispose();
        root.dispose();
      },
    );

    test(
      'localized child sync Provider preserves cross-container ref.watch and select watches across transient rebuild and reset errors',
      () async {
        final childScope = Scope<String>.required('r9WatchChildScope');
        var current = 'init';
        final src = Provider<String>(
          (_) => current,
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );

        var failOnReset = false;
        final childWhole = Provider<String>((ref) {
          final s = ref.scope(childScope);
          final v = ref.watch(src);
          if (v == 'bad' || failOnReset) {
            throw StateError('transient whole failure');
          }
          return '$s:$v';
        });

        final childSel = Provider<String>((ref) {
          final s = ref.scope(childScope);
          final v = ref.watch(src.select((val) => val.toUpperCase()));
          if (v == 'BAD' || failOnReset) {
            throw StateError('transient select failure');
          }
          return '$s:$v';
        });

        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        final wholeEvents = <String>[];
        final selEvents = <String>[];
        final subWhole = child.listen<String>(
          childWhole,
          (_, next) => wholeEvents.add(next),
        );
        final subSel = child.listen<String>(
          childSel,
          (_, next) => selEvents.add(next),
        );

        expect(child.read(childWhole), 'C:init');
        expect(child.read(childSel), 'C:INIT');

        // 1) Transient error triggered by ancestor refresh
        final caught = <Object>[];
        await runZonedGuarded(() async {
          current = 'bad';
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => caught.add(e));
        expect(caught.length, 2);
        // Ancestor autoDispose provider node must NOT be disposed while child watchers are still alive!
        expect(rootObs.disposeCount, 0);

        // Recovering ancestor state MUST rebuild both childWhole and childSel!
        current = 'recovered';
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(childWhole), 'C:recovered');
        expect(child.read(childSel), 'C:RECOVERED');
        expect(wholeEvents, ['C:recovered']);
        expect(selEvents, ['C:RECOVERED']);

        // 2) Transient error during child.reset() preserves partial cross-container watches so subsequent recovery works!
        failOnReset = true;
        final secondResetErrors = <Object>[];
        await runZonedGuarded(() async {
          expect(() => child.reset(), throwsStateError);
        }, (e, _) => secondResetErrors.add(e));
        expect(secondResetErrors.length, 1);
        await Future<void>.delayed(Duration.zero);
        expect(rootObs.disposeCount, 0);

        failOnReset = false;
        current = 'after-reset';
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(childWhole), 'C:after-reset');
        expect(child.read(childSel), 'C:AFTER-RESET');

        // Closing child listeners now allows root's autoDispose src node to dispose cleanly
        subWhole.close();
        subSel.close();
        child.dispose();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(rootObs.disposeCount, 1);

        root.dispose();
      },
    );
  });

  group('Review Round 10 regressions', () {
    test(
      'ProviderContainer.reset preserves dependency edges when upstream throws and reports on-demand reset errors even if caught downstream',
      () async {
        // 1) Internal-only autoDispose upstream y throws during reset(), then recovers via refresh(y)
        var failY = false;
        var yVal = 1;
        final obs = _RecordingObserver();
        final y = Provider<int>(
          (_) => failY ? throw StateError('y reset boom') : yVal,
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final x = Provider<int>((ref) => ref.watch(y) * 10);
        final xSel = Provider<int>((ref) => ref.watch(y.select((v) => v * 100)));

        final c = ProviderContainer(observers: [obs]);
        final xEvents = <int>[];
        final xSelEvents = <int>[];
        final subX = c.listen<int>(x, (_, next) => xEvents.add(next));
        final subXSel = c.listen<int>(xSel, (_, next) => xSelEvents.add(next));

        expect(c.read(x), 10);
        expect(c.read(xSel), 100);

        failY = true;
        yVal = 2;
        final extraResetErrors = <Object>[];
        await runZonedGuarded(() async {
          expect(() => c.reset(), throwsStateError);
        }, (e, _) => extraResetErrors.add(e));

        // Recover y: refresh(y) builds y=2, x and xSel MUST rebuild and y must NOT prematurely auto-dispose!
        failY = false;
        expect(c.refresh(y), 2);
        expect(c.read(x), 20);
        expect(c.read(xSel), 200);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(xEvents, [20]);
        expect(xSelEvents, [200]);

        // Further updates on y continue propagating to x and xSel
        yVal = 3;
        expect(c.refresh(y), 3);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(x), 30);
        expect(c.read(xSel), 300);
        expect(xEvents, [20, 30]);
        expect(xSelEvents, [200, 300]);

        subX.close();
        subXSel.close();

        // 2) On-demand reset flush when [catcher, failingTarget] are both externally watched and catcher catches watch()
        var watchTarget = false;
        var failTarget = false;
        late final Provider<int> targetP;
        final catcherP = Provider<int>((ref) {
          if (!watchTarget) return 0;
          try {
            return ref.watch(targetP);
          } catch (_) {
            return -1;
          }
        });
        targetP = Provider<int>(
          (_) => failTarget ? throw StateError('target reset boom') : 7,
        );

        final subCatcher = c.listen<int>(catcherP, (_, _) {});
        final subTarget = c.listen<int>(targetP, (_, _) {});
        expect(c.read(catcherP), 0);
        expect(c.read(targetP), 7);

        watchTarget = true;
        failTarget = true;
        // Even though catcherP precedes targetP and catches ref.watch(targetP), reset() MUST still throw targetP's failure!
        expect(() => c.reset(), throwsStateError);

        // And when targetP later recovers to 7 (equal to pre-reset 7!), a non-catching dependent still rebuilds cleanly
        subCatcher.close();
        subTarget.close();
        c.dispose();
      },
    );

    test(
      'cross-container ref.watch(provider.select(...)) does not advance acceptedStages when localized child sync rebuild throws',
      () async {
        final childScope = Scope<String>.required('r10SelectChildScope');
        var itemPair = (0, const _R7Item(1, 'init'));
        final itemSrc = Provider<(int, _R7Item)>((_) => itemPair);

        var numVal = 0;
        final numSrc = Provider<int>((_) => numVal);

        final childMulti = Provider<String>((ref) {
          final s = ref.scope(childScope);
          final label = ref.watch(
            itemSrc.select((p) => p.$2).select((i) => i.label),
          );
          if (label == 'bad') {
            throw StateError('multi select transient failure');
          }
          return '$s:$label';
        });

        final childTolDual = Provider<String>((ref) {
          final s = ref.scope(childScope);
          final a = ref.watch<int>(
            numSrc.select<int>((v) => v, equals: (x, y) => (x - y).abs() < 5),
          );
          final b = ref.watch<int>(
            numSrc.select<int>(
              (v) => v * 10,
              equals: (x, y) => (x - y).abs() < 50,
            ),
          );
          if (a == 6) {
            throw StateError('tol select transient failure');
          }
          return '$s:$a:$b';
        });

        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        final multiSub = child.listen<String>(childMulti, (_, _) {});
        final tolSub = child.listen<String>(childTolDual, (_, _) {});
        expect(child.read(childMulti), 'C:init');
        expect(child.read(childTolDual), 'C:0:0');

        // 1) Multi-stage select: (1, 'init') -> (2, 'bad') throws, then (2, 'recovered') (same id 2!) MUST rebuild!
        final errs = <Object>[];
        await runZonedGuarded(() async {
          itemPair = (1, const _R7Item(2, 'bad'));
          root.refresh(itemSrc);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 1);
        expect(child.read(childMulti), 'C:init');

        itemPair = (2, const _R7Item(2, 'recovered'));
        root.refresh(itemSrc);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(childMulti), 'C:recovered');

        // 2) Custom tolerance + dual select: 0 -> 6 throws, then 6 -> 8 (|0 - 8| >= 5, |6 - 8| < 5) MUST rebuild!
        errs.clear();
        await runZonedGuarded(() async {
          numVal = 6;
          root.refresh(numSrc);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 1);
        expect(child.read(childTolDual), 'C:0:0');

        numVal = 8;
        root.refresh(numSrc);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(childTolDual), 'C:8:80');

        multiSub.close();
        tolSub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'unretained downstream internal dependents on ancestor container do not block localization eviction or cause uncaught errors',
      () async {
        final childOnly = Scope<String>.required('r10ChildOnly');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );

        // 1) Post-await initial probe accessed via sync dependent b (autoDispose: false)
        final gate = Completer<void>();
        final asyncA = AsyncProvider<String>((ref) async {
          await gate.future;
          return ref.scope(childOnly);
        });
        final b = Provider<AsyncValue<String>>((ref) => ref.watch(asyncA));

        final childBValues = <AsyncValue<String>>[];
        final subB = child.listen<AsyncValue<String>>(
          b,
          (_, next) => childBValues.add(next),
        );
        await Future<void>.delayed(Duration.zero);

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(b), const AsyncData<String>('C1'));
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));
        subB.close();

        // 2) Dynamic sync localization on child.refresh(syncA) when unretained syncB watches syncA on root
        var useScope = false;
        final syncA = Provider<String>(
          (ref) => useScope ? ref.scope(childOnly) : 'global',
        );
        final syncB = Provider<String>((ref) {
          ref.listen<String>(syncA, (_, _) {});
          ref.watch(syncA.notifier);
          return 'b:${ref.watch(syncA)}';
        });

        expect(child.read(syncB), 'b:global');
        useScope = true;

        final zoneErrors = <Object>[];
        late String refreshedA;
        await runZonedGuarded(() async {
          refreshedA = child.refresh(syncA);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => zoneErrors.add(e));

        expect(refreshedA, 'C1');
        expect(zoneErrors, isEmpty);
        expect(child.read(syncB), 'b:C1');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        child.dispose();
        root.dispose();
      },
    );

    test(
      '_ownerContainerFor transitively absorbs descendant overrides into in-flight _AsyncNode probes through dependent providers',
      () async {
        final rowScope = Scope<String>.required('r10RowScope');
        final extraScope = Scope<String>.required('r10ExtraScope');
        final gate = Completer<void>();

        final asyncExtra = AsyncProvider<String>((ref) async {
          await gate.future;
          return ref.scope(extraScope);
        });
        final derived = Provider<AsyncValue<String>>(
          (ref) => ref.watch(asyncExtra),
        );

        final rootObs = _RecordingObserver();
        final root = ProviderContainer(
          overrides: [extraScope.overrideWithValue('RootDefault')],
          observers: [rootObs],
        );
        final childA = ProviderContainer(
          parent: root,
          overrides: [rowScope.overrideWithValue('rA')],
        );
        final childB = ProviderContainer(
          parent: root,
          overrides: [extraScope.overrideWithValue('eB')],
        );

        // childA starts probe via `derived` (derived finishes sync on root, asyncExtra suspends at gate)
        expect(childA.read(derived), const AsyncLoading<String>());

        // childB attaches via `derived` while asyncExtra is still suspended
        final childBEvents = <AsyncValue<String>>[];
        final subB = childB.listen<AsyncValue<String>>(
          derived,
          (_, next) => childBEvents.add(next),
        );

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // childB MUST observe its own 'eB' (never 'RootDefault'!), while childA resolves to 'RootDefault'
        expect(childB.read(derived), const AsyncData<String>('eB'));
        expect(
          childBEvents.whereType<AsyncData<String>>().map((d) => d.value),
          ['eB'],
        );
        expect(await childA.read(asyncExtra.future), 'RootDefault');
        expect(childA.read(derived), const AsyncData<String>('RootDefault'));
        expect(rootObs.fails, isEmpty);

        subB.close();
        childB.dispose();
        childA.dispose();
        root.dispose();
      },
    );

    test(
      'ProviderSelect.rebind uses migrated child source after silent cross-container migration (updateShouldNotify == false)',
      () async {
        final labelScope = Scope<String>.required('r10SilentMigScope');
        var useScope = false;
        var currentId = 1;
        final itemProv = Provider<_R7Item>(
          (ref) => _R7Item(
            currentId,
            useScope ? ref.scope(labelScope) : 'Alice',
          ),
        );

        final root = ProviderContainer(
          overrides: [labelScope.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [labelScope.overrideWithValue('Bob')],
        );

        ProviderSelect<_R7Item, bool> matchLabel(String target) =>
            itemProv.select<bool>((i) => i.label == target)
                as ProviderSelect<_R7Item, bool>;

        final events = <(bool?, bool)>[];
        final sub = child.listen<bool>(
          matchLabel('Charlie'),
          (prev, next) => events.add((prev, next)),
        );
        expect(sub.read(), isFalse);

        // Trigger silent migration: root builds (1, 'Root'), child migrates and builds (1, 'Bob').
        // Because id == 1 == 1, itemProv.updateShouldNotify returns false!
        useScope = true;
        root.refresh(itemProv);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // Rebind to matchLabel('Bob'): child's settled state IS (1, 'Bob'), so baseline MUST become true!
        expect(
          matchLabel('Bob').rebind(
            sub,
            (prev, next) => events.add((prev, next)),
          ),
          isTrue,
        );
        expect(sub.read(), isTrue);

        // Subsequent update on child to (2, 'Other') transitions true -> false and MUST notify (true, false)!
        final childWithOther = itemProv;
        currentId = 2;
        useScope = false; // 'Alice' != 'Bob'
        child.refresh(childWithOther);
        await Future<void>.delayed(Duration.zero);
        expect(events, [(true, false)]);

        sub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'multi-hop Concurrency.queue migration (root -> mid -> leaf) restores mid MutationState after _MigrationTurnOp grant',
      () async {
        final midScope = Scope<String>.required('r10MidScope');
        final leafScope = Scope<String>.required('r10LeafScope');

        final ctrl = Provider<String>((_) => 'idle');
        final tok = ctrl.mutation<String>(#multiHopQ);
        final midWorker = Provider<int>((_) => 1);

        final root = ProviderContainer(
          overrides: [
            midScope.overrideWithValue('RootM'),
            leafScope.overrideWithValue('RootL'),
          ],
        );
        final mid = ProviderContainer(
          parent: root,
          overrides: [
            midScope.overrideWithValue('MidM'),
            midWorker.overrideWithValue(2),
          ],
        );
        final leaf = ProviderContainer(
          parent: mid,
          overrides: [leafScope.overrideWithValue('LeafL')],
        );

        final midTokEvents = <MutationState<String>>[];
        final midTokSub = mid.listen<MutationState<String>>(
          tok,
          (_, next) => midTokEvents.add(next),
        );

        final step1 = Completer<void>();
        final step2 = Completer<void>();
        final midHold = Completer<void>();

        // 1) Start leafRun on root, paused at step1
        final leafRun = leaf.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              await step1.future;
              final m = ref.scope(midScope);
              await step2.future;
              final l = ref.scope(leafScope);
              return 'leaf:$m:$l';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // 2) Start midRun on mid (active on mid), paused at midHold
        final midRun = mid.invoke(
          midWorker.mutate(
            tok,
            (ref) async {
              await midHold.future;
              return 'mid:${ref.scope(midScope)}';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(mid.read(tok), isA<PendingMutationState<String>>());

        // 3) Complete step1: leafRun migrates root -> mid and queues _MigrationTurnOp behind midRun
        step1.complete();
        await Future<void>.delayed(Duration.zero);

        // 4) Complete midHold: midRun finishes with Success('mid:MidM'), then grants turn to leafRun's _MigrationTurnOp
        midHold.complete();
        expect(await midRun, 'mid:MidM');
        await Future<void>.delayed(Duration.zero);
        expect(mid.read(tok), isA<PendingMutationState<String>>());

        // 5) Complete step2: leafRun migrates mid -> leaf and completes on leaf!
        step2.complete();
        expect(await leafRun, 'leaf:MidM:LeafL');
        await Future<void>.delayed(Duration.zero);

        // mid.read(tok) MUST be restored to midRun's Success('mid:MidM'), NOT stuck in Pending!
        final midState = mid.read(tok);
        expect(midState, isA<SuccessMutationState<String>>());
        expect((midState as SuccessMutationState<String>).value, 'mid:MidM');

        final leafState = leaf.read(tok);
        expect(leafState, isA<SuccessMutationState<String>>());
        expect(
          (leafState as SuccessMutationState<String>).value,
          'leaf:MidM:LeafL',
        );

        midTokSub.close();
        leaf.dispose();
        mid.dispose();
        root.dispose();
      },
    );
  });

  group('Review Round 11 regressions', () {
    test(
      'selective ref.watch recovers after transient sync rebuild throw when upstream reverts to accepted slice or stage-0 ID (same-container and cross-container)',
      () async {
        final childScope = Scope<String>.required('r11SelectScope');
        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        // 1) Multi-stage select: (0, (1, 'init')) -> (1, (2, 'bad')) throws -> (2, (1, 'NEW_LABEL'))
        // Stage 0 returns to prior accepted id=1 while leaf label is 'NEW_LABEL'!
        var itemPair = (0, const _R7Item(1, 'init'));
        final itemSrc = Provider<(int, _R7Item)>((_) => itemPair);
        final sameMulti = Provider<String>((ref) {
          final label = ref.watch(
            itemSrc.select((s) => s.$2).select((i) => i.label),
          );
          if (label == 'bad') throw StateError('same multi bad');
          return 'S:$label';
        });
        final childMulti = Provider<String>((ref) {
          final c = ref.scope(childScope);
          final label = ref.watch(
            itemSrc.select((s) => s.$2).select((i) => i.label),
          );
          if (label == 'bad') throw StateError('child multi bad');
          return '$c:$label';
        });

        final sameMultiSub = root.listen<String>(sameMulti, (_, _) {});
        final childMultiSub = child.listen<String>(childMulti, (_, _) {});
        expect(root.read(sameMulti), 'S:init');
        expect(child.read(childMulti), 'C:init');

        final errs = <Object>[];
        await runZonedGuarded(() async {
          itemPair = (1, const _R7Item(2, 'bad'));
          root.refresh(itemSrc);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        itemPair = (2, const _R7Item(1, 'NEW_LABEL'));
        root.refresh(itemSrc);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(root.read(sameMulti), 'S:NEW_LABEL');
        expect(child.read(childMulti), 'C:NEW_LABEL');

        // 2) Same-slice revert restores torn-down ref.listen and ref.keepAlive
        var pair = (1, 'init');
        var ping = 0;
        final pairSrc = Provider<(int, String)>((_) => pair);
        final pingSrc = Provider<int>((_) => ping);
        final samePings = <int>[];
        final childPings = <int>[];

        final sameSide = Provider<String>((ref) {
          ref.keepAlive();
          ref.listen<int>(pingSrc, (_, next) => samePings.add(next));
          final s = ref.watch(pairSrc.select((v) => v.$2));
          if (s == 'bad') throw StateError('same side bad');
          return 'side:$s';
        }, autoDispose: true);

        final childSide = Provider<String>((ref) {
          final c = ref.scope(childScope);
          ref.keepAlive();
          ref.listen<int>(pingSrc, (_, next) => childPings.add(next));
          final s = ref.watch(pairSrc.select((v) => v.$2));
          if (s == 'bad') throw StateError('child side bad');
          return '$c:$s';
        }, autoDispose: true);

        expect(root.read(sameSide), 'side:init');
        expect(child.read(childSide), 'C:init');

        errs.clear();
        await runZonedGuarded(() async {
          pair = (2, 'bad');
          root.refresh(pairSrc);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        // Revert back to 'init' -> must rebuild and restore ref.listen & ref.keepAlive!
        pair = (3, 'init');
        root.refresh(pairSrc);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(root.read(sameSide), 'side:init');
        expect(child.read(childSide), 'C:init');

        ping = 42;
        root.refresh(pingSrc);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(samePings, [42]);
        expect(childPings, [42]);

        sameMultiSub.close();
        childMultiSub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'ProviderSelect.rebind maps leaf stage baseline from stageBaselines.last when selector chain shrinks from 2 stages to 1',
      () async {
        var srcState = (0, const _R11ValItem(1, 0));
        final source = Provider<(int, _R11ValItem)>((_) => srcState);
        bool within5(int a, int b) => (a - b).abs() < 5;

        final twoStage = source
            .select<_R11ValItem>((s) => s.$2)
            .select<int>((item) => item.val, equals: within5);
        final oneStage =
            source.select<int>((s) => s.$2.val, equals: within5)
                as ProviderSelect<(int, _R11ValItem), int>;

        final c = ProviderContainer();
        final events = <(int?, int)>[];
        final sub = c.listen<int>(
          twoStage,
          (prev, next) => events.add((prev, next)),
        );
        expect(sub.read(), 0);

        // Advance stage 0 (id 1 -> 2, val 0 -> 4), while leaf suppresses (|0 - 4| < 5)
        srcState = (1, const _R11ValItem(2, 4));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // Shrink 2-stage -> 1-stage with syncAcceptedToCurrent == false (accepted leaf remains 0, not 4!)
        expect(
          oneStage.rebind(
            sub,
            (prev, next) => events.add((prev, next)),
          ),
          isTrue,
        );

        // Emit val = 7: |0 - 7| == 7 >= 5 -> MUST fire (0, 7)!
        srcState = (2, const _R11ValItem(3, 7));
        c.refresh(source);
        await Future<void>.delayed(Duration.zero);
        expect(events, [(0, 7)]);

        sub.close();
        c.dispose();
      },
    );

    test(
      '_flushPendingCascadeNodeIfNeeded guards against mutual ref.read cycles in _recordedDependencies',
      () async {
        var rootVal = 1;
        var aReadB = false;
        var bReadA = false;
        final rootP = Provider<int>((_) => rootVal);

        late final Provider<int> a;
        late final Provider<int> b;
        a = Provider<int>((ref) {
          final r = ref.watch(rootP);
          final snap = aReadB ? ref.read(b) : 0;
          return r * 10 + (snap > 0 ? 1 : 0);
        });
        b = Provider<int>((ref) {
          final r = ref.watch(rootP);
          final snap = bReadA ? ref.read(a) : 0;
          return r * 100 + (snap > 0 ? 1 : 0);
        });
        final x = Provider<int>((ref) {
          final r = ref.watch(rootP);
          return r > 1 ? ref.read(a) + ref.read(b) : r;
        });

        final c = ProviderContainer();
        final subX = c.listen<int>(x, (_, _) {});
        final subA = c.listen<int>(a, (_, _) {});
        final subB = c.listen<int>(b, (_, _) {});

        // Establish legal mutual ref.read snapshots in _recordedDependencies[a] and _recordedDependencies[b]
        bReadA = true;
        c.refresh(b);
        bReadA = false;
        aReadB = true;
        c.refresh(a);
        aReadB = false;

        // Now refresh rootP so x, a, and b are all in _activeCascadePending simultaneously
        rootVal = 2;
        c.refresh(rootP);
        await Future<void>.delayed(Duration.zero);

        expect(c.read(a), 20);
        expect(c.read(b), 200);
        expect(c.read(x), 220);

        subX.close();
        subA.close();
        subB.close();
        c.dispose();
      },
    );

    test(
      'container.reset() blocks downstream watched providers from reading stale state of failed-reset watched upstream and recovers synchronously on upstream refresh',
      () async {
        var failY = false;
        var ySecret = 'SecretTenantA';
        final y = Provider<String>((_) {
          if (failY) throw StateError('y reset failure');
          return ySecret;
        });
        final xBuiltValues = <String>[];
        final x = Provider<String>((ref) {
          final v = 'x:${ref.watch(y)}';
          xBuiltValues.add(v);
          return v;
        });

        final c = ProviderContainer();
        final subY = c.listen<String>(y, (_, _) {});
        final subX = c.listen<String>(x, (_, _) {});
        expect(c.read(x), 'x:SecretTenantA');
        xBuiltValues.clear();

        // Fail y during c.reset(): x MUST NOT build with stale 'SecretTenantA'!
        failY = true;
        ySecret = 'TenantB';
        final resetErrors = <Object>[];
        runZonedGuarded(() {
          c.reset();
        }, (e, _) => resetErrors.add(e));

        expect(resetErrors, isNotEmpty);
        expect(xBuiltValues, isEmpty);

        // Now y recovers via refresh(y): immediate synchronous c.read(x) MUST return 'x:TenantB'!
        failY = false;
        expect(c.refresh(y), 'TenantB');
        expect(c.read(x), 'x:TenantB');
        await Future<void>.delayed(Duration.zero);
        expect(c.read(x), 'x:TenantB');

        subX.close();
        subY.close();
        c.dispose();
      },
    );

    test(
      'in-flight ancestor AsyncProvider probe survives upstream refresh and ancestor refreshValue without leaking ancestor scope to child',
      () async {
        final tenantScope = Scope<String>.required('r11ProbeTenant');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(
          overrides: [tenantScope.overrideWithValue('Root')],
          observers: [rootObs],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenantScope.overrideWithValue('Child')],
        );

        // 1) Upstream refresh while child probe is in-flight on root
        var cfg = 'v1';
        final cfgProv = Provider<String>((_) => cfg);
        final gate1 = Completer<void>();
        final asyncP1 = AsyncProvider<String>((ref) async {
          final currentCfg = ref.watch(cfgProv);
          await gate1.future;
          return '$currentCfg:${ref.scope(tenantScope)}';
        });

        final childEvents1 = <AsyncValue<String>>[];
        final childSub1 = child.listen<AsyncValue<String>>(
          asyncP1,
          (_, next) => childEvents1.add(next),
        );
        await Future<void>.delayed(Duration.zero);

        // Trigger upstream refresh on root BEFORE gate1 completes
        cfg = 'v2';
        root.refresh(cfgProv);
        await Future<void>.delayed(Duration.zero);

        gate1.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(asyncP1), const AsyncData<String>('v2:Child'));
        expect(
          childEvents1.whereType<AsyncError<String>>(),
          isEmpty,
        );
        expect(
          childEvents1.whereType<AsyncData<String>>().map((d) => d.value),
          ['v2:Child'],
        );
        expect(rootObs.fails, isEmpty);
        childSub1.close();

        // 2) root.refreshValue(asyncP2) while child probe is in-flight on root
        final gate2 = Completer<void>();
        final asyncP2 = AsyncProvider<String>((ref) async {
          await gate2.future;
          return 'rv:${ref.scope(tenantScope)}';
        });

        final childEvents2 = <AsyncValue<String>>[];
        final childSub2 = child.listen<AsyncValue<String>>(
          asyncP2,
          (_, next) => childEvents2.add(next),
        );
        await Future<void>.delayed(Duration.zero);

        final rootRefreshFut = root.refreshValue(asyncP2);
        gate2.complete();

        expect(await rootRefreshFut, 'rv:Root');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(asyncP2), const AsyncData<String>('rv:Child'));
        expect(
          childEvents2.whereType<AsyncData<String>>().map((d) => d.value),
          ['rv:Child'],
        );

        childSub2.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'external ancestor refresh localizing an active Call migrates Call state and PendingMutationState before child listeners attach (zero glitch)',
      () async {
        final tenant = Scope<String>.required('r11ExtMigTenant');
        final prov = _R11ExternalLocalizeProvider(tenant);

        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        final stateEvents = <String>[];
        final tokEvents = <MutationState<String>>[];
        final stateSub = child.listen<String>(
          prov,
          (_, next) => stateEvents.add(next),
        );
        final tokSub = child.listen<MutationState<String>>(
          prov.saveTok,
          (_, next) => tokEvents.add(next),
        );

        final gate = Completer<void>();
        final saveFut = child.invoke(prov.save(gate));
        await Future<void>.delayed(Duration.zero);
        expect(stateEvents, ['saving']);
        expect(tokEvents.length, 1);
        expect(tokEvents.single, isA<PendingMutationState<String>>());

        // Externally localize `prov` via root.refresh(prov) while save() is mid-flight!
        prov.useScopeInBuild = true;
        expect(root.refresh(prov), 'idle:Root');
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Child must still see optimistic 'saving' and PendingMutationState with zero glitch!
        expect(child.read(prov), 'saving');
        expect(child.read(prov.saveTok), isA<PendingMutationState<String>>());

        gate.complete();
        expect(await saveFut, 'saved:Child');
        await Future<void>.delayed(Duration.zero);

        expect(stateEvents, ['saving', 'saved:Child']);
        expect(tokEvents.length, 2);
        expect(tokEvents[0], isA<PendingMutationState<String>>());
        expect(tokEvents[1], isA<SuccessMutationState<String>>());

        stateSub.close();
        tokSub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'mid-flight child.dispose() while unlocalized Call is running on ancestor rolls back optimistic state, cache, and MutationState and unblocks queue',
      () async {
        final tenant = Scope<String>.required('r11DisposeTenant');
        final ctrl = Provider<String>((_) => 'idle');
        final tok = ctrl.mutation<String>(#r11Save);

        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final rootTokSub = root.listen<MutationState<String>>(tok, (_, _) {});

        // Establish prior SuccessMutationState('root-ok') on root
        await root.invoke(
          ctrl.mutate(tok, (ref) async => 'root-ok'),
        );
        final initialTokState = root.read(tok);
        expect(initialTokState, isA<SuccessMutationState<String>>());

        // 1) Immediate rollback of state, cache, and MutationState on child.dispose()
        final child1 = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child1')],
        );
        final gate1 = Completer<void>();
        final child1Fut = child1.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              ref.state = 'child1-optimistic';
              ref.cacheSet(#r11Key, 'child1-temp');
              await gate1.future;
              return 'done:${ref.scope(tenant)}';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(root.read(ctrl), 'child1-optimistic');
        expect(root.read(tok), isA<PendingMutationState<String>>());

        // Dispose child1 BEFORE gate1 completes!
        child1.dispose();
        expect(root.read(ctrl), 'idle');
        expect(root.read(tok), same(initialTokState));
        final rootCached = await root.invoke(
          ctrl.run<String?>((ref) async => ref.cache<String>(#r11Key)),
        );
        expect(rootCached, isNull);

        gate1.complete();
        await expectLater(child1Fut, throwsA(isA<CancelledMutation>()));

        // 2) Queued root mutation advances immediately when mid-flight child2 disposes
        final child2 = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child2')],
        );
        final gate2 = Completer<void>();
        final child2Fut = child2.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              await gate2.future;
              return 'done:${ref.scope(tenant)}';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final rootQueuedFut = root.invoke(
          ctrl.mutate(
            tok,
            (ref) async => 'root-after-dispose',
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Disposing child2 releases the active queue slot immediately without waiting for gate2!
        child2.dispose();
        expect(await rootQueuedFut, 'root-after-dispose');
        final afterState = root.read(tok);
        expect(afterState, isA<SuccessMutationState<String>>());
        expect(
          (afterState as SuccessMutationState<String>).value,
          'root-after-dispose',
        );

        gate2.complete();
        await expectLater(child2Fut, throwsA(isA<CancelledMutation>()));

        // 3) Queued child3 mutation rejects immediately when child3 disposes before getting its turn
        final rootHold = Completer<void>();
        final rootActiveFut = root.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              await rootHold.future;
              return 'root-held';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final child3 = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child3')],
        );
        var child3Ran = false;
        final child3QueuedFut = child3.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              child3Ran = true;
              return 'should-not-run';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        child3.dispose();
        await expectLater(child3QueuedFut, throwsA(isA<CancelledMutation>()));

        rootHold.complete();
        expect(await rootActiveFut, 'root-held');
        expect(child3Ran, isFalse);

        rootTokSub.close();
        root.dispose();
      },
    );
  });

  group('Review Round 12 regressions', () {
    test(
      'cross-container ref.watch(provider.select(...)) propagates selector throws to AsyncProvider/Provider dependents and retains fallback subscription across initial and update throws',
      () async {
        final childScope = Scope<String>.required('r12CrossSelectScope');
        final rootObs = _RecordingObserver();
        final childObs = _RecordingObserver();

        String? raw = 'hello';
        final src = Provider<String?>((_) => raw, autoDispose: true);

        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
          observers: [childObs],
        );

        final derivedAsync = AsyncProvider<String>((ref) async {
          final c = ref.scope(childScope);
          final len = ref.watch(src.select((s) => s!.length));
          return '$c:$len';
        }, autoDispose: true);

        final sub = child.listen<AsyncValue<String>>(derivedAsync, (_, _) {});
        expect(await child.read(derivedAsync.future), 'C:5');

        // 1) Selector throw on upstream update transitions derivedAsync to AsyncError, notifies childObs, and keeps src alive!
        raw = null;
        root.invalidate(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(derivedAsync), isA<AsyncError<String>>());
        expect(childObs.fails.length, 1);
        expect(rootObs.disposeCount, 0);

        // 2) Subsequent upstream recovery rebuilds derivedAsync out of AsyncError!
        raw = 'world!';
        root.invalidate(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(await child.read(derivedAsync.future), 'C:6');
        expect(rootObs.disposeCount, 0);

        // 3) Initial build selector throw on cross-container AsyncProvider also retains fallback subscription & recovers
        raw = null;
        root.invalidate(src);
        await Future<void>.delayed(Duration.zero);

        final initialThrowAsync = AsyncProvider<String>((ref) async {
          final c = ref.scope(childScope);
          return '$c:${ref.watch(src.select((s) => s!.toUpperCase()))}';
        }, autoDispose: true);
        final subInit = child.listen<AsyncValue<String>>(
          initialThrowAsync,
          (_, _) {},
        );
        await Future<void>.delayed(Duration.zero);
        expect(child.read(initialThrowAsync), isA<AsyncError<String>>());

        raw = 'ok';
        root.invalidate(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(await child.read(initialThrowAsync.future), 'C:OK');

        subInit.close();
        sub.close();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(rootObs.disposeCount, 1);

        child.dispose();
        root.dispose();
      },
    );

    test(
      'multiple _SelectDepChecks do not short-circuit failure baselines or prematurely mutate acceptedStages when sync rebuild throws',
      () async {
        // 1) Multi-select where checkX short-circuited checkLabel across failed rebuilds, then x reverted and item returned to stage-0 id=1 with new label
        var s = (seq: 0, x: 1, item: const _R7Item(1, 'ok'));
        final src = Provider<({int seq, int x, _R7Item item})>((_) => s);
        var pings = 0;
        var pingVal = 0;
        final pingProv = Provider<int>((_) => pingVal);

        final derived = Provider<String>((ref) {
          ref.listen<int>(pingProv, (_, _) => pings++);
          final x = ref.watch(src.select((v) => v.x));
          final label = ref.watch(
            src.select((v) => v.item).select((i) => i.label),
          );
          if (x == 99 || label == 'bad') {
            throw StateError('transient derived error');
          }
          return '$x:$label';
        });

        final c = ProviderContainer();
        final sub = c.listen<String>(derived, (_, _) {});
        expect(c.read(derived), '1:ok');

        final errs = <Object>[];
        // Step 1: (2, (2, 'bad')) -> throws
        await runZonedGuarded(() async {
          s = (seq: 1, x: 2, item: const _R7Item(2, 'bad'));
          c.refresh(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 1);

        // Step 2: (1, (2, 'bad')) -> x reverts to 1 while label is still 'bad' -> throws
        await runZonedGuarded(() async {
          s = (seq: 2, x: 1, item: const _R7Item(2, 'bad'));
          c.refresh(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        // Step 3: (1, (1, 'NEW_LABEL')) -> stage-0 id returns to 1 with new label -> MUST rebuild!
        s = (seq: 3, x: 1, item: const _R7Item(1, 'NEW_LABEL'));
        c.refresh(src);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(derived), '1:NEW_LABEL');

        // 2) Failed rebuild on x == 99 while checkLabel saw clean stage-0 id transition (1 -> 2, label unchanged 'NEW_LABEL')
        // must NOT prematurely advance checkLabel.acceptedStages[0] to id=2!
        errs.clear();
        await runZonedGuarded(() async {
          s = (seq: 4, x: 99, item: const _R7Item(2, 'NEW_LABEL'));
          c.refresh(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 1);

        // Step B: x stays 99 while label changes on id=2 ('NEW_LABEL' -> 'bad') -> throws
        await runZonedGuarded(() async {
          s = (seq: 5, x: 99, item: const _R7Item(2, 'bad'));
          c.refresh(src);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        // Step C: x recovers to 1 while item has id=2 and 'AFTER_99' -> MUST rebuild to '1:AFTER_99' and restore ref.listen!
        s = (seq: 6, x: 1, item: const _R7Item(2, 'AFTER_99'));
        c.refresh(src);
        await Future<void>.delayed(Duration.zero);
        expect(c.read(derived), '1:AFTER_99');

        pingVal = 1;
        c.refresh(pingProv);
        await Future<void>.delayed(Duration.zero);
        expect(pings, 1);

        sub.close();
        c.dispose();
      },
    );

    test(
      'post-reset read, subscription.read, and downstream watch never leak pre-reset stale state from failed-reset watched sync provider',
      () async {
        var failY = false;
        var tenant = 'SecretTenantA';
        final y = Provider<String>((_) {
          if (failY) throw StateError('unauthenticated');
          return tenant;
        });
        final x = Provider<String>((ref) => 'x:${ref.watch(y)}');

        final c = ProviderContainer();
        final subY = c.listen<String>(y, (_, _) {});
        expect(c.read(y), 'SecretTenantA');

        // Switch workspace to TenantB while unauthenticated -> c.reset() throws
        tenant = 'TenantB';
        failY = true;
        expect(() => c.reset(), throwsStateError);

        // Post-reset reads while still failing MUST throw StateError, NEVER return 'SecretTenantA'!
        expect(() => c.read(y), throwsStateError);
        expect(() => subY.read(), throwsStateError);
        expect(() => c.read(x), throwsStateError);

        // Once condition clears, direct c.read(y) / c.read(x) recovers synchronously without needing explicit refresh(y)!
        failY = false;
        expect(c.read(x), 'x:TenantB');
        expect(c.read(y), 'TenantB');
        expect(subY.read(), 'TenantB');

        subY.close();
        c.dispose();
      },
    );

    test(
      'renewed in-flight AsyncProvider probe closes superseded build keepAlive pins so post-await localization evicts cleanly without zombie ancestor nodes',
      () async {
        final childOnly = Scope<String>.required('r12ChildOnly');
        var cfg = 'v1';
        final cfgProv = Provider<String>((_) => cfg);
        final gate = Completer<void>();

        final p = AsyncProvider<String>((ref) async {
          final currentCfg = ref.watch(cfgProv);
          ref.keepAlive();
          await gate.future;
          return '$currentCfg:${ref.scope(childOnly)}';
        }, autoDispose: true);

        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );

        final sub = child.listen<AsyncValue<String>>(p, (_, _) {});
        await Future<void>.delayed(Duration.zero);

        // Supersede Build #1 (which called ref.keepAlive()) via upstream refresh while gate is still incomplete
        cfg = 'v2';
        root.refresh(cfgProv);
        await Future<void>.delayed(Duration.zero);

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(p), const AsyncData<String>('v2:C1'));
        expect(rootObs.fails, isEmpty);
        // `p` was evicted on root (disposeCount == 1), while non-autoDispose `cfgProv` stays on root until root.dispose()
        expect(rootObs.disposeCount, 1);

        sub.close();
        child.dispose();
        root.dispose();
        expect(rootObs.adds.length, equals(rootObs.disposeCount));
      },
    );

    test(
      'cross-container Call migration never resurrects cancelled calls (Concurrency.restart / ancestor.reset / ancestor.dispose) and enforces child.reset() epoch isolation',
      () async {
        final tenant = Scope<String>.required('r12CallTenant');
        final childOnly = Scope<String>.required('r12CallChildOnly');

        // 1) Concurrency.restart on root supersedes in-flight child.invoke -> must NOT migrate to child after await!
        final root1 = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child1 = ProviderContainer(
          parent: root1,
          overrides: [
            tenant.overrideWithValue('Child'),
            childOnly.overrideWithValue('CO'),
          ],
        );
        final ctrl1 = Provider<String>((_) => 'idle');
        final tok1 = ctrl1.mutation<String>(#r12Restart);
        final ping1 = Provider<int>((_) => 0);
        final cancelledListenEvents = <int>[];

        final gate1 = Completer<void>();
        final staleFut = child1.invoke(
          ctrl1.mutate(
            tok1,
            (ref) async {
              ref.listen<int>(
                ping1,
                (_, next) => cancelledListenEvents.add(next),
              );
              await gate1.future;
              final co = ref.scope(childOnly);
              ref.state = 'zombie:$co';
              return 'zombie';
            },
            concurrency: Concurrency.restart,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Supersede on root1!
        expect(
          await root1.invoke(
            ctrl1.mutate(
              tok1,
              (ref) async => 'winner',
              concurrency: Concurrency.restart,
            ),
          ),
          'winner',
        );

        // Call-scoped listener on superseded run must NOT fire
        root1.refresh(ping1);
        await Future<void>.delayed(Duration.zero);
        expect(cancelledListenEvents, isEmpty);

        // Resume staleFut: must throw CancelledMutation and leave child1 completely untouched!
        gate1.complete();
        await expectLater(staleFut, throwsA(isA<CancelledMutation>()));
        expect(child1.read(ctrl1), 'idle');
        expect(child1.read(tok1), isA<SuccessMutationState<String>>());
        expect(
          (child1.read(tok1) as SuccessMutationState<String>).value,
          'winner',
        );
        child1.dispose();
        root1.dispose();

        // 2) child.reset() while pre-reset child.invoke is still unlocalized on root -> cannot enter child Session 2!
        final root2 = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child2 = ProviderContainer(
          parent: root2,
          overrides: [tenant.overrideWithValue('Child')],
        );
        final ctrl2 = Provider<String>((_) => 'idle');
        final tok2 = ctrl2.mutation<String>(#r12ChildReset);
        final root2TokSub = root2.listen<MutationState<String>>(tok2, (_, _) {});

        final gate2 = Completer<void>();
        final preResetChildFut = child2.invoke(
          ctrl2.mutate(
            tok2,
            (ref) async {
              ref.state = 'session1-optimistic';
              await gate2.future;
              final t = ref.scope(tenant);
              ref.state = 'session1:$t';
              return 'session1:$t';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Reset child2 to Session 2 BEFORE gate2 completes!
        child2.reset();

        gate2.complete();
        await expectLater(preResetChildFut, throwsA(isA<CancelledMutation>()));

        // Neither root2 nor child2 Session 2 may be polluted by cancelled Session 1!
        expect(root2.read(ctrl2), 'idle');
        expect(root2.read(tok2), isA<IdleMutationState<String>>());
        expect(child2.read(ctrl2), 'idle');
        expect(child2.read(tok2), isA<IdleMutationState<String>>());

        root2TokSub.close();
        child2.dispose();
        root2.dispose();
      },
    );
  });

  group('Review Round 13 regressions', () {
    test(
      'cross-container multi-select ref.watch rolls back and skips stage-0 acceptedStages advancement across failed sync rebuilds in both watch orders',
      () async {
        final childScope = Scope<String>.required('r13CrossMultiScope');
        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        var s = (seq: 0, x: 1, item: const _R7Item(1, 'ok'));
        final src = Provider<({int seq, int x, _R7Item item})>((_) => s);

        // Order A: label watched BEFORE x
        final derivedLabelFirst = Provider<String>((ref) {
          final c = ref.scope(childScope);
          final label = ref.watch(
            src.select((v) => v.item).select((i) => i.label),
          );
          final x = ref.watch(src.select((v) => v.x));
          if (x == 99 || label == 'bad') {
            throw StateError('transient A');
          }
          return '$c:$x:$label';
        });

        // Order B: x watched BEFORE label
        final derivedXFirst = Provider<String>((ref) {
          final c = ref.scope(childScope);
          final x = ref.watch(src.select((v) => v.x));
          final label = ref.watch(
            src.select((v) => v.item).select((i) => i.label),
          );
          if (x == 99 || label == 'bad') {
            throw StateError('transient B');
          }
          return '$c:$x:$label';
        });

        final subA = child.listen<String>(derivedLabelFirst, (_, _) {});
        final subB = child.listen<String>(derivedXFirst, (_, _) {});
        expect(child.read(derivedLabelFirst), 'C:1:ok');
        expect(child.read(derivedXFirst), 'C:1:ok');

        final errs = <Object>[];
        // Update 1: stage-0 id advances 1 -> 2 while leaf stays 'ok', x = 99 throws!
        await runZonedGuarded(() async {
          s = (seq: 1, x: 99, item: const _R7Item(2, 'ok'));
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        // Update 2: x recovers to 1 while item keeps id=2 with 'bad' -> throws!
        await runZonedGuarded(() async {
          s = (seq: 2, x: 1, item: const _R7Item(2, 'bad'));
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 4);

        // Update 3: item keeps id=2 with 'AFTER_99' -> BOTH watch orders MUST rebuild!
        s = (seq: 3, x: 1, item: const _R7Item(2, 'AFTER_99'));
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(derivedLabelFirst), 'C:1:AFTER_99');
        expect(child.read(derivedXFirst), 'C:1:AFTER_99');

        subA.close();
        subB.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      '_ProbeContext.isProviderLocalizedBelowAncestor shares ancestor providers watching .notifier or .future when descendants only have unrelated overrides',
      () async {
        final unrelatedScope = Scope<int>.required('r13Unrelated');
        var helperBuilds = 0;
        final counter = _MutableCounterProvider();
        final helper = Provider<(_MutableCounterProvider, Object)>((ref) {
          helperBuilds++;
          return (ref.watch(counter.notifier), Object());
        });

        var greetingBuilds = 0;
        final userAsync = AsyncProvider<String>((_) => 'Alice');
        final greeting = AsyncProvider<String>((ref) async {
          greetingBuilds++;
          return 'Hi ${await ref.watch(userAsync.future)}';
        });

        final root = ProviderContainer();
        final child1 = ProviderContainer(
          parent: root,
          overrides: [unrelatedScope.overrideWithValue(1)],
        );
        final child2 = ProviderContainer(
          parent: root,
          overrides: [unrelatedScope.overrideWithValue(2)],
        );

        final h1 = child1.read(helper);
        final h2 = child2.read(helper);
        final hRoot = root.read(helper);
        expect(helperBuilds, 1);
        expect(identical(h1.$2, h2.$2), isTrue);
        expect(identical(h1.$2, hRoot.$2), isTrue);

        expect(await child1.read(greeting.future), 'Hi Alice');
        expect(await child2.read(greeting.future), 'Hi Alice');
        expect(await root.read(greeting.future), 'Hi Alice');
        expect(greetingBuilds, 1);

        child2.dispose();
        child1.dispose();
        root.dispose();
      },
    );

    test(
      'mid-flight child.reset() on unlocalized child.invoke immediately rolls back ancestor state, cache, and PendingMutationState, marks Ref cancelled, and drops queued child runs',
      () async {
        final tenant = Scope<String>.required('r13ResetTenant');
        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        final ctrl = Provider<String>((_) => 'idle');
        final other = Provider<int>((_) => 0);
        final tok = ctrl.mutation<String>(#r13Save);
        final rootTokSub = root.listen<MutationState<String>>(tok, (_, _) {});

        final gate = Completer<void>();
        late Ref<String> capturedRef;
        var queuedChild2Ran = false;

        final fut1 = child.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              capturedRef = ref;
              ref.state = 'session1-optimistic';
              ref.cacheSet(#r13Key, 'session1-cache');
              await gate.future;
              ref.invalidate(other);
              return 'done';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final fut2 = child.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              queuedChild2Ran = true;
              return 'queued-should-not-run';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(root.read(ctrl), 'session1-optimistic');
        expect(root.read(tok), isA<PendingMutationState<String>>());

        // Reset child while fut1 is in-flight and fut2 is queued on root!
        child.reset();

        // Queued fut2 rejects immediately with CancelledMutation
        await expectLater(fut2, throwsA(isA<CancelledMutation>()));
        expect(queuedChild2Ran, isFalse);

        // Ref of fut1 is immediately cancelled & unmounted, and root state/cache/token rolled back!
        expect(capturedRef.isCancelled, isTrue);
        expect(capturedRef.mounted, isFalse);
        expect(() => capturedRef.checkCancelled(), throwsA(isA<CancelledMutation>()));
        expect(root.read(ctrl), 'idle');
        expect(root.read(tok), isA<IdleMutationState<String>>());
        final rootSawCache = await root.invoke(
          ctrl.run<String?>((ref) async => ref.cache<String>(#r13Key)),
        );
        expect(rootSawCache, isNull);

        gate.complete();
        await expectLater(fut1, throwsA(isA<CancelledMutation>()));
        expect(root.read(tok), isA<IdleMutationState<String>>());

        rootTokSub.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'mid-flight child.dispose() on unlocalized Call runs call-scoped onDispose, closes call-scoped ref.listen, and cancels ref.emit stream on ancestor',
      () async {
        final childScope = Scope<String>.required('r13DisposeCallScope');
        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        var rootAdDisposed = 0;
        final rootAd = Provider<int>(
          (ref) {
            ref.onDispose(() => rootAdDisposed++);
            return 1;
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final asyncOwner = AsyncProvider<String>((_) async => 'init');
        final rootStreamSub = root.listen<AsyncValue<String>>(
          asyncOwner,
          (_, _) {},
        );
        expect(await root.read(asyncOwner.future), 'init');

        var callOnDisposeRan = false;
        var streamCancelled = false;
        final streamCtrl = StreamController<String>(
          onCancel: () => streamCancelled = true,
        );
        final gate = Completer<void>();

        final fut = child.invoke(
          asyncOwner.run<void>((ref) async {
            ref.onDispose(() => callOnDisposeRan = true);
            ref.listen<int>(rootAd, (_, _) {});
            ref.emit<String>(streamCtrl.stream);
            await gate.future;
          }),
        );
        await Future<void>.delayed(Duration.zero);
        expect(callOnDisposeRan, isFalse);
        expect(rootAdDisposed, 0);

        // Dispose child mid-flight!
        child.dispose();
        expect(callOnDisposeRan, isTrue);
        await Future<void>.delayed(Duration.zero);
        expect(rootAdDisposed, 1);
        expect(streamCancelled, isTrue);

        gate.complete();
        await expectLater(fut, throwsA(isA<CancelledMutation>()));
        await streamCtrl.close();

        rootStreamSub.close();
        root.dispose();
      },
    );

    test(
      'cross-container Concurrency.dropLatest migration does not leak keepAlive pins, cacheSet writes, or stream cancellations onto busy child container',
      () async {
        final tenant = Scope<String>.required('r13DropTenant');
        final childWorker = Provider<int>((_) => 1);
        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        late final ProviderContainer child;

        var childAdDisposed = 0;
        final adProv = AsyncProvider<String>(
          (ref) {
            if (identical(ref.container, child)) {
              ref.onDispose(() => childAdDisposed++);
            }
            return 'init';
          },
          autoDispose: true,
          autoDisposeDelay: Duration.zero,
        );
        final tok = adProv.mutation<String>(#r13Drop);

        child = ProviderContainer(
          parent: root,
          overrides: [
            tenant.overrideWithValue('Child'),
            childWorker.overrideWithValue(2),
          ],
        );

        final gate1 = Completer<void>();
        final run1 = child.invoke(
          adProv.mutate(
            tok,
            (ref) async {
              final link = ref.keepAlive();
              ref.cacheSet(#r13DropCache, 'from-dropped');
              await gate1.future;
              final t = ref.scope(tenant);
              link.close();
              return t;
            },
            concurrency: Concurrency.dropLatest,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Occupy `tok` on `child` via childWorker
        final gate2 = Completer<void>();
        final run2 = child.invoke(
          childWorker.mutate(
            tok,
            (ref) async {
              await gate2.future;
              return 'busy-winner';
            },
            concurrency: Concurrency.dropLatest,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Complete gate1: run1 attempts to migrate to child, sees tok busy, and drops cleanly!
        gate1.complete();
        await expectLater(run1, throwsA(isA<DroppedMutation>()));

        gate2.complete();
        expect(await run2, 'busy-winner');

        // Verify child cache was NOT polluted and child adProv has zero leaked keepAlive pins!
        final childSawCache = await child.invoke(
          childWorker.run<String?>(
            (ref) async => ref.cache<String>(#r13DropCache),
          ),
        );
        expect(childSawCache, isNull);

        // Reading adProv on child and letting autoDispose tick must dispose cleanly (no leaked _keeps > 0)!
        child.read(adProv);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(childAdDisposed, 1);

        child.dispose();
        root.dispose();
      },
    );
  });

  group('Review Round 14 regressions', () {
    test(
      'ProviderSelect._listenIn stamps exact delivered _NodeEvent.seq so rebind between multi-event microtasks preserves in-flight transitions',
      () async {
        var count = 0;
        final counter = Provider<int>((_) => count);
        final c = ProviderContainer();

        final events = <(bool?, bool)>[];
        final sub = c.listen<bool>(
          counter.select((v) => v >= 100),
          (prev, next) => events.add((prev, next)),
        );
        final trig = c.listen<int>(counter, (_, v) {
          if (v == 10) {
            (counter.select<bool>((x) => x >= 40)
                    as ProviderSelect<int, bool>)
                .rebind(sub, (prev, next) => events.add((prev, next)));
          }
        });

        // Two synchronous updates in the same turn: event #1 (10) and event #2 (60)
        count = 10;
        c.refresh(counter);
        count = 60;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);

        expect(events, [(false, true)]);
        expect(sub.read(), isTrue);

        trig.close();
        sub.close();
        c.dispose();
      },
    );

    test(
      'ProviderSelect.rebind safely handles historical stageBaselines and in-flight settledSource outside the new selector domain while throwing atomically on invalid live curSource',
      () async {
        var listState = (items: <String>['a'], activeIndex: 0);
        final listProv = Provider<({List<String> items, int activeIndex})>(
          (_) => listState,
        );
        final c = ProviderContainer();

        final events = <(String?, String)>[];
        final sub = c.listen<String>(
          listProv.select((s) => s.items[0]),
          (prev, next) => events.add((prev, next)),
        );
        expect(sub.read(), 'a');

        // 1) Suppressed update keeps stageBaselines[0] at length-1 list ['a']
        listState = (items: <String>['a', 'b'], activeIndex: 1);
        c.refresh(listProv);
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);

        // Rebind to s.items[1] (out-of-range on historical baseSrc ['a'], valid on curSource ['a', 'b'])
        final selIdx1 =
            listProv.select<String>((s) => s.items[1])
                as ProviderSelect<({List<String> items, int activeIndex}), String>;
        expect(
          selIdx1.rebind(sub, (prev, next) => events.add((prev, next))),
          isTrue,
        );
        expect(sub.read(), 'b');

        // Subsequent update to items[1] == 'B' fires ('b', 'B')
        listState = (items: <String>['a', 'B'], activeIndex: 1);
        c.refresh(listProv);
        await Future<void>.delayed(Duration.zero);
        expect(events, [('b', 'B')]);

        // 2) In-flight update expanding list to length 3 + immediate synchronous rebind to s.items[2]
        events.clear();
        listState = (items: <String>['a', 'B', 'c'], activeIndex: 2);
        c.refresh(listProv);
        final selIdx2 =
            listProv.select<String>((s) => s.items[2])
                as ProviderSelect<({List<String> items, int activeIndex}), String>;
        expect(
          selIdx2.rebind(sub, (prev, next) => events.add((prev, next))),
          isTrue,
        );
        expect(sub.read(), 'c');
        await Future<void>.delayed(Duration.zero);

        // 3) Selector invalid on LIVE curSource still throws atomically!
        final selInvalid =
            listProv.select<String>((s) => s.items[99])
                as ProviderSelect<({List<String> items, int activeIndex}), String>;
        expect(() => selInvalid.rebind(sub), throwsRangeError);
        expect(sub.read(), 'c');

        sub.close();
        c.dispose();
      },
    );

    test(
      'build-scoped ref.keepAlive() releases previous build pins across rebuilds (TTL cache) and does not block ancestor probe eviction on reverse dependents or dynamic child refresh',
      () async {
        // 1) TTL cache keepAlive across refreshValue / refresh auto-disposes cleanly after latest timer expires
        fakeAsync((fa) {
          var disposed = 0;
          var builds = 0;
          final ttlProv = Provider<int>(
            (ref) {
              final link = ref.keepAlive();
              final t = Timer(const Duration(milliseconds: 50), link.close);
              ref.onDispose(t.cancel);
              ref.onDispose(() => disposed++);
              return ++builds;
            },
            autoDispose: true,
            autoDisposeDelay: Duration.zero,
          );

          final c = ProviderContainer();
          expect(c.read(ttlProv), 1);
          fa.elapse(const Duration(milliseconds: 10));
          expect(c.refresh(ttlProv), 2);
          expect(disposed, 1); // Build #1 onDispose

          fa.elapse(const Duration(milliseconds: 60));
          expect(disposed, 2); // Auto-disposed once Build #2 TTL timer closed link2!
          c.dispose();
        });

        // 2) Unretained reverse dependent syncB with ref.keepAlive() on ancestor does NOT block eviction
        final childOnly = Scope<String>.required('r14ChildOnly');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );

        final gate = Completer<void>();
        final asyncA = AsyncProvider<String>((ref) async {
          await gate.future;
          return ref.scope(childOnly);
        }, autoDispose: true);
        final syncB = Provider<AsyncValue<String>>((ref) {
          ref.keepAlive();
          return ref.watch(asyncA);
        }, autoDispose: true);

        final subB = child.listen<AsyncValue<String>>(syncB, (_, _) {});
        await Future<void>.delayed(Duration.zero);

        gate.complete();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(child.read(syncB), const AsyncData<String>('C1'));
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));
        subB.close();

        // 3) Settled build-scoped keepAlive on root evicts cleanly when child.refreshValue localizes dynamically
        var useScope = false;
        final dynAsync = AsyncProvider<String>((ref) async {
          ref.keepAlive();
          await Future<void>.delayed(Duration.zero);
          return useScope ? 'dyn:${ref.scope(childOnly)}' : 'shared';
        }, autoDispose: true);

        expect(await child.read(dynAsync.future), 'shared');
        useScope = true;
        expect(await child.refreshValue(dynAsync), 'dyn:C1');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        child.dispose();
        root.dispose();
      },
    );

    test(
      'cross-container invoke tracks no-override child dispose/reset and 3-level intermediate mid.dispose() mid-flight',
      () async {
        // 1) No-override child container dispose() and reset()
        final root = ProviderContainer();
        final noOverrideChild = ProviderContainer(parent: root);
        final ctrl = Provider<String>((_) => 'idle');
        final tok = ctrl.mutation<String>(#r14NoOverride);
        final rootTokSub = root.listen<MutationState<String>>(tok, (_, _) {});

        var callDisposed = false;
        var queuedRan = false;
        final gate1 = Completer<void>();

        final fut1 = noOverrideChild.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              ref.onDispose(() => callDisposed = true);
              ref.state = 'opt';
              await gate1.future;
              return 'ok';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final fut2 = noOverrideChild.invoke(
          ctrl.mutate(
            tok,
            (ref) async {
              queuedRan = true;
              return 'ran2';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        noOverrideChild.dispose();
        expect(callDisposed, isTrue);
        expect(root.read(ctrl), 'idle');
        expect(root.read(tok), isA<IdleMutationState<String>>());
        await expectLater(fut2, throwsA(isA<CancelledMutation>()));
        expect(queuedRan, isFalse);

        gate1.complete();
        await expectLater(fut1, throwsA(isA<CancelledMutation>()));
        rootTokSub.close();
        root.dispose();

        // 2) 3-level root -> mid -> leaf where mid.dispose() runs mid-flight
        final midScope = Scope<String>.required('r14MidScope');
        final leafScope = Scope<String>.required('r14LeafScope');
        final root3 = ProviderContainer();
        final mid3 = ProviderContainer(
          parent: root3,
          overrides: [midScope.overrideWithValue('M')],
        );
        final leaf3 = ProviderContainer(
          parent: mid3,
          overrides: [leafScope.overrideWithValue('L')],
        );

        final ctrl3 = Provider<String>((_) => 'idle');
        final tok3 = ctrl3.mutation<String>(#r14MidDispose);
        final root3TokSub = root3.listen<MutationState<String>>(
          tok3,
          (_, _) {},
        );

        var leafCallDisposed = false;
        final gate3 = Completer<void>();
        final leafFut = leaf3.invoke(
          ctrl3.mutate(
            tok3,
            (ref) async {
              ref.onDispose(() => leafCallDisposed = true);
              ref.state = 'leaf-opt';
              await gate3.future;
              return ref.scope(leafScope);
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Dispose intermediate `mid3` mid-flight!
        mid3.dispose();
        expect(leafCallDisposed, isTrue);
        expect(root3.read(ctrl3), 'idle');
        expect(root3.read(tok3), isA<IdleMutationState<String>>());

        gate3.complete();
        await expectLater(leafFut, throwsA(isA<CancelledMutation>()));

        root3TokSub.close();
        leaf3.dispose();
        root3.dispose();
      },
    );
  });

  group('Review Round 15 regressions', () {
    test(
      'ProviderSelect.rebind fast-forwards (syncAcceptedToCurrent and settledDomainFailed) suppress stale buffered _NodeEvents while delivering subsequent updates',
      () async {
        // 1) syncAcceptedToCurrent: true during multi-event microtask delivery
        var count = 0;
        final counter = Provider<int>((_) => count);
        final c = ProviderContainer();

        final events = <(bool?, bool)>[];
        final sub = c.listen<bool>(
          counter.select((v) => v >= 100),
          (prev, next) => events.add((prev, next)),
        );
        final trig = c.listen<int>(counter, (_, v) {
          if (v == 10) {
            (counter.select<bool>((x) => x >= 40)
                    as ProviderSelect<int, bool>)
                .rebind(sub, (prev, next) => events.add((prev, next)), true);
          }
        });

        count = 10;
        c.refresh(counter);
        count = 60;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);

        expect(events, isEmpty);
        expect(sub.read(), isTrue);

        // Subsequent update after fast-forward delivers normally
        count = 5;
        c.refresh(counter);
        await Future<void>.delayed(Duration.zero);
        expect(events, [(true, false)]);
        expect(sub.read(), isFalse);

        trig.close();
        sub.close();

        // 2) settledDomainFailed fast-forward (syncAcceptedToCurrent: false) suppresses stale out-of-domain buffered event
        var items = <String>['a'];
        var tag = 0;
        final listProv = Provider<({int tag, List<String> items})>(
          (_) => (tag: tag, items: items),
        );
        final listEvents = <(String?, String)>[];
        final listSub = c.listen<String>(
          listProv.select((s) => s.items[0]),
          (prev, next) => listEvents.add((prev, next)),
        );
        final listTrig = c.listen<({int tag, List<String> items})>(
          listProv,
          (_, v) {
            if (v.tag == 1) {
              final sel1 =
                  listProv.select<String>((s) => s.items[1])
                      as ProviderSelect<({int tag, List<String> items}), String>;
              sel1.rebind(
                listSub,
                (prev, next) => listEvents.add((prev, next)),
              );
            }
          },
        );

        // Event #1 still has length 1 ['a']; Event #2 expands to ['a', 'b']
        tag = 1;
        items = <String>['a'];
        c.refresh(listProv);
        tag = 2;
        items = <String>['a', 'b'];
        c.refresh(listProv);
        await Future<void>.delayed(Duration.zero);

        expect(listEvents, isEmpty);
        expect(listSub.read(), 'b');

        tag = 3;
        items = <String>['a', 'B'];
        c.refresh(listProv);
        await Future<void>.delayed(Duration.zero);
        expect(listEvents, [('b', 'B')]);

        listTrig.close();
        listSub.close();
        c.dispose();
      },
    );

    test(
      'cross-container multi-select rolls back uncommitted clean advances across buffered multi-event throws and multi-turn clean-advance-before-throw',
      () async {
        final childScope = Scope<String>.required('r15CrossMultiScope');
        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [childScope.overrideWithValue('C')],
        );

        var s = (seq: 0, x: 1, item: const _R7Item(1, 'ok'));
        final src = Provider<({int seq, int x, _R7Item item})>((_) => s);

        final derivedLabelFirst = Provider<String>((ref) {
          final c = ref.scope(childScope);
          final label = ref.watch(
            src.select((v) => v.item).select((i) => i.label),
          );
          final x = ref.watch(src.select((v) => v.x));
          if (x == 99 || label == 'bad') {
            throw StateError('transient A');
          }
          return '$c:$x:$label';
        });

        final derivedXFirst = Provider<String>((ref) {
          final c = ref.scope(childScope);
          final x = ref.watch(src.select((v) => v.x));
          final label = ref.watch(
            src.select((v) => v.item).select((i) => i.label),
          );
          if (x == 99 || label == 'bad') {
            throw StateError('transient B');
          }
          return '$c:$x:$label';
        });

        final subA = child.listen<String>(derivedLabelFirst, (_, _) {});
        final subB = child.listen<String>(derivedXFirst, (_, _) {});
        expect(child.read(derivedLabelFirst), 'C:1:ok');
        expect(child.read(derivedXFirst), 'C:1:ok');

        // 1) Buffered multi-event in the same synchronous turn:
        // Event #1 clean-advances stage-0 id 1->2 while x changes 1->2;
        // Event #2 reverts x->1 while label='bad' makes live rebuild throw!
        final errs = <Object>[];
        await runZonedGuarded(() async {
          s = (seq: 1, x: 2, item: const _R7Item(2, 'ok'));
          root.refresh(src);
          s = (seq: 2, x: 1, item: const _R7Item(2, 'bad'));
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs, isNotEmpty);

        s = (seq: 3, x: 1, item: const _R7Item(2, 'AFTER_99'));
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(derivedLabelFirst), 'C:1:AFTER_99');
        expect(child.read(derivedXFirst), 'C:1:AFTER_99');

        // 2) Multi-turn clean-advance-before-throw:
        // Turn 1 clean-advances id 2->3 with 'AFTER_99'; Turn 2 throws x=99;
        // Turn 3 reverts x=1 with label='bad' (throws); Turn 4 recovers label='FINAL_3'!
        s = (seq: 4, x: 1, item: const _R7Item(3, 'AFTER_99'));
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        errs.clear();
        await runZonedGuarded(() async {
          s = (seq: 5, x: 99, item: const _R7Item(3, 'AFTER_99'));
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 2);

        await runZonedGuarded(() async {
          s = (seq: 6, x: 1, item: const _R7Item(3, 'bad'));
          root.refresh(src);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }, (e, _) => errs.add(e));
        expect(errs.length, 4);

        s = (seq: 7, x: 1, item: const _R7Item(3, 'FINAL_3'));
        root.refresh(src);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(child.read(derivedLabelFirst), 'C:1:FINAL_3');
        expect(child.read(derivedXFirst), 'C:1:FINAL_3');

        subA.close();
        subB.close();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'ancestor AsyncProvider watching ref.watch(asyncA.future) evicts cleanly on post-await child localization without zombie errors, while external .future reads still pin autoDispose providers',
      () async {
        // 1) Unretained ancestor asyncB watching asyncA.future evicts cleanly when asyncA localizes post-await
        final childOnly = Scope<String>.required('r15ChildOnly');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );

        final gateA = Completer<void>();
        final asyncA = AsyncProvider<String>((ref) async {
          await gateA.future;
          return ref.scope(childOnly);
        }, autoDispose: true);
        final asyncB = AsyncProvider<String>((ref) async {
          final a = await ref.watch(asyncA.future);
          return 'B:$a';
        }, autoDispose: true);

        final childBFut = child.read(asyncB.future);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        gateA.complete();
        expect(await childBFut, 'B:C1');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        // 2) Concurrent external root.read(dynB.future) + child.read(dynB.future) retains root nodes for root caller
        final tenant = Scope<String>.required('r15Tenant');
        final rootT = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
        );
        final childT = ProviderContainer(
          parent: rootT,
          overrides: [tenant.overrideWithValue('Child')],
        );
        final gateT = Completer<void>();
        final dynA = AsyncProvider<String>((ref) async {
          await gateT.future;
          return ref.scope(tenant);
        }, autoDispose: true);
        final dynB = AsyncProvider<String>((ref) async {
          return 'B:${await ref.watch(dynA.future)}';
        }, autoDispose: true);

        final rootTFut = rootT.read(dynB.future);
        final childTFut = childT.read(dynB.future);
        gateT.complete();
        expect(await rootTFut, 'B:Root');
        expect(await childTFut, 'B:Child');
        childT.dispose();
        rootT.dispose();

        // 3) Standalone external c.read(autoDisposeAsync.future) pins autoDisposeAsync across ticks until completion
        var adDisposed = 0;
        final gateAd = Completer<int>();
        final adAsync = AsyncProvider<int>((ref) {
          ref.onDispose(() => adDisposed++);
          return gateAd.future;
        }, autoDispose: true);
        final c = ProviderContainer();
        final f = c.read(adAsync.future);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(adDisposed, 0);

        gateAd.complete(42);
        expect(await f, 42);
        await Future<void>.delayed(Duration.zero);
        expect(adDisposed, 1);

        c.dispose();
        child.dispose();
        root.dispose();
      },
    );

    test(
      'ProviderContainer.reset() resets _buildKeeps and _committedBuildKeepLinks so post-reset external Call retainers prevent ancestor eviction during child localization',
      () async {
        final tenant = Scope<String>.required('r15ResetKeepTenant');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
          observers: [rootObs],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        var useScope = false;
        final p = AsyncProvider<String>((ref) async {
          ref.keepAlive();
          await Future<void>.delayed(Duration.zero);
          return useScope ? 'scoped:${ref.scope(tenant)}' : 'shared';
        }, autoDispose: true);
        final saveTok = p.mutation<String>(#r15Save);

        final sub = root.listen<AsyncValue<String>>(p, (_, _) {});
        expect(await root.read(p.future), 'shared');

        // Reset root while p is externally watched (previously drifted _buildKeeps > _keeps!)
        root.reset();
        expect(await root.read(p.future), 'shared');
        sub.close();

        // Start an in-flight root mutation pinning p via non-build keepLink
        final saveGate = Completer<void>();
        final mutFut = root.invoke(
          p.mutate(saveTok, (ref) async {
            await saveGate.future;
            ref.state = const AsyncData<String>('root-saved');
            return 'root-saved';
          }),
        );
        await Future<void>.delayed(Duration.zero);

        // Dynamically localize p to child via child.refreshValue(p): root's p MUST stay alive for mutFut!
        useScope = true;
        expect(await child.refreshValue(p), 'scoped:Child');

        saveGate.complete();
        expect(await mutFut, 'root-saved');
        expect(root.read(p), const AsyncData<String>('root-saved'));
        expect(rootObs.fails, isEmpty);

        child.dispose();
        root.dispose();
      },
    );

    test(
      'cross-container Call where tokenOwner is overridden below stateOwner immediately rolls back ancestor state, cache, stream, and disposers on child reset/dispose and intermediate mid.dispose()',
      () async {
        // 1) child.reset() and child.dispose() when tokHost is overridden on child and sharedState is on root
        final tokHost = Provider<int>((_) => 0);
        final crossTok = MutationToken<String>(owner: tokHost, symbol: #r15Cross);
        final sharedState = Provider<String>((_) => 'root-idle');

        final root = ProviderContainer();
        final child = ProviderContainer(
          parent: root,
          overrides: [tokHost.overrideWithValue(1)],
        );

        var disposed1 = false;
        var queued2Ran = false;
        final gate1 = Completer<void>();
        final fut1 = child.invoke(
          sharedState.mutate(
            crossTok,
            (ref) async {
              ref.onDispose(() => disposed1 = true);
              ref.state = 'child-optimistic';
              ref.cacheSet(#r15CrossCache, 'dirty');
              await gate1.future;
              return 'done1';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final fut2 = child.invoke(
          sharedState.mutate(
            crossTok,
            (ref) async {
              queued2Ran = true;
              return 'done2';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        expect(root.read(sharedState), 'child-optimistic');
        expect(child.read(crossTok), isA<PendingMutationState<String>>());

        // Reset child mid-flight: root state & cache MUST roll back immediately!
        child.reset();
        expect(disposed1, isTrue);
        expect(root.read(sharedState), 'root-idle');
        expect(child.read(crossTok), isA<IdleMutationState<String>>());
        await expectLater(fut2, throwsA(isA<CancelledMutation>()));
        expect(queued2Ran, isFalse);
        final rootCacheAfterReset = await root.invoke(
          sharedState.run<String?>((ref) async => ref.cache<String>(#r15CrossCache)),
        );
        expect(rootCacheAfterReset, isNull);

        gate1.complete();
        await expectLater(fut1, throwsA(isA<CancelledMutation>()));

        // Now verify child.dispose() with Concurrency.concurrent (_executeSimple)
        var disposedSimple = false;
        final gateSimple = Completer<void>();
        final futSimple = child.invoke(
          sharedState.mutate(
            crossTok,
            (ref) async {
              ref.onDispose(() => disposedSimple = true);
              ref.state = 'child-opt-simple';
              ref.cacheSet(#r15CrossCache2, 'dirty2');
              await gateSimple.future;
              return 'simple';
            },
            concurrency: Concurrency.concurrent,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(root.read(sharedState), 'child-opt-simple');

        child.dispose();
        expect(disposedSimple, isTrue);
        expect(root.read(sharedState), 'root-idle');
        final rootCacheAfterDispose = await root.invoke(
          sharedState.run<String?>(
            (ref) async => ref.cache<String>(#r15CrossCache2),
          ),
        );
        expect(rootCacheAfterDispose, isNull);

        gateSimple.complete();
        await expectLater(futSimple, throwsA(isA<CancelledMutation>()));
        root.dispose();

        // 2) 3-level root -> mid -> leaf where tokHost is overridden on leaf, sharedState on root, and mid.dispose() runs
        final root3 = ProviderContainer();
        final mid3 = ProviderContainer(parent: root3);
        final leaf3 = ProviderContainer(
          parent: mid3,
          overrides: [tokHost.overrideWithValue(2)],
        );

        var leafQueuedRan = false;
        final gate3 = Completer<void>();
        final leafFut1 = leaf3.invoke(
          sharedState.mutate(
            crossTok,
            (ref) async {
              ref.state = 'leaf-opt';
              await gate3.future;
              return 'leaf1';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        final leafFut2 = leaf3.invoke(
          sharedState.mutate(
            crossTok,
            (ref) async {
              leafQueuedRan = true;
              return 'leaf2';
            },
            concurrency: Concurrency.queue,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(root3.read(sharedState), 'leaf-opt');

        mid3.dispose();
        expect(root3.read(sharedState), 'root-idle');
        expect(leaf3.read(crossTok), isA<IdleMutationState<String>>());
        await expectLater(leafFut2, throwsA(isA<CancelledMutation>()));
        expect(leafQueuedRan, isFalse);

        gate3.complete();
        await expectLater(leafFut1, throwsA(isA<CancelledMutation>()));

        leaf3.dispose();
        root3.dispose();
      },
    );

    test(
      'user try/catch wrapping _LocalizeToChildSignal localizes cleanly across sync Provider, sync/async AsyncProvider, refresh, invalidate, and refreshValue',
      () async {
        final tenant = Scope<String>.required('r15WrappedScope');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(
          overrides: [tenant.overrideWithValue('Root')],
          observers: [rootObs],
        );
        final child = ProviderContainer(
          parent: root,
          overrides: [tenant.overrideWithValue('Child')],
        );

        String readWrappedScope(Ref<dynamic> ref) {
          try {
            return ref.scope(tenant);
          } catch (e) {
            throw StateError('wrapped: $e');
          }
        }

        // 1) Initial sync Provider probe
        final syncP = Provider<String>((ref) => 'sync:${readWrappedScope(ref)}');
        expect(child.read(syncP), 'sync:Child');
        expect(root.read(syncP), 'sync:Root');

        // 2) Initial synchronous AsyncProvider probe
        final syncAsyncP = AsyncProvider<String>(
          (ref) => 'syncAsync:${readWrappedScope(ref)}',
        );
        expect(await child.read(syncAsyncP.future), 'syncAsync:Child');
        expect(await root.read(syncAsyncP.future), 'syncAsync:Root');

        // 3) Post-await AsyncProvider probe
        final postAsyncP = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          return 'postAsync:${readWrappedScope(ref)}';
        });
        expect(await child.read(postAsyncP.future), 'postAsync:Child');
        expect(await root.read(postAsyncP.future), 'postAsync:Root');

        // 4) Dynamic localization via child.refresh on sync Provider
        var useScopeSync = false;
        final dynSync = Provider<String>(
          (ref) => useScopeSync ? 'dynSync:${readWrappedScope(ref)}' : 'shared',
        );
        expect(child.read(dynSync), 'shared');
        useScopeSync = true;
        expect(child.refresh(dynSync), 'dynSync:Child');
        expect(root.read(dynSync), 'dynSync:Root');

        // 5) Dynamic localization via child.invalidate on sync & async AsyncProvider
        var useScopeInvSync = false;
        final dynInvSyncAsync = AsyncProvider<String>(
          (ref) => useScopeInvSync
              ? 'invSync:${readWrappedScope(ref)}'
              : 'sharedInv1',
        );
        expect(await child.read(dynInvSyncAsync.future), 'sharedInv1');
        useScopeInvSync = true;
        child.invalidate(dynInvSyncAsync);
        expect(await child.read(dynInvSyncAsync.future), 'invSync:Child');

        var useScopeInvPost = false;
        final dynInvPostAsync = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          return useScopeInvPost
              ? 'invPost:${readWrappedScope(ref)}'
              : 'sharedInv2';
        });
        expect(await child.read(dynInvPostAsync.future), 'sharedInv2');
        useScopeInvPost = true;
        child.invalidate(dynInvPostAsync);
        expect(await child.read(dynInvPostAsync.future), 'invPost:Child');

        // 6) Dynamic localization via child.refreshValue on sync & async AsyncProvider
        var useScopeRvSync = false;
        final dynRvSyncAsync = AsyncProvider<String>(
          (ref) =>
              useScopeRvSync ? 'rvSync:${readWrappedScope(ref)}' : 'sharedRv1',
        );
        expect(await child.read(dynRvSyncAsync.future), 'sharedRv1');
        useScopeRvSync = true;
        expect(await child.refreshValue(dynRvSyncAsync), 'rvSync:Child');

        var useScopeRvPost = false;
        final dynRvPostAsync = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          return useScopeRvPost
              ? 'rvPost:${readWrappedScope(ref)}'
              : 'sharedRv2';
        });
        expect(await child.read(dynRvPostAsync.future), 'sharedRv2');
        useScopeRvPost = true;
        expect(await child.refreshValue(dynRvPostAsync), 'rvPost:Child');

        expect(rootObs.fails, isEmpty);

        child.dispose();
        root.dispose();
      },
    );
  });

  group('Review Round 16 regressions', () {
    test(
      'reactive cascade rebuilds of _FutureProvider do not falsely pin _origin as an external caller during post-await child localization',
      () async {
        final childOnly = Scope<String>.required('r16ChildOnly');
        final rootObs = _RecordingObserver();
        final root = ProviderContainer(observers: [rootObs]);
        final child = ProviderContainer(
          parent: root,
          overrides: [childOnly.overrideWithValue('C1')],
        );

        final gateA = Completer<void>();
        final asyncA = AsyncProvider<String>((ref) async {
          await Future<void>.delayed(Duration.zero);
          // Intermediate refreshing update triggers reactive cascade rebuild of asyncA.future on a stream microtask
          ref.state = const AsyncData<String>('partial', isRefreshing: true);
          await gateA.future;
          return ref.scope(childOnly);
        }, autoDispose: true);
        final asyncB = AsyncProvider<String>((ref) async {
          return 'B:${await ref.watch(asyncA.future)}';
        }, autoDispose: true);

        final childBFut = child.read(asyncB.future);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        gateA.complete();
        expect(await childBFut, 'B:C1');
        expect(rootObs.fails, isEmpty);
        expect(rootObs.adds.length, equals(rootObs.disposeCount));

        child.dispose();
        root.dispose();
      },
    );

    test(
      'internal ref.watch(autoDisposeAsync.future) auto-disposes cleanly when downstream watchers unmount mid-flight without leaking pending requests',
      () async {
        var abortedRequests = 0;
        final pendingCompleter = Completer<int>();
        final adAsync = AsyncProvider<int>((ref) {
          ref.onDispose(() => abortedRequests++);
          return pendingCompleter.future;
        }, autoDispose: true);
        final asyncB = AsyncProvider<int>((ref) async {
          return await ref.watch(adAsync.future);
        }, autoDispose: true);

        final obs = _RecordingObserver();
        final c = ProviderContainer(observers: [obs]);
        final sub = c.listen<AsyncValue<int>>(asyncB, (_, _) {});
        await Future<void>.delayed(Duration.zero);
        expect(abortedRequests, 0);

        // Unmount downstream consumer before pendingCompleter ever completes
        sub.close();
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(abortedRequests, 1);
        expect(obs.adds.length, equals(obs.disposeCount));

        c.dispose();
      },
    );

    test(
      '_FutureProvider never returns a superseded Future across same-turn synchronous resolve + invalidation and preserves read-pin callbacks across rebuilds',
      () async {
        var buildNum = 0;
        var disposedCount = 0;
        final gate1 = Completer<int>();
        final gate3 = Completer<int>();
        final p = AsyncProvider<int>((ref) {
          ref.onDispose(() => disposedCount++);
          buildNum++;
          if (buildNum == 1) return gate1.future;
          if (buildNum == 2) return 10; // synchronous resolve!
          return gate3.future;
        }, autoDispose: true);

        final c = ProviderContainer();
        final f1 = c.read(p.future);

        // Same synchronous turn: Build #2 resolves synchronously to 10, then Build #3 starts async gate3
        c.invalidate(p);
        expect(c.read(p), const AsyncData<int>(10));
        c.invalidate(p);
        expect((c.read(p) as AsyncData<int>).isRefreshing, isTrue);

        final f3 = c.read(p.future);
        expect(identical(f1, f3), isFalse);

        // Let buffered microtasks and autoDispose ticks run while gate3 is still pending:
        // f1 receives buffered 10, while f3 MUST stay pending and pin autoDispose `p` until gate3 completes!
        expect(await f1, 10);
        var f3Completed = false;
        unawaited(f3.then((_) => f3Completed = true));
        final disposedBeforeTicks = disposedCount;
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
        expect(f3Completed, isFalse);
        expect(disposedCount, equals(disposedBeforeTicks));

        gate3.complete(99);
        expect(await f3, 99);
        expect(c.read(p), const AsyncData<int>(99));

        gate1.complete(1);
        c.dispose();
      },
    );
  });
}

final class _R11ValItem {
  const _R11ValItem(this.id, this.val);
  final int id;
  final int val;

  @override
  bool operator ==(Object other) => other is _R11ValItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

final class _R11ExternalLocalizeProvider extends Provider<String> {
  _R11ExternalLocalizeProvider(this.tenant) : super.args(null);

  final Scope<String> tenant;
  bool useScopeInBuild = false;

  @override
  String build(Ref<String> ref) =>
      useScopeInBuild ? 'idle:${ref.scope(tenant)}' : 'idle';

  late final saveTok = mutation<String>(#save);

  Call<String, String> save(Completer<void> gate) => mutate(saveTok, (ref) async {
    ref.state = 'saving';
    await gate.future;
    final t = ref.scope(tenant);
    final res = 'saved:$t';
    ref.state = res;
    return res;
  });
}

final class _R7Item {
  const _R7Item(this.id, this.label);
  final int id;
  final String label;

  @override
  bool operator ==(Object other) => other is _R7Item && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

final class _R7GlitchCheckProvider extends Provider<String> {
  _R7GlitchCheckProvider(this.tenant) : super((_) => 'idle');

  final Scope<String> tenant;
  late final saveTok = mutation<String>(#save);

  Call<String, String> save(Completer<void> gate) => mutate(saveTok, (ref) async {
    ref.state = 'saving';
    await gate.future;
    final t = ref.scope(tenant);
    final res = 'done:$t';
    ref.state = res;
    return res;
  });
}

final class _R6ScopedAsyncProvider extends AsyncProvider<String> {
  _R6ScopedAsyncProvider(this.tenantScope, this.buildGate) : super.args(null);

  final Scope<String> tenantScope;
  final Completer<void> buildGate;

  @override
  FutureOr<String> build(Ref<AsyncValue<String>> ref) async {
    await buildGate.future;
    return 'init:${ref.scope(tenantScope)}';
  }

  late final saveTok = mutation<String>(#save);

  Call<String, AsyncValue<String>> saveWithoutScopeRead(
    String name,
    Completer<void> saveGate,
  ) => mutate(saveTok, (ref) async {
    await saveGate.future;
    final res = 'saved:$name';
    ref.state = AsyncData<String>(res);
    return res;
  });
}

final class _R6ActionController extends Provider<String> {
  _R6ActionController(this.midScope, this.leafScope) : super((_) => 'idle');

  final Scope<String> midScope;
  final Scope<String> leafScope;

  late final submitTok = mutation<String>(#submit);

  Call<String, String> submitQueued(
    String label,
    Completer<void> gate,
    List<String> order,
  ) => mutate(
    submitTok,
    (ref) async {
      order.add('start:$label');
      ref.state = 'loading:$label';
      final m = ref.scope(midScope);
      await gate.future;
      final l = ref.scope(leafScope);
      final out = '$label:$m:$l';
      ref.state = 'done:$out';
      order.add('end:$label');
      return out;
    },
    concurrency: Concurrency.queue,
  );
}

final class _ScopedAsyncUserProvider extends AsyncProvider<String> {
  _ScopedAsyncUserProvider(this.tenantScope, this.gate) : super.args(null);

  final Scope<String> tenantScope;
  final Completer<void> gate;

  @override
  FutureOr<String> build(Ref<AsyncValue<String>> ref) async {
    await gate.future;
    return 'user:${ref.scope(tenantScope)}';
  }

  late final renameMut = mutation<String>(#rename);
  Call<String, AsyncValue<String>> rename(String name) =>
      mutate(renameMut, (ref) async => '$name:${ref.scope(tenantScope)}');
}

final class _MutableCounterProvider extends Provider<int> {
  _MutableCounterProvider() : super((_) => 0);

  late final addTok = mutation<int>(#add);
  Call<int, int> add(int delta) => mutate(addTok, (ref) async {
    final next = ref.watch(this) + delta;
    ref.state = next;
    return next;
  });
}

final class _CounterProvider extends Provider<int> {
  _CounterProvider() : super((ref) => 0);
}

final class _ArgsProvider extends Provider<int> {
  _ArgsProvider(Map<Object, Object?> map, List<int> list)
      : super.args((map, list));

  @override
  int build(Ref<int> ref) => 0;
}

final class _RecordPositionalProvider extends Provider<int> {
  _RecordPositionalProvider(super.args) : super.args();

  @override
  int build(Ref<int> ref) => 0;
}

final class _RecordNamedProvider extends Provider<int> {
  _RecordNamedProvider(super.args) : super.args();

  @override
  int build(Ref<int> ref) => 0;
}

final class _RecordEmptyProvider extends Provider<int> {
  _RecordEmptyProvider(super.args) : super.args();

  @override
  int build(Ref<int> ref) => 0;
}

final class _RecordMixedProvider extends Provider<int> {
  _RecordMixedProvider(super.args) : super.args();

  @override
  int build(Ref<int> ref) => 0;
}

final class _FamilyProvider extends Provider<int> {
  _FamilyProvider(this.id) : super.args((id,));

  final int id;
  static final Map<int, int> builds = {};

  @override
  int build(Ref<int> ref) {
    builds[id] = (builds[id] ?? 0) + 1;
    return id;
  }
}

final class _AsyncFamilyProvider extends AsyncProvider<int> {
  _AsyncFamilyProvider(this.id) : super.args((id,));

  final int id;
  static final Map<int, int> builds = {};

  @override
  FutureOr<int> build(Ref<AsyncValue<int>> ref) {
    builds[id] = (builds[id] ?? 0) + 1;
    return id;
  }
}

final class _RecordingObserver extends ProviderObserver {
  final List<Object?> adds = [];
  final List<String> updates = [];
  int disposeCount = 0;
  final List<_FailRecord> fails = [];

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    adds.add(value);
  }

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    updates.add('$previousValue->$newValue');
  }

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    disposeCount++;
  }

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    fails.add(_FailRecord(context.provider, error, stackTrace));
  }
}

final class _UpdateObserver extends ProviderObserver {
  final List<(Object?, Object?)> updates = [];

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    updates.add((previousValue, newValue));
  }
}

final class _FailRecord {
  _FailRecord(this.provider, this.error, this.stackTrace);
  final ProviderBase<dynamic> provider;
  final Object error;
  final StackTrace stackTrace;
}

final class _CollidingArg {
  const _CollidingArg(this.id);
  final String id;

  @override
  bool operator ==(Object other) => other is _CollidingArg && other.id == id;

  @override
  int get hashCode => 42; // Deliberate constant hash collision
}

final class _CollidingFamilyProvider extends Provider<String> {
  _CollidingFamilyProvider(this.arg) : super.args((arg,));
  final _CollidingArg arg;

  @override
  String build(Ref<String> ref) => 'val:${arg.id}';
}
