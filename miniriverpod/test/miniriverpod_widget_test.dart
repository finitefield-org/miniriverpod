import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:miniriverpod/miniriverpod.dart';

typedef AsyncHostBuilder = Widget Function(
  AsyncProvider<int> provider,
  VoidCallback onBuild,
);

String _describeAsync(AsyncValue<int> value) {
  switch (value) {
    case AsyncLoading<int>(:final previous):
      return 'loading:${previous ?? "null"}';
    case AsyncData<int>(:final value, :final isRefreshing):
      return isRefreshing ? 'data:$value:refreshing' : 'data:$value:idle';
    case AsyncError<int>(:final error):
      return 'error:${error.runtimeType}';
  }
}

final List<_AsyncHostCase> _asyncHostCases = [
  _AsyncHostCase(
    'Consumer',
    (provider, onBuild) => Consumer(
      builder: (context, ref) {
        onBuild();
        final value = ref.watch(provider);
        return Text(
          _describeAsync(value),
          textDirection: TextDirection.ltr,
        );
      },
    ),
  ),
  _AsyncHostCase(
    'ConsumerWidget',
    (provider, onBuild) =>
        _AsyncTextConsumerWidget(provider: provider, onBuild: onBuild),
  ),
  _AsyncHostCase(
    'ConsumerStatefulWidget',
    (provider, onBuild) => _AsyncTextConsumerStatefulWidget(
      provider: provider,
      onBuild: onBuild,
    ),
  ),
];

void main() {
  for (final host in _asyncHostCases) {
    testWidgets('${host.name} watches AsyncProvider loading -> data', (
      tester,
    ) async {
      final completer = Completer<int>();
      final provider = AsyncProvider<int>((_) => completer.future);
      var builds = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: _TestApp(home: host.build(provider, () => builds++)),
        ),
      );
      expect(find.text('loading:null'), findsOneWidget);
      expect(builds, 1);

      completer.complete(1);
      await tester.pump();
      await tester.pump();

      expect(find.text('data:1:idle'), findsOneWidget);
      expect(builds, 2);
    });

    testWidgets('${host.name} watches AsyncProvider loading -> error', (
      tester,
    ) async {
      final completer = Completer<int>();
      final provider = AsyncProvider<int>((_) => completer.future);
      var builds = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: _TestApp(home: host.build(provider, () => builds++)),
        ),
      );
      expect(find.text('loading:null'), findsOneWidget);
      expect(builds, 1);

      completer.completeError(StateError('boom'));
      await tester.pump();
      await tester.pump();

      expect(find.text('error:StateError'), findsOneWidget);
      expect(builds, 2);
    });

    testWidgets('${host.name} watches AsyncProvider refreshing updates', (
      tester,
    ) async {
      final container = ProviderContainer();
      final completer = Completer<int>();
      var asyncBuilds = 0;
      final provider = AsyncProvider<int>((_) {
        asyncBuilds++;
        if (asyncBuilds == 1) return 1;
        return completer.future;
      });
      var builds = 0;

      await tester.pumpWidget(
        ProviderScope(
          container: container,
          child: _TestApp(home: host.build(provider, () => builds++)),
        ),
      );
      expect(find.text('data:1:idle'), findsOneWidget);
      expect(builds, 1);

      container.invalidate(provider);
      await tester.pumpAndSettle();

      expect(find.text('data:1:refreshing'), findsOneWidget);
      expect(builds, 2);

      completer.complete(2);
      await tester.pumpAndSettle();

      expect(find.text('data:2:idle'), findsOneWidget);
      expect(builds, 3);

      container.dispose();
    });
  }

  testWidgets('Consumer rebuilds; autoDispose on unmount with delay', (
    tester,
  ) async {
    var disposed = 0;
    final p = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed++);
        return 0;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 20),
    );

    // 同一コンテナを共有して autoDispose をテスト
    final container = ProviderContainer();

    // 1) Consumer が watch している状態
    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) =>
                Text('v=${ref.watch(p)}', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    expect(find.text('v=0'), findsOneWidget);
    expect(disposed, 0);

    // 2) Consumer を取り除く（watcher=0）
    await tester.pumpWidget(
      ProviderScope(
        container: container, // 同じコンテナを維持
        child: const _TestApp(home: SizedBox()),
      ),
    );
    // autoDisposeDelay 経過 → 破棄
    await tester.pump(const Duration(milliseconds: 25));
    expect(disposed, 1);

    // 3) 再度マウントで再build
    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) =>
                Text('v=${ref.watch(p)}', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    expect(find.text('v=0'), findsOneWidget);

    // --- 重要: テスト終了前にツリーを明示的にアンマウントし、コンテナも破棄 ---
    // ツリーを外して購読を0にする（この時点で autoDispose の Timer がスケジュールされ得る）
    await tester.pumpWidget(const SizedBox());
    // 外部管理のコンテナを明示的に破棄して、内部の disposeTimer もキャンセル
    container.dispose();
    // 片付けのマイクロタスクを消化
    await tester.pump();
  });

  testWidgets('UncontrolledProviderScope does not dispose container', (
    tester,
  ) async {
    var disposed = 0;
    final p = Provider<int>((ref) {
      ref.onDispose(() => disposed++);
      return 1;
    });

    final container = ProviderContainer();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              expect(identical(ref.container, container), isTrue);
              return Text(
                'v=${ref.watch(p)}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposed, 0);

    // Unmounting the widget tree must not dispose the container.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(disposed, 0);

    container.dispose();
    expect(disposed, 1);
  });

  testWidgets('ProviderScope with external container does not dispose it', (
    tester,
  ) async {
    var disposed = 0;
    final p = Provider<int>((ref) {
      ref.onDispose(() => disposed++);
      return 1;
    });

    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) => Text(
              'v=${ref.watch(p)}',
              textDirection: TextDirection.ltr,
            ),
          ),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposed, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(disposed, 0);

    container.dispose();
    expect(disposed, 1);
  });

  testWidgets('ProviderScope disposes internally created container', (
    tester,
  ) async {
    var disposed = 0;
    final p = Provider<int>((ref) {
      ref.onDispose(() => disposed++);
      return 1;
    });

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              return Text(
                'v=${ref.watch(p)}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposed, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(disposed, 1);
  });

  testWidgets('ProviderScope internal container uses overrides/observers', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    final observer = _WidgetObserver();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [p.overrideWithValue(42)],
        observers: [observer],
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) => Text(
              'v=${ref.watch(p)}',
              textDirection: TextDirection.ltr,
            ),
          ),
        ),
      ),
    );

    expect(find.text('v=42'), findsOneWidget);
    expect(observer.adds, [42]);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(observer.disposeCount, 1);
  });

  testWidgets('ProviderScope internal container ignores updated overrides', (
    tester,
  ) async {
    final p = Provider<int>((_) => 0);
    final observer1 = _WidgetObserver();
    final observer2 = _WidgetObserver();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [p.overrideWithValue(1)],
        observers: [observer1],
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(observer1.adds, [1]);

    // Rebuild ProviderScope with different overrides/observers.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [p.overrideWithValue(2)],
        observers: [observer2],
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();

    // Internal container is preserved; new overrides/observers are ignored.
    expect(find.text('v=1'), findsOneWidget);
    expect(observer1.adds, [1]);
    expect(observer2.adds, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('ProviderScope does not notify dependents for same container', (
    tester,
  ) async {
    var depsCount = 0;
    var buildCount = 0;
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _DepsCounter(
          onDeps: () => depsCount++,
          onBuild: () => buildCount++,
        ),
      ),
    );

    expect(depsCount, 1);
    expect(buildCount, 1);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _DepsCounter(
          onDeps: () => depsCount++,
          onBuild: () => buildCount++,
        ),
      ),
    );
    await tester.pump();

    expect(buildCount, 2);
    expect(depsCount, 1);

    container.dispose();
  });

  testWidgets('ProviderScope.of asserts without scope', (tester) async {
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          ProviderScope.of(context);
          return const SizedBox();
        },
      ),
    );
    final exception = tester.takeException();
    expect(exception, isA<AssertionError>());
    expect(exception.toString(), contains('No ProviderScope found in context'));
  });

  testWidgets('ProviderScope.of works in StatelessWidget build', (
    tester,
  ) async {
    final container = ProviderContainer();
    ProviderContainer? captured;

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: Builder(
          builder: (context) {
            captured = ProviderScope.of(context);
            return const SizedBox();
          },
        ),
      ),
    );

    expect(identical(captured, container), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('WidgetRef listen auto-cancels on unmount while listenManual persists', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final eventsListen = <String>[];
    final eventsManual = <String>[];
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ListenPersistent(
            provider: p,
            onListen: (prev, next) => eventsListen.add('$prev->$next'),
            onListenManual: (prev, next) => eventsManual.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();

    expect(eventsListen, ['0->1']);
    expect(eventsManual, ['0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    value = 2;
    container.invalidate(p);
    await tester.pump();

    // `ref.listen` auto-cancels on unmount; `ref.listenManual` persists until closed.
    expect(eventsListen, ['0->1']);
    expect(eventsManual, ['0->1', '1->2']);

    container.dispose();
  });

  testWidgets('ProviderScope.of works in State.didChangeDependencies', (
    tester,
  ) async {
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: const _TestApp(home: _ScopeDepsWidget()),
      ),
    );

    expect(find.text('scope=ok'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('WidgetRef listen fireImmediately reports initial value', (
    tester,
  ) async {
    var value = 1;
    final p = Provider<int>((_) => value);
    final eventsListen = <String>[];
    final eventsManual = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _ListenOnce(
            provider: p,
            onListen: (prev, next) {
              eventsListen.add('$prev->$next');
            },
            onListenManual: (prev, next) {
              eventsManual.add('$prev->$next');
            },
          ),
        ),
      ),
    );

    expect(eventsListen, ['null->1']);
    expect(eventsManual, ['null->1']);

    value = 2;
    await tester.pump();
  });

  testWidgets(
      'WidgetRef listen without fireImmediately stays silent after AsyncData',
      (tester) async {
    var value = 0;
    final p = AsyncProvider<int>((_) => value);
    final events = <(AsyncValue<int>?, AsyncValue<int>)>[];
    final listened = ValueNotifier<bool>(false);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              if (!listened.value) {
                listened.value = true;
                ref.listen<AsyncValue<int>>(p, (prev, next) {
                  events.add((prev, next));
                });
              }
              final state = ref.watch(p);
              return Text(
                'v=${state.valueOrNull}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('v=0'), findsOneWidget);
    expect(events, isEmpty);

    value = 1;
    container.invalidate(p);
    await tester.pump();
    await tester.pump();

    expect(events.length, 2);
    expect(events.first.$1, isA<AsyncData<int>>());
    expect((events.first.$2 as AsyncData<int>).isRefreshing, true);
    expect(events.last.$1, isA<AsyncData<int>>());
    expect((events.last.$2 as AsyncData<int>).value, 1);

    container.dispose();
  });

  testWidgets('WidgetRef watch on future selector updates UI', (tester) async {
    final completers = <Completer<int>>[];
    final p = AsyncProvider<int>((_) {
      final completer = Completer<int>();
      completers.add(completer);
      return completer.future;
    });
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              final future = ref.watch(p.future);
              return FutureBuilder<int>(
                future: future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return const Text(
                      'error',
                      textDirection: TextDirection.ltr,
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Text(
                      'loading',
                      textDirection: TextDirection.ltr,
                    );
                  }
                  return Text(
                    'data=${snapshot.data}',
                    textDirection: TextDirection.ltr,
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('loading'), findsOneWidget);

    completers.first.complete(1);
    await tester.pumpAndSettle();
    expect(find.text('data=1'), findsOneWidget);

    container.invalidate(p);
    await tester.pumpAndSettle();
    expect(find.text('data=1'), findsOneWidget);

    completers.last.complete(2);
    await tester.pumpAndSettle();
    expect(find.text('data=2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
    await tester.pump();
  });

  testWidgets('WidgetRef watch reflects ref.emit stream updates', (
    tester,
  ) async {
    final controller = StreamController<int>();
    final container = ProviderContainer();
    final p = AsyncProvider<int>(
      (ref) {
        ref.emit(controller.stream);
        return 0;
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              final state = ref.watch(p);
              return Text(
                _describeAsync(state),
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('data:0:idle'), findsOneWidget);

    controller.add(1);
    await tester.pumpAndSettle();
    expect(find.text('data:1:idle'), findsOneWidget);

    controller.addError(StateError('boom'));
    await tester.pumpAndSettle();
    expect(find.text('error:StateError'), findsOneWidget);

    await controller.close();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
    await tester.pump();
  });

  testWidgets('ProviderObserver updates fire via ProviderScope', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final observer = _WidgetUpdateObserver();
    final container = ProviderContainer(observers: [observer]);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(home: _ValueText(p)),
      ),
    );

    expect(find.text('v=0'), findsOneWidget);
    expect(observer.adds, [0]);
    expect(observer.updates, isEmpty);

    value = 1;
    container.invalidate(p);
    await tester.pumpAndSettle();

    expect(find.text('v=1'), findsOneWidget);
    expect(observer.updates, ['0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
    await tester.pump();
  });

  testWidgets('ProviderScope switches container and updates subscriptions', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);

    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposed1, 0);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets(
      'ProviderScope swap detaches old container subscriptions', (tester) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);

    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposed1, 0);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    c1.invalidate(p);
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, greaterThanOrEqualTo(1));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ProviderScope swaps to new container values/observers', (
    tester,
  ) async {
    final p = Provider<int>((_) => 0);
    final observer1 = _WidgetObserver();
    final observer2 = _WidgetObserver();

    final c1 = ProviderContainer(
      overrides: [p.overrideWithValue(1)],
      observers: [observer1],
    );
    final c2 = ProviderContainer(
      overrides: [p.overrideWithValue(2)],
      observers: [observer2],
    );

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(observer1.adds, [1]);
    expect(observer2.adds, isEmpty);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);
    expect(observer1.adds, [1]);
    expect(observer2.adds, [2]);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('UncontrolledProviderScope swaps container values', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);

    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c1,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c2,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ConsumerStatefulWidget didChangeDependencies on container swap', (
    tester,
  ) async {
    final p = Provider<int>((_) => 0);
    final c1 = ProviderContainer(overrides: [p.overrideWithValue(1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWithValue(2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _DidChangeDepsValueWidget(provider: p)),
      ),
    );
    expect(find.text('deps=1 current=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _DidChangeDepsValueWidget(provider: p)),
      ),
    );
    await tester.pump();
    expect(find.text('deps=2 current=2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('Consumer updates subscriptions when container swaps', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);

    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) =>
                Text('v=${ref.watch(p)}', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) =>
                Text('v=${ref.watch(p)}', textDirection: TextDirection.ltr),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ConsumerStatefulWidget updates subscriptions when container swaps', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);

    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueTextStateful(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueTextStateful(p)),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ProviderScope swap does not touch old container afterwards', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);
    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueText(p)),
      ),
    );
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);

    c1.invalidate(p);
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(disposed1, greaterThanOrEqualTo(1));
    expect(disposed2, greaterThanOrEqualTo(1));

    c1.dispose();
    c2.dispose();
  });

  testWidgets(
      'ProviderScope swap detaches old container subscriptions for ConsumerStatefulWidget',
      (tester) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);
    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(home: _ValueTextStateful(p)),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(home: _ValueTextStateful(p)),
      ),
    );
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);

    c1.invalidate(p);
    await tester.pump();
    expect(find.text('v=2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(disposed1, greaterThanOrEqualTo(1));
    expect(disposed2, greaterThanOrEqualTo(1));

    c1.dispose();
    c2.dispose();
  });

  testWidgets('Consumer listen fireImmediately does not loop rebuilds', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    var buildCount = 0;
    var listened = false;
    final events = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              buildCount++;
              if (!listened) {
                listened = true;
                ref.listen<int>(
                  p,
                  (prev, next) => events.add('$prev->$next'),
                  fireImmediately: true,
                );
              }
              return Text(
                'v=${ref.watch(p)}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );

    expect(buildCount, 1);
    expect(events, ['null->1']);

    await tester.pump();
    expect(buildCount, 1);
  });

  testWidgets('ConsumerWidget listen fireImmediately does not loop rebuilds', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    var buildCount = 0;
    final listened = ValueNotifier<bool>(false);
    final events = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _ListenInConsumerWidget(
            provider: p,
            listened: listened,
            onBuild: () => buildCount++,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    expect(buildCount, 1);
    expect(events, ['null->1']);

    await tester.pump();
    expect(buildCount, 1);
  });

  testWidgets('ConsumerWidget listenManual fireImmediately matches listen', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    final listened = ValueNotifier<bool>(false);
    final manualEvents = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _ListenManualInConsumerWidget(
            provider: p,
            listened: listened,
            onListen: (prev, next) => manualEvents.add('$prev->$next'),
          ),
        ),
      ),
    );

    expect(manualEvents, ['null->1']);
  });

  testWidgets(
      'ConsumerStatefulWidget listen fireImmediately does not loop rebuilds', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    var buildCount = 0;
    final listened = ValueNotifier<bool>(false);
    final events = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _ListenInConsumerStateful(
            provider: p,
            listened: listened,
            onBuild: () => buildCount++,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    expect(buildCount, 1);
    expect(events, ['null->1']);

    await tester.pump();
    expect(buildCount, 1);
  });

  testWidgets(
      'ConsumerStatefulWidget listenManual fireImmediately matches listen', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);
    final manualEvents = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _ListenManualInConsumerStateful(
            provider: p,
            onListen: (prev, next) => manualEvents.add('$prev->$next'),
          ),
        ),
      ),
    );

    expect(manualEvents, ['null->1']);
  });

  testWidgets('ConsumerWidget unsubscribes when condition changes', (
    tester,
  ) async {
    var disposedA = 0;
    var disposedB = 0;
    final a = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedA++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final b = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedB++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerWidget(useA: true, a: a, b: b),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerWidget(useA: false, a: a, b: b),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposedA, 1);
    expect(disposedB, 0);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerWidget(useA: true, a: a, b: b),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=1'), findsOneWidget);
    expect(disposedB, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('ConsumerStatefulWidget unsubscribes when condition changes', (
    tester,
  ) async {
    var disposedA = 0;
    var disposedB = 0;
    final a = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedA++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final b = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedB++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerStateful(useA: true, a: a, b: b),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerStateful(useA: false, a: a, b: b),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposedA, 1);
    expect(disposedB, 0);

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ConditionalConsumerStateful(useA: true, a: a, b: b),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=1'), findsOneWidget);
    expect(disposedB, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('ConsumerStatefulWidget injects ref in didChangeDependencies', (
    tester,
  ) async {
    final p = Provider<int>((_) => 1);

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(home: _DidChangeReadWidget(provider: p)),
      ),
    );

    expect(find.text('deps=1 current=1'), findsOneWidget);
  });

  testWidgets(
      'ConsumerStatefulWidget drops old watch on internal setState', (
    tester,
  ) async {
    var disposedA = 0;
    var disposedB = 0;
    final a = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedA++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final b = Provider<int>(
      (ref) {
        ref.onDispose(() => disposedB++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final container = ProviderContainer();
    final key = GlobalKey<_ToggleWatchStatefulState>();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ToggleWatchStateful(
            key: key,
            a: a,
            b: b,
          ),
        ),
      ),
    );
    expect(find.text('v=1'), findsOneWidget);
    expect(disposedA, 0);
    expect(disposedB, 0);

    key.currentState!.toggle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposedA, 1);
    expect(disposedB, 0);

    key.currentState!.toggle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=1'), findsOneWidget);
    expect(disposedB, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('WidgetRef scope/invalidate/refresh/refreshValue work', (
    tester,
  ) async {
    final scope = Scope<String>.required('message');
    var syncCount = 0;
    var asyncCount = 0;
    final syncProvider = Provider<int>((_) => ++syncCount);
    final asyncProvider = AsyncProvider<int>((_) => ++asyncCount);

    final key = GlobalKey<_RefActionHostState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [scope.overrideWithValue('hello')],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _RefActionHost(
            key: key,
            provider: syncProvider,
            asyncProvider: asyncProvider,
            scope: scope,
          ),
        ),
      ),
    );

    expect(find.text('scope=hello s=1 a=1'), findsOneWidget);

    key.currentState!.invalidateSync();
    expect(key.currentState!.readSync(), 2);

    final refreshed = key.currentState!.refreshSync();
    expect(refreshed, 3);
    expect(key.currentState!.readSync(), 3);

    final asyncRefreshed = await key.currentState!.refreshAsync();
    expect(asyncRefreshed, 2);
    expect(key.currentState!.readAsync().valueOrNull, 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('WidgetRef actions trigger UI rebuilds', (tester) async {
    var syncCount = 0;
    var asyncCount = 0;
    final syncProvider = Provider<int>((_) => ++syncCount);
    final asyncProvider = AsyncProvider<int>((_) => ++asyncCount);
    final scope = Scope<String>.required('scope');
    final key = GlobalKey<_RefActionHostState>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [scope.overrideWithValue('ok')],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _RefActionHost(
            key: key,
            provider: syncProvider,
            asyncProvider: asyncProvider,
            scope: scope,
          ),
        ),
      ),
    );

    expect(find.text('scope=ok s=1 a=1'), findsOneWidget);

    key.currentState!.invalidateSync();
    await tester.pumpAndSettle();
    expect(find.text('scope=ok s=2 a=1'), findsOneWidget);

    key.currentState!.refreshSync();
    await tester.pumpAndSettle();
    expect(find.text('scope=ok s=3 a=1'), findsOneWidget);

    await key.currentState!.refreshAsync();
    await tester.pumpAndSettle();
    expect(find.text('scope=ok s=3 a=2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('WidgetRef listenManual without fireImmediately matches listen', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final eventsListen = <String>[];
    final eventsManual = <String>[];
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ListenPersistent(
            provider: p,
            onListen: (prev, next) => eventsListen.add('$prev->$next'),
            onListenManual: (prev, next) => eventsManual.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();

    expect(eventsListen, ['0->1']);
    expect(eventsManual, ['0->1']);

    container.dispose();
  });

  testWidgets('Consumer listenManual persists after unmount while listen auto-cancels', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final eventsListen = <String>[];
    final eventsManual = <String>[];
    final listened = ValueNotifier<bool>(false);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              if (!listened.value) {
                listened.value = true;
                ref.listen<int>(
                  p,
                  (prev, next) => eventsListen.add('$prev->$next'),
                );
                ref.listenManual<int>(
                  p,
                  (prev, next) => eventsManual.add('$prev->$next'),
                );
              }
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();
    expect(eventsListen, ['0->1']);
    expect(eventsManual, ['0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    value = 2;
    container.invalidate(p);
    await tester.pump();
    expect(eventsListen, ['0->1']);
    expect(eventsManual, ['0->1', '1->2']);

    container.dispose();
  });

  testWidgets('ConsumerWidget listenManual persists after unmount', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final events = <String>[];
    final listened = ValueNotifier<bool>(false);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ManualListenConsumerWidget(
            provider: p,
            listened: listened,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    value = 2;
    container.invalidate(p);
    await tester.pump();
    expect(events, ['0->1', '1->2']);

    container.dispose();
  });

  testWidgets('ConsumerStatefulWidget listenManual persists after unmount', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final events = <String>[];
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ManualListenConsumerStateful(
            provider: p,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    value = 2;
    container.invalidate(p);
    await tester.pump();
    expect(events, ['0->1', '1->2']);

    container.dispose();
  });

  testWidgets(
      'ConsumerWidget listenManual stays on old container after swap', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final events = <String>[];
    final listened = ValueNotifier<bool>(false);
    final c1 = ProviderContainer();
    final c2 = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(
          home: _ManualListenConsumerWidget(
            provider: p,
            listened: listened,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    c1.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(
          home: _ManualListenConsumerWidget(
            provider: p,
            listened: listened,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );
    await tester.pump();

    value = 2;
    c2.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    value = 3;
    c1.invalidate(p);
    await tester.pump();
    expect(events, ['0->1', '1->3']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets(
      'ConsumerStatefulWidget listenManual stays on old container after swap', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final events = <String>[];
    final c1 = ProviderContainer();
    final c2 = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: c1,
        child: _TestApp(
          home: _ManualListenConsumerStateful(
            provider: p,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    c1.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    await tester.pumpWidget(
      ProviderScope(
        container: c2,
        child: _TestApp(
          home: _ManualListenConsumerStateful(
            provider: p,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );
    await tester.pump();

    value = 2;
    c2.invalidate(p);
    await tester.pump();
    expect(events, ['0->1']);

    value = 3;
    c1.invalidate(p);
    await tester.pump();
    expect(events, ['0->1', '1->3']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ProviderScope rebuilds subscriptions when container swaps', (
    tester,
  ) async {
    var disposed1 = 0;
    var disposed2 = 0;
    final p = Provider<int>((_) => 0, autoDispose: true);
    final override1 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed1++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final override2 = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed2++);
        return 2;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );

    final c1 = ProviderContainer(overrides: [p.overrideWith(override1)]);
    final c2 = ProviderContainer(overrides: [p.overrideWith(override2)]);
    final key = GlobalKey<_ContainerSwapHostState>();

    await tester.pumpWidget(
      _ContainerSwapHost(
        key: key,
        first: c1,
        second: c2,
        provider: p,
      ),
    );

    expect(find.text('v=1'), findsOneWidget);
    expect(disposed1, 0);
    expect(disposed2, 0);

    key.currentState!.swap();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));
    expect(find.text('v=2'), findsOneWidget);
    expect(disposed1, 1);
    expect(disposed2, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c1.dispose();
    c2.dispose();
  });

  testWidgets('ProviderScope keeps subscriptions with same container', (
    tester,
  ) async {
    var disposed = 0;
    final p = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed++);
        return 1;
      },
      autoDispose: true,
      autoDisposeDelay: const Duration(milliseconds: 1),
    );
    final container = ProviderContainer();
    final key = GlobalKey<_ContainerSameHostState>();

    await tester.pumpWidget(
      _ContainerSameHost(
        key: key,
        container: container,
        provider: p,
      ),
    );

    expect(find.text('v=1'), findsOneWidget);
    expect(disposed, 0);

    key.currentState!.toggle();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2));

    expect(find.text('v=1'), findsOneWidget);
    expect(disposed, 0);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets(
      'ConsumerStatefulWidget listenManual registers each subscription', (
    tester,
  ) async {
    var value = 0;
    final p = Provider<int>((_) => value);
    final events = <String>[];
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _ListenManualTwice(
            provider: p,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    value = 1;
    container.invalidate(p);
    await tester.pump();

    expect(events, ['0->1', '0->1']);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    container.dispose();
  });

  testWidgets('ConsumerWidget rebuilds on invalidate and disposes on unmount', (
    tester,
  ) async {
    var value = 0;
    var disposed = 0;
    var builds = 0;
    final p = Provider<int>(
      (ref) {
        ref.onDispose(() => disposed++);
        return value;
      },
      autoDispose: true,
      autoDisposeDelay: Duration.zero,
    );
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _CountingConsumerWidget(
            provider: p,
            onBuild: () => builds++,
          ),
        ),
      ),
    );

    expect(find.text('v=0'), findsOneWidget);
    expect(builds, 1);
    expect(disposed, 0);

    value = 1;
    container.invalidate(p);
    await tester.pump();
    await tester.pump();

    expect(find.text('v=1'), findsOneWidget);
    expect(builds, 2);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(disposed, 1);

    container.dispose();
  });

  testWidgets('Consumer coalesces rebuilds within a frame', (tester) async {
    var value = 0;
    var builds = 0;
    final p = Provider<int>((_) => value);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              builds++;
              return Text(
                'v=${ref.watch(p)}',
                textDirection: TextDirection.ltr,
              );
            },
          ),
        ),
      ),
    );

    expect(builds, 1);
    expect(find.text('v=0'), findsOneWidget);

    value = 1;
    container.invalidate(p);
    value = 2;
    container.invalidate(p);

    await tester.pump();
    await tester.pump();

    expect(builds, 2);
    expect(find.text('v=2'), findsOneWidget);

    container.dispose();
  });

  testWidgets('ConsumerWidget coalesces rebuilds within a frame', (
    tester,
  ) async {
    var value = 0;
    var builds = 0;
    final p = Provider<int>((_) => value);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _CountingConsumerWidget(
            provider: p,
            onBuild: () => builds++,
          ),
        ),
      ),
    );

    expect(builds, 1);
    expect(find.text('v=0'), findsOneWidget);

    value = 1;
    container.invalidate(p);
    value = 2;
    container.invalidate(p);

    await tester.pump();
    await tester.pump();

    expect(builds, 2);
    expect(find.text('v=2'), findsOneWidget);

    container.dispose();
  });

  testWidgets('ConsumerStatefulWidget coalesces rebuilds within a frame', (
    tester,
  ) async {
    var value = 0;
    var builds = 0;
    final p = Provider<int>((_) => value);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _CountingConsumerStatefulWidget(
            provider: p,
            onBuild: () => builds++,
          ),
        ),
      ),
    );

    expect(builds, 1);
    expect(find.text('v=0'), findsOneWidget);

    value = 1;
    container.invalidate(p);
    value = 2;
    container.invalidate(p);

    await tester.pump();
    await tester.pump();

    expect(builds, 2);
    expect(find.text('v=2'), findsOneWidget);

    container.dispose();
  });

  testWidgets('WidgetRef.invoke mutation updates UI', (tester) async {
    final provider = Provider<int>((_) => 0);
    final token = provider.mutation<int>(#set);
    final key = GlobalKey<_InvokeHostState>();

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _InvokeHost(
            key: key,
            provider: provider,
            token: token,
          ),
        ),
      ),
    );

    expect(find.text('v=0'), findsOneWidget);

    await key.currentState!.setTo(3);
    await tester.pumpAndSettle();

    expect(find.text('v=3'), findsOneWidget);
  });

  testWidgets('WidgetRef.invoke surfaces CancelledMutation', (tester) async {
    final provider = Provider<int>((_) => 0);
    final token = provider.mutation<int>(#cancel);
    final key = GlobalKey<_InvokeHostState>();

    await tester.pumpWidget(
      ProviderScope(
        child: _TestApp(
          home: _InvokeHost(
            key: key,
            provider: provider,
            token: token,
          ),
        ),
      ),
    );

    expect(find.text('v=0'), findsOneWidget);

    final f1 = key.currentState!.setAfter(
      const Duration(milliseconds: 30),
      1,
    );
    final f1Expectation = expectLater(
      f1,
      throwsA(isA<CancelledMutation>()),
    );
    await tester.pump(const Duration(milliseconds: 5));
    final f2 = key.currentState!.setAfter(
      const Duration(milliseconds: 5),
      2,
    );

    await tester.pump(const Duration(milliseconds: 40));
    await f1Expectation;
    await f2;
    await tester.pumpAndSettle();

    expect(find.text('v=2'), findsOneWidget);
  });

  testWidgets('Provider.select in 300-cell form rebuilds only the 1 changed cell widget', (
    tester,
  ) async {
    final cellsProvider = Provider<Map<int, String>>(
      (_) => {for (var i = 0; i < 300; i++) i: 'v$i'},
    );
    final editTok = cellsProvider.mutation<void>(#editCell);
    final cellBuilds = List<int>.filled(300, 0);
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              for (var i = 0; i < 300; i++)
                Consumer(
                  key: ValueKey<int>(i),
                  builder: (context, ref) {
                    cellBuilds[i]++;
                    final val = ref.watch(
                      cellsProvider.select((map) => map[i]),
                    );
                    return SizedBox(width: 1, height: 1, child: Text('$val'));
                  },
                ),
            ],
          ),
        ),
      ),
    );

    // Every cell built once initially
    expect(cellBuilds.every((c) => c == 1), isTrue);

    // Edit cell #42 only
    await container.invoke(
      cellsProvider.mutate(editTok, (ref) async {
        ref.state = {...ref.state, 42: 'updated-42'};
      }),
    );
    await tester.pump();
    await tester.pump();

    expect(cellBuilds[42], 2);
    for (var i = 0; i < 300; i++) {
      if (i != 42) {
        expect(cellBuilds[i], 1);
      }
    }
    expect(find.text('updated-42'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets(
    'Unconditional ref.listen inside build() does not duplicate across rebuilds, hot-swaps closures, and cleans up conditionally & on unmount',
    (tester) async {
      final counter = Provider<int>((_) => 0);
      final tok = counter.mutation<void>(#inc);
      final labelNotifier = ValueNotifier<String>('A');
      final listenEnabled = ValueNotifier<bool>(true);
      final recorded = <String>[];
      var builds = 0;
      final container = ProviderContainer();

      await tester.pumpWidget(
        ProviderScope(
          container: container,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ValueListenableBuilder<String>(
              valueListenable: labelNotifier,
              builder: (context, prefix, _) {
                return ValueListenableBuilder<bool>(
                  valueListenable: listenEnabled,
                  builder: (context, enabled, _) {
                    return Consumer(
                      builder: (context, ref) {
                        builds++;
                        if (enabled) {
                          // Unconditional inside `if (enabled)` — NO `if (!listened)` guard!
                          ref.listen<int>(
                            counter,
                            (prev, next) =>
                                recorded.add('$prefix:$prev->$next'),
                            fireImmediately: true,
                          );
                        }
                        final current = ref.watch(counter);
                        return Text('c=$current');
                      },
                    );
                  },
                );
              },
            ),
          ),
        ),
      );

      // fireImmediately fired once on initial build
      expect(builds, 1);
      expect(recorded, ['A:null->0']);

      // Rebuild widget by changing external prop `prefix` to 'B' -> no duplicate fireImmediately!
      labelNotifier.value = 'B';
      await tester.pump();
      expect(builds, 2);
      expect(recorded, ['A:null->0']);

      // Mutate counter -> fires ONCE with the hot-swapped 'B' closure!
      await container.invoke(counter.mutate(tok, (ref) async => ref.state = 1));
      await tester.pump();
      await tester.pump();
      expect(recorded, ['A:null->0', 'B:0->1']);

      // Mutate counter again after rebuild -> still fires ONCE!
      await container.invoke(counter.mutate(tok, (ref) async => ref.state = 2));
      await tester.pump();
      await tester.pump();
      expect(recorded, ['A:null->0', 'B:0->1', 'B:1->2']);

      // Disable conditional listener in build() -> listener unsubscribes automatically!
      listenEnabled.value = false;
      await tester.pump();
      await container.invoke(counter.mutate(tok, (ref) async => ref.state = 3));
      await tester.pump();
      await tester.pump();
      expect(recorded, ['A:null->0', 'B:0->1', 'B:1->2']);
      expect(find.text('c=3'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      container.dispose();
    },
  );

  testWidgets('Nested ProviderScope inherits parent container scopes/providers and localizes overrides', (
    tester,
  ) async {
    const appLocaleScope = Scope<String>.required('locale');
    final globalTitle = Provider<String>(
      (ref) => 'Locale=${ref.scope(appLocaleScope)}',
    );
    final itemIndex = Provider<int>((_) => throw UnimplementedError());
    final itemBadge = Provider<String>(
      (ref) => '${ref.watch(globalTitle)}#${ref.watch(itemIndex)}',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appLocaleScope.overrideWithValue('en')],
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              ProviderScope(
                overrides: [itemIndex.overrideWithValue(1)],
                child: Consumer(
                  builder: (context, ref) => Text(ref.watch(itemBadge)),
                ),
              ),
              ProviderScope(
                overrides: [
                  appLocaleScope.overrideWithValue('ar'),
                  itemIndex.overrideWithValue(2),
                ],
                child: Consumer(
                  builder: (context, ref) => Text(ref.watch(itemBadge)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Locale=en#1'), findsOneWidget);
    expect(find.text('Locale=ar#2'), findsOneWidget);
  });

  testWidgets('ConsumerState can safely use ref.read and ref.listen inside initState()', (
    tester,
  ) async {
    final counter = Provider<int>((_) => 10);
    final tok = counter.mutation<void>(#inc);
    final events = <String>[];
    int? initialRead;
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: _InitStateRefWidget(
            provider: counter,
            onInitRead: (v) => initialRead = v,
            onListen: (prev, next) => events.add('$prev->$next'),
          ),
        ),
      ),
    );

    expect(initialRead, 10);
    expect(find.text('init=10 cur=10'), findsOneWidget);

    await container.invoke(counter.mutate(tok, (ref) async => ref.state = 25));
    await tester.pump();
    await tester.pump();

    expect(events, ['10->25']);
    expect(find.text('init=10 cur=25'), findsOneWidget);

    // Unmount auto-cancels lifecycle ref.listen registered in initState
    await tester.pumpWidget(const SizedBox());
    await container.invoke(counter.mutate(tok, (ref) async => ref.state = 30));
    await tester.pump();
    expect(events, ['10->25']);

    container.dispose();
  });

  testWidgets('WidgetRef.watch(provider.select(...)) evaluates selector once per build and build() ref.listen supports multiple typed selects', (
    tester,
  ) async {
    final user = Provider<({String name, int age})>(
      (_) => (name: 'Alice', age: 30),
    );
    final tok = user.mutation<void>(#update);
    var selectorEvaluations = 0;
    var widgetBuilds = 0;
    final seenNames = <String>[];
    final seenAges = <int>[];
    final container = ProviderContainer();

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: Consumer(
            builder: (context, ref) {
              widgetBuilds++;
              ref.listen<String>(
                user.select((u) => u.name),
                (_, next) => seenNames.add(next),
              );
              ref.listen<int>(
                user.select((u) => u.age),
                (_, next) => seenAges.add(next),
              );
              final watchedName = ref.watch(
                user.select((u) {
                  selectorEvaluations++;
                  return u.name;
                }),
              );
              return Text('name=$watchedName');
            },
          ),
        ),
      ),
    );

    // Evaluated once on initial build (not twice)
    expect(widgetBuilds, 1);
    expect(selectorEvaluations, 1);
    expect(find.text('name=Alice'), findsOneWidget);

    // Update age only -> age listener fires, name watch evaluates new event once and skips widget rebuild
    await container.invoke(
      user.mutate(tok, (ref) async => ref.state = (name: 'Alice', age: 31)),
    );
    await tester.pump();
    await tester.pump();
    expect(seenAges, [31]);
    expect(seenNames, isEmpty);
    expect(widgetBuilds, 1);
    expect(selectorEvaluations, 2);

    // Update name -> name listener fires and widget rebuilds once
    await container.invoke(
      user.mutate(tok, (ref) async => ref.state = (name: 'Bob', age: 31)),
    );
    await tester.pump();
    await tester.pump();
    expect(seenNames, ['Bob']);
    expect(seenAges, [31]);
    expect(widgetBuilds, 2);
    expect(find.text('name=Bob'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('ConsumerStatefulWidget builds once on parent update and preserves didChangeDependencies ref.listen across setState', (tester) async {
    final container = ProviderContainer();
    final counter = Provider<int>((_) => 0);
    final tok = counter.mutation<void>(#inc);
    final listened = <int>[];
    var childBuilds = 0;
    late void Function(String) updateLabel;
    late _Round2StatefulChildState childState;

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: StatefulBuilder(
            builder: (context, setParentState) {
              return _ParentLabelHost(
                onReady: (setter) => updateLabel = setter,
                builder: (label) => _Round2StatefulChild(
                  label: label,
                  counter: counter,
                  onBuild: () => childBuilds++,
                  onListen: (_, next) => listened.add(next),
                  onStateReady: (s) => childState = s,
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(childBuilds, 1);
    expect(find.text('v1:0'), findsOneWidget);

    // Parent update triggers a single child rebuild (not double build)
    updateLabel('v2');
    await tester.pump();
    await tester.pump();
    expect(childBuilds, 2);
    expect(find.text('v2:0'), findsOneWidget);

    // Local setState rebuilds child without wiping didChangeDependencies ref.listen
    childState.bumpLocal();
    await tester.pump();
    expect(childBuilds, 3);
    expect(find.text('v2:1'), findsOneWidget);

    await container.invoke(
      counter.mutate(tok, (ref) async => ref.state = ref.watch(counter) + 10),
    );
    await tester.pump();
    expect(listened, [10]);

    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('build() ref.listen(provider.select(...)) delivers interleaved sync mutations across rebuild without duplicate or dropped events, and unmounted WidgetRef throws StateError', (tester) async {
    var backing = 0;
    final counter = Provider<int>((_) => backing);
    final container = ProviderContainer();
    final events = <(int?, int)>[];
    late void Function() rebuildParent;
    late WidgetRef capturedRef;
    var multiplier = 10;

    var triggerMidFrameMutations = false;

    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: _TestApp(
          home: StatefulBuilder(
            builder: (context, setParentState) {
              rebuildParent = () => setParentState(() {});
              if (triggerMidFrameMutations) {
                // Queue microtask #1 synchronously mid-frame right before Consumer builds!
                backing = 2;
                container.refresh(counter);
              }
              return Column(
                children: [
                  Consumer(
                    builder: (context, ref) {
                      capturedRef = ref;
                      final mult = multiplier;
                      ref.listen<int>(
                        counter.select((v) => v * mult),
                        (prev, next) => events.add((prev, next)),
                      );
                      return Text('m=$mult');
                    },
                  ),
                  Builder(
                    builder: (context) {
                      if (triggerMidFrameMutations) {
                        triggerMidFrameMutations = false;
                        // Queue microtask #2 synchronously after Consumer rebound its selector!
                        backing = 3;
                        container.refresh(counter);
                      }
                      return const SizedBox();
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    // Normal state update #1 (0 -> 1)
    backing = 1;
    container.refresh(counter);
    await tester.pump();
    expect(events, [(0, 10)]);

    // Mid-frame: queue event (1 -> 2), rebind selector to *100 in Consumer.build(), then queue event (2 -> 3)
    events.clear();
    multiplier = 100;
    triggerMidFrameMutations = true;
    rebuildParent();
    await tester.pump();

    // Event #1 projected with updated selector (100 -> 200), Event #2 (200 -> 300), zero duplicates or drops!
    expect(events, [(100, 200), (200, 300)]);

    // Unmount widget and verify stale WidgetRef throws StateError
    await tester.pumpWidget(const SizedBox());
    expect(() => capturedRef.watch(counter), throwsStateError);
    expect(
      () => capturedRef.listen<int>(counter, (_, _) {}),
      throwsStateError,
    );

    container.dispose();
  });
}

class _InitStateRefWidget extends ConsumerStatefulWidget {
  const _InitStateRefWidget({
    required this.provider,
    required this.onInitRead,
    required this.onListen,
  });

  final Provider<int> provider;
  final void Function(int value) onInitRead;
  final void Function(int? previous, int next) onListen;

  @override
  ConsumerState<_InitStateRefWidget> createState() =>
      _InitStateRefWidgetState();
}

class _InitStateRefWidgetState extends ConsumerState<_InitStateRefWidget> {
  late int _initial;

  @override
  void initState() {
    super.initState();
    _initial = ref.read(widget.provider);
    widget.onInitRead(_initial);
    ref.listen<int>(widget.provider, widget.onListen);
  }

  @override
  Widget build(BuildContext context) {
    final cur = ref.watch(widget.provider);
    return Text('init=$_initial cur=$cur');
  }
}

final class _AsyncHostCase {
  const _AsyncHostCase(this.name, this.build);
  final String name;
  final AsyncHostBuilder build;
}

class _AsyncTextConsumerWidget extends ConsumerWidget {
  const _AsyncTextConsumerWidget({
    required this.provider,
    required this.onBuild,
  });

  final AsyncProvider<int> provider;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onBuild();
    final value = ref.watch(provider);
    return Text(
      _describeAsync(value),
      textDirection: TextDirection.ltr,
    );
  }
}

class _AsyncTextConsumerStatefulWidget extends ConsumerStatefulWidget {
  const _AsyncTextConsumerStatefulWidget({
    required this.provider,
    required this.onBuild,
  });

  final AsyncProvider<int> provider;
  final VoidCallback onBuild;

  @override
  ConsumerState<_AsyncTextConsumerStatefulWidget> createState() =>
      _AsyncTextConsumerStatefulWidgetState();
}

class _AsyncTextConsumerStatefulWidgetState
    extends ConsumerState<_AsyncTextConsumerStatefulWidget> {
  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    final value = ref.watch(widget.provider);
    return Text(
      _describeAsync(value),
      textDirection: TextDirection.ltr,
    );
  }
}

class _ValueText extends ConsumerWidget {
  const _ValueText(this.provider);
  final Provider<int> provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Text('v=${ref.watch(provider)}', textDirection: TextDirection.ltr);
  }
}

class _ValueTextStateful extends ConsumerStatefulWidget {
  const _ValueTextStateful(this.provider);
  final Provider<int> provider;

  @override
  ConsumerState<_ValueTextStateful> createState() =>
      _ValueTextStatefulState();
}

class _ValueTextStatefulState extends ConsumerState<_ValueTextStateful> {
  @override
  Widget build(BuildContext context) {
    return Text(
      'v=${ref.watch(widget.provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ConditionalConsumerWidget extends ConsumerWidget {
  const _ConditionalConsumerWidget({
    required this.useA,
    required this.a,
    required this.b,
  });

  final bool useA;
  final Provider<int> a;
  final Provider<int> b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = useA ? ref.watch(a) : ref.watch(b);
    return Text('v=$value', textDirection: TextDirection.ltr);
  }
}

class _ConditionalConsumerStateful extends ConsumerStatefulWidget {
  const _ConditionalConsumerStateful({
    required this.useA,
    required this.a,
    required this.b,
  });

  final bool useA;
  final Provider<int> a;
  final Provider<int> b;

  @override
  ConsumerState<_ConditionalConsumerStateful> createState() =>
      _ConditionalConsumerState();
}

class _ConditionalConsumerState
    extends ConsumerState<_ConditionalConsumerStateful> {
  @override
  Widget build(BuildContext context) {
    final value = widget.useA ? ref.watch(widget.a) : ref.watch(widget.b);
    return Text('v=$value', textDirection: TextDirection.ltr);
  }
}

class _DidChangeReadWidget extends ConsumerStatefulWidget {
  const _DidChangeReadWidget({required this.provider});

  final Provider<int> provider;

  @override
  ConsumerState<_DidChangeReadWidget> createState() =>
      _DidChangeReadWidgetState();
}

class _DidChangeReadWidgetState
    extends ConsumerState<_DidChangeReadWidget> {
  int? _depsValue;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _depsValue ??= ref.read(widget.provider);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(widget.provider);
    return Text(
      'deps=$_depsValue current=$current',
      textDirection: TextDirection.ltr,
    );
  }
}

class _DidChangeDepsValueWidget extends ConsumerStatefulWidget {
  const _DidChangeDepsValueWidget({required this.provider});

  final Provider<int> provider;

  @override
  ConsumerState<_DidChangeDepsValueWidget> createState() =>
      _DidChangeDepsValueWidgetState();
}

class _DidChangeDepsValueWidgetState
    extends ConsumerState<_DidChangeDepsValueWidget> {
  int _depsValue = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _depsValue = ref.read(widget.provider);
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(widget.provider);
    return Text(
      'deps=$_depsValue current=$current',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ToggleWatchStateful extends ConsumerStatefulWidget {
  const _ToggleWatchStateful({
    super.key,
    required this.a,
    required this.b,
  });

  final Provider<int> a;
  final Provider<int> b;

  @override
  ConsumerState<_ToggleWatchStateful> createState() =>
      _ToggleWatchStatefulState();
}

class _ToggleWatchStatefulState
    extends ConsumerState<_ToggleWatchStateful> {
  bool _useA = true;

  void toggle() {
    setState(() {
      _useA = !_useA;
    });
  }

  @override
  Widget build(BuildContext context) {
    final value = _useA ? ref.watch(widget.a) : ref.watch(widget.b);
    return Text('v=$value', textDirection: TextDirection.ltr);
  }
}

class _ListenOnce extends ConsumerStatefulWidget {
  const _ListenOnce({
    required this.provider,
    required this.onListen,
    required this.onListenManual,
  });

  final Provider<int> provider;
  final void Function(int? previous, int next) onListen;
  final void Function(int? previous, int next) onListenManual;

  @override
  ConsumerState<_ListenOnce> createState() => _ListenOnceState();
}

class _ListenOnceState extends ConsumerState<_ListenOnce> {
  bool _listened = false;

  @override
  Widget build(BuildContext context) {
    if (!_listened) {
      _listened = true;
      ref.listen<int>(
        widget.provider,
        widget.onListen,
        fireImmediately: true,
      );
      ref.listenManual<int>(
        widget.provider,
        widget.onListenManual,
        fireImmediately: true,
      );
    }
    final value = ref.watch(widget.provider);
    return Text('v=$value', textDirection: TextDirection.ltr);
  }
}

class _ListenPersistent extends ConsumerStatefulWidget {
  const _ListenPersistent({
    required this.provider,
    required this.onListen,
    required this.onListenManual,
  });

  final Provider<int> provider;
  final void Function(int? previous, int next) onListen;
  final void Function(int? previous, int next) onListenManual;

  @override
  ConsumerState<_ListenPersistent> createState() => _ListenPersistentState();
}

class _ListenPersistentState extends ConsumerState<_ListenPersistent> {
  bool _listened = false;

  @override
  Widget build(BuildContext context) {
    if (!_listened) {
      _listened = true;
      ref.listen<int>(widget.provider, widget.onListen);
      ref.listenManual<int>(widget.provider, widget.onListenManual);
    }
    return const SizedBox();
  }
}

class _ListenInConsumerWidget extends ConsumerWidget {
  const _ListenInConsumerWidget({
    required this.provider,
    required this.listened,
    required this.onBuild,
    required this.onListen,
  });

  final Provider<int> provider;
  final ValueNotifier<bool> listened;
  final void Function() onBuild;
  final void Function(int? previous, int next) onListen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onBuild();
    if (!listened.value) {
      listened.value = true;
      ref.listen<int>(
        provider,
        onListen,
        fireImmediately: true,
      );
    }
    return Text(
      'v=${ref.watch(provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ListenManualInConsumerWidget extends ConsumerWidget {
  const _ListenManualInConsumerWidget({
    required this.provider,
    required this.listened,
    required this.onListen,
  });

  final Provider<int> provider;
  final ValueNotifier<bool> listened;
  final void Function(int? previous, int next) onListen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!listened.value) {
      listened.value = true;
      ref.listenManual<int>(
        provider,
        onListen,
        fireImmediately: true,
      );
    }
    return Text(
      'v=${ref.watch(provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ListenInConsumerStateful extends ConsumerStatefulWidget {
  const _ListenInConsumerStateful({
    required this.provider,
    required this.listened,
    required this.onBuild,
    required this.onListen,
  });

  final Provider<int> provider;
  final ValueNotifier<bool> listened;
  final void Function() onBuild;
  final void Function(int? previous, int next) onListen;

  @override
  ConsumerState<_ListenInConsumerStateful> createState() =>
      _ListenInConsumerStatefulState();
}

class _ListenInConsumerStatefulState
    extends ConsumerState<_ListenInConsumerStateful> {
  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    if (!widget.listened.value) {
      widget.listened.value = true;
      ref.listen<int>(
        widget.provider,
        widget.onListen,
        fireImmediately: true,
      );
    }
    return Text(
      'v=${ref.watch(widget.provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ListenManualInConsumerStateful extends ConsumerStatefulWidget {
  const _ListenManualInConsumerStateful({
    required this.provider,
    required this.onListen,
  });

  final Provider<int> provider;
  final void Function(int? previous, int next) onListen;

  @override
  ConsumerState<_ListenManualInConsumerStateful> createState() =>
      _ListenManualInConsumerStatefulState();
}

class _ListenManualInConsumerStatefulState
    extends ConsumerState<_ListenManualInConsumerStateful> {
  bool _listened = false;

  @override
  Widget build(BuildContext context) {
    if (!_listened) {
      _listened = true;
      ref.listenManual<int>(
        widget.provider,
        widget.onListen,
        fireImmediately: true,
      );
    }
    return Text(
      'v=${ref.watch(widget.provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ListenManualTwice extends ConsumerStatefulWidget {
  const _ListenManualTwice({
    required this.provider,
    required this.onListen,
  });

  final Provider<int> provider;
  final void Function(int? previous, int next) onListen;

  @override
  ConsumerState<_ListenManualTwice> createState() => _ListenManualTwiceState();
}

class _ListenManualTwiceState extends ConsumerState<_ListenManualTwice> {
  bool _listened = false;

  @override
  Widget build(BuildContext context) {
    if (!_listened) {
      _listened = true;
      ref.listenManual<int>(
        widget.provider,
        widget.onListen,
      );
      ref.listenManual<int>(
        widget.provider,
        widget.onListen,
      );
    }
    return Text(
      'v=${ref.watch(widget.provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _ManualListenConsumerWidget extends ConsumerWidget {
  const _ManualListenConsumerWidget({
    required this.provider,
    required this.listened,
    required this.onListen,
  });

  final Provider<int> provider;
  final ValueNotifier<bool> listened;
  final void Function(int? previous, int next) onListen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!listened.value) {
      listened.value = true;
      ref.listenManual<int>(provider, onListen);
    }
    return const SizedBox();
  }
}

class _ManualListenConsumerStateful extends ConsumerStatefulWidget {
  const _ManualListenConsumerStateful({
    required this.provider,
    required this.onListen,
  });

  final Provider<int> provider;
  final void Function(int? previous, int next) onListen;

  @override
  ConsumerState<_ManualListenConsumerStateful> createState() =>
      _ManualListenConsumerStatefulState();
}

class _ManualListenConsumerStatefulState
    extends ConsumerState<_ManualListenConsumerStateful> {
  bool _listened = false;

  @override
  Widget build(BuildContext context) {
    if (!_listened) {
      _listened = true;
      ref.listenManual<int>(widget.provider, widget.onListen);
    }
    return const SizedBox();
  }
}

class _ContainerSwapHost extends StatefulWidget {
  const _ContainerSwapHost({
    super.key,
    required this.first,
    required this.second,
    required this.provider,
  });

  final ProviderContainer first;
  final ProviderContainer second;
  final Provider<int> provider;

  @override
  State<_ContainerSwapHost> createState() => _ContainerSwapHostState();
}

class _ContainerSwapHostState extends State<_ContainerSwapHost> {
  bool _useFirst = true;

  void swap() {
    setState(() {
      _useFirst = !_useFirst;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      container: _useFirst ? widget.first : widget.second,
      child: _TestApp(home: _ValueText(widget.provider)),
    );
  }
}

class _ContainerSameHost extends StatefulWidget {
  const _ContainerSameHost({
    super.key,
    required this.container,
    required this.provider,
  });

  final ProviderContainer container;
  final Provider<int> provider;

  @override
  State<_ContainerSameHost> createState() => _ContainerSameHostState();
}

class _ContainerSameHostState extends State<_ContainerSameHost> {
  bool _useAlt = false;

  void toggle() {
    setState(() {
      _useAlt = !_useAlt;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      container: widget.container,
      child: _TestApp(
        home: _useAlt ? _ValueText(widget.provider) : _ValueText(widget.provider),
      ),
    );
  }
}

class _CountingConsumerWidget extends ConsumerWidget {
  const _CountingConsumerWidget({
    required this.provider,
    required this.onBuild,
  });

  final Provider<int> provider;
  final void Function() onBuild;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    onBuild();
    return Text(
      'v=${ref.watch(provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _CountingConsumerStatefulWidget extends ConsumerStatefulWidget {
  const _CountingConsumerStatefulWidget({
    required this.provider,
    required this.onBuild,
  });

  final Provider<int> provider;
  final void Function() onBuild;

  @override
  ConsumerState<_CountingConsumerStatefulWidget> createState() =>
      _CountingConsumerStatefulWidgetState();
}

class _CountingConsumerStatefulWidgetState
    extends ConsumerState<_CountingConsumerStatefulWidget> {
  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text(
      'v=${ref.watch(widget.provider)}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _InvokeHost extends ConsumerStatefulWidget {
  const _InvokeHost({
    super.key,
    required this.provider,
    required this.token,
  });

  final Provider<int> provider;
  final MutationToken<int> token;

  @override
  ConsumerState<_InvokeHost> createState() => _InvokeHostState();
}

class _InvokeHostState extends ConsumerState<_InvokeHost> {
  Future<int> setTo(int value) => ref.invoke(
        widget.provider.mutate(
          widget.token,
          (ref) async {
            ref.state = value;
            return value;
          },
        ),
      );

  Future<int> setAfter(Duration delay, int value) => ref.invoke(
        widget.provider.mutate(
          widget.token,
          (ref) async {
            await Future<void>.delayed(delay);
            ref.state = value;
            return value;
          },
          concurrency: Concurrency.restart,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(widget.provider);
    return Text('v=$value', textDirection: TextDirection.ltr);
  }
}

class _DepsCounter extends StatefulWidget {
  const _DepsCounter({required this.onDeps, required this.onBuild});

  final VoidCallback onDeps;
  final VoidCallback onBuild;

  @override
  State<_DepsCounter> createState() => _DepsCounterState();
}

class _DepsCounterState extends State<_DepsCounter> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ProviderScope.of(context);
    widget.onDeps();
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return const SizedBox();
  }
}

class _ScopeDepsWidget extends StatefulWidget {
  const _ScopeDepsWidget();

  @override
  State<_ScopeDepsWidget> createState() => _ScopeDepsWidgetState();
}

class _ScopeDepsWidgetState extends State<_ScopeDepsWidget> {
  bool _ok = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ProviderScope.of(context);
    _ok = true;
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      _ok ? 'scope=ok' : 'scope=ng',
      textDirection: TextDirection.ltr,
    );
  }
}

class _RefActionHost extends ConsumerStatefulWidget {
  const _RefActionHost({
    super.key,
    required this.provider,
    required this.asyncProvider,
    required this.scope,
  });

  final Provider<int> provider;
  final AsyncProvider<int> asyncProvider;
  final Scope<String> scope;

  @override
  ConsumerState<_RefActionHost> createState() => _RefActionHostState();
}

class _RefActionHostState extends ConsumerState<_RefActionHost> {
  void invalidateSync() => ref.invalidate(widget.provider);

  int refreshSync() => ref.refresh(widget.provider);

  Future<int> refreshAsync() => ref.refreshValue(widget.asyncProvider);

  int readSync() => ref.read(widget.provider);

  AsyncValue<int> readAsync() => ref.read(widget.asyncProvider);

  @override
  Widget build(BuildContext context) {
    final syncValue = ref.watch(widget.provider);
    final asyncValue = ref.watch(widget.asyncProvider);
    final scopeValue = ref.scope(widget.scope);
    return Text(
      'scope=$scopeValue s=$syncValue a=${asyncValue.valueOrNull}',
      textDirection: TextDirection.ltr,
    );
  }
}

class _WidgetObserver extends ProviderObserver {
  final List<Object?> adds = [];
  int disposeCount = 0;

  @override
  void didAddProvider(ProviderObserverContext context, Object? value) {
    adds.add(value);
  }

  @override
  void didDisposeProvider(ProviderObserverContext context) {
    disposeCount++;
  }
}

class _WidgetUpdateObserver extends ProviderObserver {
  final List<Object?> adds = [];
  final List<String> updates = [];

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
}

class _ParentLabelHost extends StatefulWidget {
  const _ParentLabelHost({
    required this.onReady,
    required this.builder,
  });

  final void Function(void Function(String) setter) onReady;
  final Widget Function(String label) builder;

  @override
  State<_ParentLabelHost> createState() => _ParentLabelHostState();
}

class _ParentLabelHostState extends State<_ParentLabelHost> {
  String _label = 'v1';

  @override
  void initState() {
    super.initState();
    widget.onReady((next) {
      setState(() {
        _label = next;
      });
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_label);
}

class _Round2StatefulChild extends ConsumerStatefulWidget {
  const _Round2StatefulChild({
    required this.label,
    required this.counter,
    required this.onBuild,
    required this.onListen,
    required this.onStateReady,
  });

  final String label;
  final Provider<int> counter;
  final VoidCallback onBuild;
  final void Function(int? previous, int next) onListen;
  final void Function(_Round2StatefulChildState state) onStateReady;

  @override
  ConsumerState<_Round2StatefulChild> createState() =>
      _Round2StatefulChildState();
}

class _Round2StatefulChildState extends ConsumerState<_Round2StatefulChild> {
  int _local = 0;
  ProviderSubscription<int>? _depsSub;

  @override
  void initState() {
    super.initState();
    widget.onStateReady(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _depsSub?.close();
    _depsSub = ref.listen<int>(widget.counter, widget.onListen);
  }

  void bumpLocal() {
    setState(() {
      _local++;
    });
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild();
    return Text('${widget.label}:$_local');
  }
}

class _TestApp extends StatelessWidget {
  const _TestApp({required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: home,
    );
  }
}
