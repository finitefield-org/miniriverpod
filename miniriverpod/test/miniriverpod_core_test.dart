import 'dart:async';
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
