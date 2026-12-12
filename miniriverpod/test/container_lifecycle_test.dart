import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  test(
    'reset discards buffered updates for local and delegated listeners',
    () async {
      final observer = _Updates();
      final container = ProviderContainer(observers: [observer]);
      addTearDown(container.dispose);
      final child = ProviderContainer(parent: container);
      addTearDown(child.dispose);
      var value = 'initial';
      final source = Provider<String>((_) => value);
      final local = <String>[];
      final delegated = <String>[];
      container.listen(source, (_, next) => local.add(next));
      child.listen(source.select((s) => s), (_, next) => delegated.add(next));

      value = 'first session';
      container.refresh(source);
      value = 'second session';
      container.reset();
      value = 'third session';
      container.reset();
      value = 'new update';
      container.refresh(source);
      await Future<void>.delayed(Duration.zero);

      expect(local, ['third session', 'new update']);
      expect(delegated, local);
      expect(observer.values, local);
    },
  );

  test(
    'an equal reset result still reaches listeners with an older snapshot',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      var value = 0;
      final source = Provider<int>((_) => value);
      final seen = <int>[];
      container.listen(source, (_, next) => seen.add(next));
      value = 1;
      container.refresh(source);
      value = 2;
      container.refresh(source);
      container.reset();
      await Future<void>.delayed(Duration.zero);
      expect(seen, [2]);
      container.reset();
      await Future<void>.delayed(Duration.zero);
      expect(seen, [2]);
    },
  );

  test(
    'a failed reset does not deliver a queued previous-session value',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      String? value = 'original';
      final source = Provider<String>(
        (_) => value ?? (throw StateError('sign in')),
      );
      final seen = <String>[];
      container.listen(source, (_, next) => seen.add(next));
      value = 'private';
      container.refresh(source);
      value = null;
      expect(container.reset, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      value = 'recovered';
      expect(container.read(source), value);
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['recovered']);
    },
  );

  test(
    'a reset from an observer supersedes the update being delivered',
    () async {
      final observer = _Updates();
      final container = ProviderContainer(observers: [observer]);
      addTearDown(container.dispose);
      var value = 0;
      final source = Provider<int>((_) => value);
      final seen = <(int?, int)>[];
      container.listen(source, (prev, next) => seen.add((prev, next)));
      observer.onUpdate = () {
        observer.onUpdate = null;
        value = 2;
        container.reset();
      };
      value = 1;
      container.refresh(source);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [(0, 2)]);
    },
  );

  test('dispose prevents buffered listener and observer callbacks', () async {
    final observer = _Updates();
    final container = ProviderContainer(observers: [observer]);
    var counter = 0;
    final source = Provider<int>((_) => ++counter);
    final seen = <int>[];
    final sub = container.listen(source, (_, next) => seen.add(next));
    container.refresh(source);
    container.dispose();
    expect(sub.closed, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(seen, isEmpty);
    expect(observer.values, isEmpty);
  });
}

class _Updates extends ProviderObserver {
  final values = <Object?>[];
  void Function()? onUpdate;

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    values.add(newValue);
    onUpdate?.call();
  }
}
