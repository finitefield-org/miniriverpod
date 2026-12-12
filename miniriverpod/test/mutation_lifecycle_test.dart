import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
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
