import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  test('a failed synchronous select read never caches the previous value', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var source = 1;
    final provider = Provider<int>((_) => source);
    final sub = container.listen(
      provider.select((n) => n * 2).select((n) {
        if (n < 0) throw StateError('negative');
        return n;
      }),
      (_, _) {},
    );
    addTearDown(sub.close);
    expect(sub.read(), 2);
    source = -1;
    container.refresh(provider);
    expect(sub.read, throwsStateError);
    expect(sub.read, throwsStateError);
    source = 3;
    container.refresh(provider);
    expect(sub.read(), 6);
    sub.close();
  });

  test('fireImmediately and read use one initial projection', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = Provider<int>((_) => 10);
    var evaluations = 0;
    final values = <int>[];
    final sub = container.listen(
      provider.select((n) {
        evaluations++;
        return n * 2;
      }),
      (_, next) => values.add(next),
      fireImmediately: true,
    );
    expect(values, [20]);
    expect(sub.read(), 20);
    expect(evaluations, 1);
  });

  test(
    'a notification for the same source object invalidates the select cache',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = _MutableListProvider();
      final events = <int>[];
      final sub = container.listen(
        provider.select((items) => items.length),
        (_, next) => events.add(next),
      );
      expect(sub.read(), 0);
      provider.items.add(1);
      container.refresh(provider);
      expect(sub.read(), 1);
      expect(events, isEmpty);
      await Future<void>.delayed(Duration.zero);
      expect(events, [1]);
    },
  );

  test('future subscription reads see a same-turn invalidation', () async {
    final parent = ProviderContainer();
    addTearDown(parent.dispose);
    final child = ProviderContainer(parent: parent);
    addTearDown(child.dispose);
    final gate = Completer<int>();
    var initial = true;
    final provider = AsyncProvider<int>((_) => initial ? 1 : gate.future);
    final sub = child.listen(provider.future, (_, _) {});
    final selected = child.listen(provider.future.select((f) => f), (_, _) {});
    final previous = sub.read();
    initial = false;
    parent.invalidate(provider);
    final pending = sub.read();
    expect(pending, isNot(same(previous)));
    expect(selected.read(), same(pending));
    expect(parent.read(provider.future), same(pending));
    gate.complete(2);
    expect(await previous, 1);
    expect(await pending, 2);
  });
}

class _MutableListProvider extends Provider<List<int>> {
  _MutableListProvider() : super.args(null);
  final items = <int>[];

  @override
  List<int> build(Ref<List<int>> ref) => items;

  @override
  bool updateShouldNotify(List<int> previous, List<int> next) => true;
}
