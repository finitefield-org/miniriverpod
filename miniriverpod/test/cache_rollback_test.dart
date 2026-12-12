import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miniriverpod/miniriverpod_core.dart';

void main() {
  late ProviderContainer parent;
  late Ref<int> parentRef;
  final owner = Provider<int>((ref) {
    parentRef = ref;
    return 0;
  });
  setUp(() {
    parent = ProviderContainer();
    addTearDown(parent.dispose);
    parent.read(owner);
    parentRef.cacheSet('key', 'original');
  });

  test('child localization preserves a newer parent cache write', () async {
    const scope = Scope<String>.required('child');
    final child = ProviderContainer(
      parent: parent,
      overrides: [scope.overrideWithValue('local')],
    );
    addTearDown(child.dispose);
    final gate = Completer<void>();
    final source = AsyncProvider<String>((ref) async {
      ref.cacheSet('key', 'temporary');
      await gate.future;
      return ref.scope(scope);
    });
    final value = child.read(source.future);
    parentRef.cacheSet('key', 'newer');
    gate.complete();
    expect(await value, 'local');
    expect(parentRef.cache<String>('key'), 'newer');
  });

  test(
    'cancelling a child call preserves an identical later parent write',
    () async {
      final child = ProviderContainer(parent: parent);
      addTearDown(child.dispose);
      final gate = Completer<void>();
      final call = child.invoke(
        owner.run((ref) async {
          ref.cacheSet('key', 'shared');
          await gate.future;
        }),
      );
      parentRef.cacheSet('key', 'shared');
      child.reset();
      gate.complete();
      await expectLater(call, throwsA(isA<CancelledMutation>()));
      expect(parentRef.cache<String>('key'), 'shared');
    },
  );

  test(
    'overlapping child rollbacks never resurrect a cancelled write',
    () async {
      final a = ProviderContainer(parent: parent);
      final b = ProviderContainer(parent: parent);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      final gate = Completer<void>();
      Future<void> start(ProviderContainer child, String value) => child.invoke(
        owner.run((ref) async {
          ref.cacheSet('key', value);
          await gate.future;
        }),
      );

      final first = start(a, 'first');
      final second = start(b, 'second');
      expect(parentRef.cache<String>('key'), 'second');
      a.reset();
      expect(parentRef.cache<String>('key'), 'second');
      b.reset();
      expect(parentRef.cache<String>('key'), 'original');
      gate.complete();
      await Future.wait([
        expectLater(first, throwsA(isA<CancelledMutation>())),
        expectLater(second, throwsA(isA<CancelledMutation>())),
      ]);
    },
  );
}
