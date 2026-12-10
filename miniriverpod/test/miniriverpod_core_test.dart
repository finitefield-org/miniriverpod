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
