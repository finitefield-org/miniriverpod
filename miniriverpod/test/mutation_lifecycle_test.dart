import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  test('restart closes a stream after its mutation moved to a child', () async {
    const scope = Scope<int>.required('child');
    final parent = ProviderContainer();
    addTearDown(parent.dispose);
    final child = ProviderContainer(
      parent: parent,
      overrides: [scope.overrideWithValue(2)],
    );
    addTearDown(child.dispose);
    final owner = AsyncProvider<int>((_) => 0);
    final token = owner.mutation<void>();
    final gate = Completer<void>();
    final stream = StreamController<int>();
    final first = child.invoke(
      owner.mutate(token, (ref) async {
        ref.emit(stream.stream);
        ref.state = AsyncData(ref.scope(scope));
        await gate.future;
      }, concurrency: Concurrency.queue),
    );
    expect(child.read(owner), const AsyncData(2));
    expect(parent.read(owner), const AsyncData(0));
    expect(stream.hasListener, isTrue);
    await child.invoke(
      owner.mutate(token, (ref) async {
        ref.state = const AsyncData(3);
      }, concurrency: Concurrency.restart),
    );
    expect(stream.hasListener, isFalse);
    await stream.close();
    gate.complete();
    await expectLater(first, throwsA(isA<CancelledMutation>()));
    expect(child.read(owner), const AsyncData(3));
    expect(parent.read(owner), const AsyncData(0));
  });

  test(
    'restart detaches pending stream and releases the superseded run',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      var disposed = 0;
      final owner = AsyncProvider<int>((ref) {
        ref.onDispose(() => disposed++);
        return 0;
      }, autoDispose: true);
      final token = owner.mutation<void>();
      final sub = container.listen(owner, (_, _) {});
      final stream = StreamController<int>();
      final gate = Completer<void>();
      var cleanups = 0;
      final first = container.invoke(
        owner.mutate(token, (ref) {
          ref.onDispose(() => cleanups++);
          ref.emit(stream.stream);
          return gate.future;
        }, concurrency: Concurrency.restart),
      );
      expect(stream.hasListener, isTrue);
      await container.invoke(
        owner.mutate(token, (ref) async {
          ref.state = const AsyncData(42);
        }, concurrency: Concurrency.restart),
      );
      stream.add(99);
      await stream.close();
      expect(sub.read(), const AsyncData(42));
      expect(cleanups, 1);
      sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(disposed, 1);
      gate.complete();
      await expectLater(first, throwsA(isA<CancelledMutation>()));
      expect(cleanups, 1);
    },
  );

  test('a stream from a successfully completed run remains usable', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final owner = AsyncProvider<int>((_) => 0);
    final token = owner.mutation<void>();
    final stream = StreamController<int>();
    await container.invoke(
      owner.mutate(token, (ref) async {
        ref.emit(stream.stream);
      }, concurrency: Concurrency.restart),
    );
    stream.add(7);
    await stream.close();
    expect(container.read(owner), const AsyncData(7));
  });

  for (final policy in [Concurrency.restart, Concurrency.dropLatest]) {
    test('queue drains in order after $policy releases the token', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final owner = Provider<int>((_) => 0);
      final token = owner.mutation<int>();
      final gate = Completer<int>();
      final started = <int>[];
      final first = container.invoke(
        owner.mutate(token, (_) => gate.future, concurrency: policy),
      );
      Future<int> enqueue(int value) => container.invoke(
        owner.mutate(token, (_) async {
          started.add(value);
          return value;
        }, concurrency: Concurrency.queue),
      );

      final second = enqueue(2);
      final third = enqueue(3);
      expect(started, isEmpty);
      if (policy == Concurrency.restart) {
        gate.complete(1);
        expect(await first, 1);
      } else {
        gate.completeError(StateError('failed'));
        await expectLater(first, throwsStateError);
      }
      await Future<void>.delayed(Duration.zero);
      expect(started, [2, 3]);
      expect(await second, 2);
      expect(await third, 3);
    });
  }

  test(
    'a superseded run cannot invoke another provider or refresh it',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final owner = Provider<int>((_) => 0);
      final token = owner.mutation<void>();
      final gate = Completer<void>();
      var builds = 0;
      final target = Provider<int>((_) => ++builds);
      final asyncTarget = AsyncProvider<int>((_) => ++builds);
      late Ref<int> oldRef;
      final first = container.invoke(
        owner.mutate(token, (ref) {
          oldRef = ref;
          return gate.future;
        }, concurrency: Concurrency.restart),
      );
      await container.invoke(
        owner.mutate(token, (_) async {}, concurrency: Concurrency.restart),
      );
      final cancelled = throwsA(isA<CancelledMutation>());
      expect(() => oldRef.invalidate(target), cancelled);
      expect(() => oldRef.refresh(target), cancelled);
      expect(() => oldRef.refreshValue(asyncTarget), cancelled);
      expect(
        () => oldRef.invoke(target.run((ref) async => ref.state = 42)),
        cancelled,
      );
      expect(builds, 0);
      gate.complete();
      await expectLater(first, cancelled);
      expect(container.read(token), isA<SuccessMutationState<void>>());
    },
  );

  test('reset blocks nested writes from an earlier local call', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final owner = Provider<int>((_) => 0);
    final target = Provider<int>((_) => 1);
    final gate = Completer<void>();
    final oldCall = container.invoke(
      owner.run((ref) async {
        await gate.future;
        await ref.invoke(target.run((other) async => other.state = 42));
      }),
    );
    container.reset();
    gate.complete();
    await expectLater(oldCall, throwsA(isA<CancelledMutation>()));
    expect(container.read(target), 1);
  });

  for (final policy in [Concurrency.concurrent, Concurrency.queue]) {
    test(
      'a dropped inner call does not strand a $policy caller in Pending',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final owner = Provider<int>((_) => 0);
        final inner = owner.mutation<int>(#inner);
        final outer = owner.mutation<int>(#outer);
        final gate = Completer<int>();
        final busy = owner.mutate(
          inner,
          (_) => gate.future,
          concurrency: Concurrency.dropLatest,
        );
        final running = container.invoke(busy);
        final nested = owner.mutate(
          outer,
          (ref) => ref.invoke(busy),
          concurrency: policy,
        );

        await expectLater(
          container.invoke(nested),
          throwsA(isA<DroppedMutation>()),
        );
        expect(container.read(inner), isA<PendingMutationState<int>>());
        expect(container.read(outer), isA<ErrorMutationState<int>>());
        gate.complete(1);
        expect(await running, 1);
      },
    );
  }
}
