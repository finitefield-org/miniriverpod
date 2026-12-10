# miniriverpod — Usage Guide

> **miniriverpod** は、Riverpod の体験を簡潔に再設計した軽量実装です。  
> “オプションが多すぎる / codegen が必要” といった不満を避けつつ、**1ファイルで完結**するコアと、**Flutter 用の薄いバインディング**で構成されています。
> **開発元**: [Finite Field, K.K.](https://finitefield.org)

- **非コード生成**：family/ミューテーション/並行実行制御までコード生成不要  
- **API の簡素化**：`ref.invoke(provider.method())` で更新、`Scope` による簡易 DI  
- **Future/Stream 統合**：`AsyncProvider` ひとつで `Future` と `Stream` を扱い、再購読/破棄も厳密管理  
- **autoDispose**：未購読時に自動破棄（遅延可）  
- **並行実行制御**：`concurrent / queue / restart / dropLatest` を標準でサポート  
- **部分購読 `select`・ネスト `ProviderScope` 対応**：`provider.select(...)`、`build()` 直呼び出し安全な `ref.listen(...)`、親子 `ProviderContainer` 継承、`container.reset()` を標準サポート

---

## 目次

- [miniriverpod — Usage Guide](#miniriverpod--usage-guide)
  - [目次](#目次)
  - [最初の一歩](#最初の一歩)
  - [Provider（同期）](#provider同期)
  - [AsyncProvider（非同期/Future/Stream）](#asyncprovider非同期futurestream)
    - [Future を返す](#future-を返す)
    - [Stream を扱う（`ref.emit(stream)`）](#stream-を扱うrefemitstream)
    - [`future` セレクタ](#future-セレクタ)
  - [状態更新（ミューテーション）と並行制御](#状態更新ミューテーションと並行制御)
    - [基本：`mutation` + `mutate` + `ref.invoke`](#基本mutation--mutate--refinvoke)
    - [並行制御（Concurrency）](#並行制御concurrency)
  - [invalidate / refresh](#invalidate--refresh)
  - [family（引数付き）= サブクラス + `args`](#family引数付き-サブクラス--args)
    - [family 相当の override（テスト/DI）](#family-相当の-overrideテストdi)
  - [Scope（DI/fallback）](#scopedifallback)
  - [autoDispose / ライフサイクル](#autodispose--ライフサイクル)
  - [Flutter 側 API](#flutter-側-api)
    - [ProviderScope](#providerscope)
    - [Consumer（Builder 版）](#consumerbuilder-版)
    - [ConsumerWidget（Riverpod 互換）](#consumerwidgetriverpod-互換)
    - [ConsumerStatefulWidget / ConsumerState（Riverpod 互換）](#consumerstatefulwidget--consumerstateriverpod-互換)
  - [テストの書き方](#テストの書き方)
    - [純 Dart](#純-dart)
      - [family 相当の override](#family-相当の-override)
    - [Flutter ウィジェット](#flutter-ウィジェット)
  - [移行ノート（Riverpod から）](#移行ノートriverpod-から)
  - [トラブルシュート](#トラブルシュート)
    - [「build 中の setState」例外](#build-中の-setstate例外)
    - [Mutation の例外](#mutation-の例外)
    - [ProviderObserver の通知範囲](#providerobserver-の通知範囲)
    - [Stream の厳密破棄](#stream-の厳密破棄)
    - [autoDispose のハマりどころ](#autodispose-のハマりどころ)
  - [小さなサンプル（総合）](#小さなサンプル総合)
  - [付録：主要 API 一覧](#付録主要-api-一覧)
    - [コア](#コア)
    - [Flutter](#flutter)

---

## 最初の一歩

```dart
// 1) ProviderScope でアプリを包む
void main() {
  runApp(
    const ProviderScope(
      child: MyApp(),
    ),
  );
}

// 2) Provider を定義
final counterProvider = Provider<int>((ref) => 0);

// 3) UI から watch
class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(counterProvider);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('$count')),
    );
  }
}
```

* `Provider((ref) => ...)`（同期）
* `AsyncProvider<T>((ref) async => ...)`（非同期）
* UI からは `WidgetRef.watch(provider)` で購読します。

---

## Provider（同期）

```dart
/// 同期値を提供
final configProvider = Provider<Config>((ref) {
  return Config(apiBaseUrl: 'https://example.com');
});

/// 更新したい場合は Provider のメソッドで（後述の「ミューテーション」を参照）
```

* `Provider` のコンストラクタは **第一引数に builder 関数**を取ります。
* `Provider.args()` を使うと **サブクラス化**してメソッドを持てます（後述）。

---

## AsyncProvider（非同期/Future/Stream）

### Future を返す

```dart
final currentUser = AsyncProvider<User>((ref) async {
  final api = ref.watch(apiProvider);
  final u = await api.me();
  return u;
});

// UI 側
class Header extends ConsumerWidget {
  const Header({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final av = ref.watch(currentUser); // AsyncValue<User>
    return switch (av) {
      AsyncLoading() => const Text('Loading...'),
      AsyncError(:final error) => Text('Error: $error'),
      AsyncData(:final value) => Text('Hello, ${value.name}'),
    };
  }
}
```

### Stream を扱う（`ref.emit(stream)`）

```dart
final liveUser = AsyncProvider<User>((ref) {
  final api = ref.watch(apiProvider);
  final stream = api.userStream();

  // 購読（build の度に 前回購読は厳密に cancel されます）
  ref.emit(stream);

  // 初期表示用の同期値（任意）
  return const User(name: 'Loading...');
}, autoDispose: true, autoDisposeDelay: const Duration(milliseconds: 250));
```

### `future` セレクタ

`ref.watch(myAsync.future)` で `Future<T>` を直接待てます。

```dart
final userFuture = currentUser.future; // Provider<Future<User>>
```

> `AsyncValue<T>` は `AsyncLoading / AsyncData / AsyncError` の **sealed クラス**です。
> `when` メソッドは提供していません。**パターンマッチ**（`switch`）または `is` チェックをご利用ください。

---

## 状態更新（ミューテーション）と並行制御

### 基本：`mutation` + `mutate` + `ref.invoke`

* プロバイダの**メソッド**としてミューテーションを定義します。
* ミューテーションの状態（`Idle / Pending / Success / Error`）は `MutationToken<T>` を `watch` して監視できます。
* UI/ロジック側からは **`ref.invoke(provider.method(...))`** で実行します。

```dart
class UserProvider extends AsyncProvider<User?> {
  UserProvider() : super.args(null);

  @override
  FutureOr<User?> build(Ref<AsyncValue<User?>> ref) async {
    final api = ref.watch(apiProvider);
    return api.me();
  }

  // 1) ミューテーショントークン（監視用）
  late final renameMut = mutation<void>(#rename);

  // 2) 実行本体（Call<void, AsyncValue<User?>> を返す）
  Call<void, AsyncValue<User?>> rename(String newName) => mutate(
        renameMut,
        (ref) async {
          // 楽観更新
          final cur = ref.watch(this).valueOrNull;
          ref.state = AsyncData((cur ?? const User()).copyWith(name: newName), isRefreshing: true);

          // サーバ更新
          final api = ref.watch(apiProvider);
          await api.rename(newName);

          // 最終値を反映
          final fresh = await api.me();
          ref.state = AsyncData(fresh);
        },
        concurrency: Concurrency.restart, // ← 並行制御（後述）
      );
}

final userProvider = UserProvider();

// UI
class RenameButton extends ConsumerWidget {
  const RenameButton({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(userProvider.renameMut); // MutationState<void>
    return ElevatedButton(
      onPressed: switch (m) {
        PendingMutationState() => null, // 実行中は無効化など
        _ => () async {
          try {
            await ref.invoke(userProvider.rename('Alice'));
          } catch (e) {
            // restart/dropLatest では CancelledMutation/DroppedMutation が飛ぶことがあります
          }
        }
      },
      child: Text(switch (m) {
        IdleMutationState() => 'Rename',
        PendingMutationState() => 'Renaming...',
        SuccessMutationState() => 'Renamed!',
        ErrorMutationState(:final error) => 'Retry ($error)',
      }),
    );
  }
}
```

### 並行制御（Concurrency）

* `concurrent`（既定）：同時実行すべて許可
* `queue`：直列実行（FIFO）。途中のエラーが出ても**後続は続行**します
* `restart`：**最新のみ有効**。古い実行は `CancelledMutation` を投げて終了
* `dropLatest`：**実行中は新規を即ドロップ**。呼び出し側に `DroppedMutation` を投げる

> いずれも `ref.invoke(...)` 側で `try/catch` して握りつぶす・通知する等を選べます。
> `ProviderContainer.dispose()`（および `reset()`）は実行中の Dart `Future` を強制中断しませんが、
> 破棄・リセット後に完了した `queue / restart / dropLatest` は `CancelledMutation` 扱いになり、
> `concurrent` は `ref.state` 更新・`ref.emit`・`ref.checkCancelled()` を呼ばない限り戻り値を返します（これらを呼んだ場合は状態を汚染せず `CancelledMutation` を投げます）。

---

## invalidate / refresh

* `ref.invalidate(provider, keepPrevious: true/false)`

  * **同期**/非同期どちらでも可
* 非同期の場合、`keepPrevious: true` かつ **前回値があるとき**は
  `AsyncData(isRefreshing: true)` に遷移します（前回値がない場合は `AsyncLoading`）。
* `ref.refresh(provider)`（同期用：即再計算して値を返す）
* `await ref.refreshValue(asyncProvider, keepPrevious: true/false)`（非同期用：完了時の値を返す）

```dart
// 例：プルリフレッシュ
onPressed: () async {
  await ref.refreshValue(currentUser, keepPrevious: true);
}
```

---

## family（引数付き）= サブクラス + `args`

**family 専用の型はありません。** 引数は **Provider のサブクラス**にし、`args` コンストラクタの引数で等価性を定義します。

```dart
class ProductProvider extends AsyncProvider<List<Product>> {
  ProductProvider({this.search = ''}) : super.args((search,));
  final String search;

  @override
  FutureOr<List<Product>> build(Ref<AsyncValue<List<Product>>> ref) async {
    final api = ref.watch(apiProvider);
    return api.search(q: search);
  }

  // 引数付きプロバイダでも、ミューテーションには一意なシンボルが必要
  late final addAllMut = mutation<void>(#addAllToCart);
  Call<void, AsyncValue<List<Product>>> addAllToCart() =>
      mutate(addAllMut, (ref) async { /* ... */ });
}

// 使い方
final homeProducts = ProductProvider();               // search=''
final jeansProducts = ProductProvider(search: 'jeans');

ref.watch(homeProducts);
ref.watch(jeansProducts);

// ミューテーション
await ref.invoke(jeansProducts.addAllToCart());
```

### family 相当の override（テスト/DI）

`ProviderFamily` がなくても、**「引数 → Provider インスタンス」**の関数を用意すれば、
`overrideWith / overrideWithValue` は **通常の Provider と同じ**感覚で使えます。

```dart
class ProductById extends Provider<Product> {
  ProductById(this.id) : super.args((id,));
  final String id;

  @override
  Product build(Ref<Product> ref) {
    final repo = ref.watch(productRepoProvider);
    return repo.fetch(id);
  }
}

// family 風のファクトリ
Provider<Product> productByIdProvider(String id) => ProductById(id);

// ProviderScope / ProviderContainer で override
final container = ProviderContainer(
  overrides: [
    productByIdProvider('a')
        .overrideWithValue(const Product(id: 'a', name: 'stub')),
  ],
);

expect(container.read(productByIdProvider('a')).name, 'stub');
```

> Riverpod の `overrideWith((arg) => ...)` のように **「全 arg を一括で差し替える」**
> 機能はありません。必要な引数の分だけ Provider インスタンスを作って override してください。

---

## Scope（DI/fallback）

**スコープトークン**に値（多くは*引数付き Provider インスタンス*）を流し、下位ツリーで `ref.scope(token)` から取得できます。

```dart
class ProductProvider extends AsyncProvider<List<Product>> {
  ProductProvider({this.search = ''}) : super.args((search,));
  final String search;

  // スコープの定義（必須）
  static final fallback = Scope<ProductProvider>.required('product.fallback');

  @override
  FutureOr<List<Product>> build(Ref<AsyncValue<List<Product>>> ref) async { /* ... */ }
}

// ProviderScope で注入
ProviderScope(
  overrides: [
    ProductProvider.fallback.overrideWithValue(ProductProvider(search: 'jeans')),
  ],
  child: const App(),
);

// UI
final pp = ref.scope(ProductProvider.fallback);
final list = ref.watch(pp);
```

---

## autoDispose / ライフサイクル

* **自動破棄**：`autoDispose: true` かつ **watcher=0** になったとき、`autoDisposeDelay` 後に破棄
  （`read` は購読を張らないため、read だけでも同様に遅延破棄されます）
* `ref.onDispose(cb)`：そのプロバイダの**再計算/破棄時**に呼ばれます
* `ref.keepAlive()`：未購読でも破棄を抑止するハンドル（`KeepAliveLink`）を取得（`close()` で解除）

```dart
final tickProvider = Provider<int>((ref) {
  var count = 0;
  final timer = Timer.periodic(const Duration(seconds: 1), (_) {
    count++;
    ref.state = count; // 同期 Provider の状態更新
  });
  ref.onDispose(() => timer.cancel());
  return count;
}, autoDispose: true, autoDisposeDelay: const Duration(milliseconds: 500));
```

> **Stream** は `ref.emit(stream)` を使うと、**再計算時に前の購読が厳密に cancel** されます。
> 自前で `StreamController` を作った場合は `ref.onDispose(() => controller.close())` を忘れずに。

---

## Flutter 側 API

### ProviderScope

* ルートを包む Inherited。
* `ProviderScope(container: …)` を**外部注入**すると、**呼び出し側で明示的に `dispose()`** が必要です。
* `container` を渡さない場合は内部生成し、**Scope の `dispose` で自動解放**します。

### Consumer（Builder 版）

```dart
Consumer(
  builder: (context, ref) {
    final count = ref.watch(counterProvider);
    return Text('$count');
  },
);
```

> **内部で「変更時の再描画」をスケジューラ待機時（idle）は即時マーク、ビルド・フレーム処理中はポストフレームへ自動振り分け**するため、
> 「build 中の setState」例外は発生しません。

### ConsumerWidget（Riverpod 互換）

```dart
class Header extends ConsumerWidget {
  const Header({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(counterProvider);
    return Text('$count');
  }
}
```

> `ConsumerWidget` は `Widget` 直継承。専用 Element が `ref` を注入します。

### ConsumerStatefulWidget / ConsumerState（Riverpod 互換）

```dart
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool flag = false;

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(tickProvider); // ← ref は State のプロパティ
    return SwitchListTile(
      value: flag,
      onChanged: (v) => setState(() => flag = v),
      title: Text('tick = $value'),
    );
  }
}
```

---

## テストの書き方

### 純 Dart

```dart
void main() {
  test('basic', () {
    final c = ProviderContainer();
    final p = Provider<int>((ref) => 1);
    expect(c.read(p), 1);

    // invalidate / refresh
    c.invalidate(p);
    expect(c.refresh(p), 1);

    c.dispose();
  });
}
```

* `ProviderContainer.listen(p, onData)` は **初期値を通知しません**。更新イベントのみ受けます。
  初期値が必要な場合は `fireImmediately: true` を指定し、連続イベントをテストする場合は
  `await pump`/`Future.microtask` などで**非同期待ち**を入れてください。

#### family 相当の override

```dart
class ProductById extends Provider<Product> {
  ProductById(this.id) : super.args((id,));
  final String id;

  @override
  Product build(Ref<Product> ref) {
    final repo = ref.watch(productRepoProvider);
    return repo.fetch(id);
  }
}

Provider<Product> productByIdProvider(String id) => ProductById(id);

test('override per arg', () {
  final c = ProviderContainer(
    overrides: [
      productByIdProvider('a')
          .overrideWithValue(const Product(id: 'a', name: 'stub')),
    ],
  );

  expect(c.read(productByIdProvider('a')).name, 'stub');
  c.dispose();
});
```

### Flutter ウィジェット

* **外部注入コンテナ**を使うなら **テスト終端で `container.dispose()` を明示的に呼ぶ**（保留タイマー回避）。
* `ProviderScope` が**内部生成**したコンテナは自動 `dispose()` されます。

```dart
testWidgets('autoDispose demo', (tester) async {
  final container = ProviderContainer();

  await tester.pumpWidget(
    ProviderScope(container: container, child: MaterialApp(home: MyPage())),
  );

  // ...テスト...

  await tester.pumpWidget(const SizedBox()); // アンマウント
  container.dispose();                       // 明示破棄
  await tester.pump();
});
```

---

## 移行ノート（Riverpod から）

* `Provider((ref) => ...)` / `AsyncProvider((ref) async => ...)`（**関数位置引数**）
* **ミューテーション**：`ref.read(provider.notifier).method()` →
  **`ref.invoke(provider.method(...))`**
* **family**：`*.family` ではなく **サブクラス + `args`**
* **ConsumerWidget**：`build(BuildContext, WidgetRef)` が**そのまま書けます**
  （`Widget` 直継承 + 専用 Element）

---

## トラブルシュート

### 「build 中の setState」例外

* miniriverpod の `Consumer/ConsumerWidget/ConsumerState` は**スケジューラ待機時は即時再ビルド予約し、ビルド・フレーム処理中は更新通知をポストフレームへ遅延**します。
* もし独自で `ProviderContainer.listen` を呼ぶ場合、**ビルド中に `setState` を直接呼ばず**
  `WidgetsBinding.instance.addPostFrameCallback` で**ポストフレーム**に回してください。

### Mutation の例外

* `restart` でキャンセルされた実行：`CancelledMutation`
* `dropLatest` でドロップされた実行：`DroppedMutation`
  → UI ではこれらを **握りつぶす** or **軽く通知**するのが一般的です。

### ProviderObserver の通知範囲

* `providerDidFail` は **AsyncProvider のエラー** と **mutation の失敗**のみ通知します。
  同期 `Provider` の build 例外は **呼び出し側にそのまま投げられる**ため、
  `providerDidFail` には通知しません。

### Stream の厳密破棄

* `ref.emit(stream)` は **再計算/無効化/破棄時に前の購読を cancel** します。
  自前の `StreamController` は `ref.onDispose(controller.close)` を忘れずに。

### autoDispose のハマりどころ

* 未購読になると **`autoDisposeDelay` 後**に破棄されます。
  `read` は購読を張らないため、**read-only でも破棄タイマーが走ります**。
  再マウント時に**再計算が走る**ことに留意してください。
  保持したい場合は `ref.keepAlive()` を使います。

---

## 小さなサンプル（総合）

```dart
// API
final apiProvider = Provider<Api>((ref) => Api());

class UserProvider extends AsyncProvider<User?> {
  UserProvider() : super.args(null);

  @override
  FutureOr<User?> build(Ref<AsyncValue<User?>> ref) async {
    return ref.watch(apiProvider).me();
  }

  late final renameMut = mutation<void>(#rename);
  Call<void, AsyncValue<User?>> rename(String name) => mutate(
        renameMut,
        (ref) async {
          final cur = ref.watch(this).valueOrNull;
          ref.state = AsyncData((cur ?? const User()).copyWith(name: name), isRefreshing: true);
          await ref.watch(apiProvider).rename(name);
          ref.state = AsyncData(await ref.watch(apiProvider).me());
        },
        concurrency: Concurrency.restart,
      );
}

final userProvider = UserProvider();

class App extends ConsumerWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final av = ref.watch(userProvider);
    return switch (av) {
      AsyncLoading() => const Text('Loading...'),
      AsyncError(:final error) => Text('Error: $error'),
      AsyncData(:final value) => Column(
        children: [
          Text('Hello, ${value?.name ?? '(null)'}'),
          ElevatedButton(
            onPressed: () => ref.invoke(userProvider.rename('Alice')),
            child: const Text('Rename to Alice'),
          ),
        ],
      ),
    };
  }
}
```

---

## 付録：主要 API 一覧

### コア

* `Provider<T>((ref) => T, {autoDispose, autoDisposeDelay})`
* `AsyncProvider<T>((ref) async => T, {autoDispose, autoDisposeDelay})`
* `Provider.args(args)` / `AsyncProvider.args(args)`（サブクラス用・ハッシュ衝突ゼロ＆Web/Wasmミニファイ安全 `ProviderKey`）
* `provider.select((state) => slice, {equals})`（`ProviderListenable<Selected>` 部分購読）
* `ref.watch(providerOrSelect)` / `ref.read(providerOrSelect)` / `ref.listen(providerOrSelect, listener)` / `ref.scope(scopeToken)` / `ref.invoke(call)`
* `ref.invalidate(provider, {keepPrevious})` / `ref.refresh(provider)` / `ref.refreshValue(asyncProvider, {keepPrevious})`
* `ref.onDispose(cb)` / `ref.keepAlive()` / `ref.emit(stream)`（AsyncProvider 内）
* `ProviderContainer({parent, overrides, observers})` / `container.reset()` / `container.dispose()`
* `AsyncValue<T> = AsyncLoading / AsyncData / AsyncError`（`hasValue`、`valueOrNull`、nullable 安全な `requireValue`）
* **ミューテーション**：`mutation<T>(#symbol)` → `mutate(token, (ref) async { ... }, concurrency: ...)`
* **並行制御**：`Concurrency.concurrent | queue | restart | dropLatest`
* **スコープ**：`Scope<T>.required(name)` → `overrideWithValue(value)`

### Flutter

* `ProviderScope(overrides: [...], child: ...)`（ネスト時は親 `ProviderScope` を自動継承、`container:` 渡さない場合は自動 `dispose()`、`ProviderScope.of` / `ProviderScope.maybeOf`）
* `WidgetRef.watch(providerOrSelect)` / `WidgetRef.listen(providerOrSelect, listener)`（`build()` 内直呼び出し安全・アンマウント時自動解除） / `WidgetRef.listenManual(...)`
* `Consumer(builder: (context, ref) { ... })`
* `ConsumerWidget.build(BuildContext, WidgetRef)`
* `ConsumerStatefulWidget` + `ConsumerState`（`ref` プロパティ注入）

---
