import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:miniriverpod/miniriverpod.dart';

void main() {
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
        child: MaterialApp(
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
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    // autoDisposeDelay 経過 → 破棄
    await tester.pump(const Duration(milliseconds: 25));
    expect(disposed, 1);

    // 3) 再度マウントで再build
    await tester.pumpWidget(
      ProviderScope(
        container: container,
        child: MaterialApp(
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
        child: MaterialApp(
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
}
