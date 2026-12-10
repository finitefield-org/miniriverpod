# miniriverpod Usage Guide (English)

miniriverpod is a lightweight, Riverpod-style state management library.
It has a single-file core for Dart and a thin Flutter binding layer.
Key goals are no codegen, simple APIs, and consistent async handling.

## Quick start (Flutter)

```dart
import 'package:flutter/widgets.dart';
import 'package:miniriverpod/miniriverpod.dart';

final counterProvider = Provider<int>((ref) => 0);

void main() {
  runApp(
    const ProviderScope(
      child: CounterApp(),
    ),
  );
}

class CounterApp extends ConsumerWidget {
  const CounterApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(counterProvider);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Text('$count'),
    );
  }
}
```

## Provider (sync)

```dart
final configProvider = Provider<Config>((ref) {
  return Config(apiBaseUrl: 'https://example.com');
});

final tickProvider = Provider<int>((ref) {
  var count = 0;
  final timer = Timer.periodic(const Duration(seconds: 1), (_) {
    count++;
    ref.state = count; // update sync provider state
  });
  ref.onDispose(timer.cancel);
  return count;
});
```

Notes:
- `Provider((ref) => ...)` is for sync values.
- Use `ref.state` to update a sync provider from inside its build.

## AsyncProvider (Future and Stream)

### Future

```dart
final currentUser = AsyncProvider<User>((ref) async {
  final api = ref.watch(apiProvider);
  return api.me();
});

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

### Stream

```dart
final liveUser = AsyncProvider<User>((ref) {
  final api = ref.watch(apiProvider);
  final stream = api.userStream();

  ref.emit(stream); // auto-cancel on rebuild/refresh/dispose

  // Optional initial sync value to avoid a loading flash.
  return const User(name: 'Loading...');
}, autoDispose: true, autoDisposeDelay: const Duration(milliseconds: 250));
```

### Future selector

```dart
final userFuture = currentUser.future; // Provider<Future<User>>
```

`AsyncValue<T>` is a sealed class: `AsyncLoading`, `AsyncData`, `AsyncError`.
Use `switch` or `is` checks instead of `when`.

## Mutations and concurrency

Mutations are methods on a provider. You define a mutation token, implement
the logic with `mutate`, and run it with `ref.invoke(...)`.

```dart
class UserProvider extends AsyncProvider<User?> {
  UserProvider() : super.args(null);

  @override
  FutureOr<User?> build(Ref<AsyncValue<User?>> ref) async {
    final api = ref.watch(apiProvider);
    return api.me();
  }

  late final renameMut = mutation<void>(#rename);

  Call<void, AsyncValue<User?>> rename(String newName) => mutate(
        renameMut,
        (ref) async {
          final cur = ref.watch(this).valueOrNull;
          ref.state = AsyncData(
            (cur ?? const User()).copyWith(name: newName),
            isRefreshing: true,
          );

          final api = ref.watch(apiProvider);
          await api.rename(newName);

          ref.state = AsyncData(await api.me());
        },
        concurrency: Concurrency.restart,
      );
}

final userProvider = UserProvider();

// UI
await ref.invoke(userProvider.rename('Alice'));
```

Concurrency options:
- `Concurrency.concurrent` (default): allow all in parallel.
- `Concurrency.queue`: FIFO, continue after errors.
- `Concurrency.restart`: cancel previous, keep latest (throws `CancelledMutation`).
- `Concurrency.dropLatest`: drop while running (throws `DroppedMutation`).

## invalidate / refresh

```dart
ref.invalidate(provider, keepPrevious: true);
ref.refresh(syncProvider);
await ref.refreshValue(asyncProvider, keepPrevious: true);
```

If `keepPrevious` is true and a prior value exists, async providers move to
`AsyncData(isRefreshing: true)` instead of `AsyncLoading`.

## Family-like providers with args

There is no separate `family` type. Use a subclass and pass args to `super.args`.

```dart
class ProductProvider extends AsyncProvider<List<Product>> {
  ProductProvider({this.search = ''}) : super.args((search,));
  final String search;

  @override
  FutureOr<List<Product>> build(Ref<AsyncValue<List<Product>>> ref) async {
    final api = ref.watch(apiProvider);
    return api.search(q: search);
  }
}

final homeProducts = ProductProvider();
final jeansProducts = ProductProvider(search: 'jeans');
```

Overrides are per provider instance:

```dart
Provider<Product> productByIdProvider(String id) => ProductById(id);

final container = ProviderContainer(
  overrides: [
    productByIdProvider('a')
        .overrideWithValue(const Product(id: 'a', name: 'stub')),
  ],
);
```

## Scope (DI / fallback)

```dart
class ProductProvider extends AsyncProvider<List<Product>> {
  ProductProvider({this.search = ''}) : super.args((search,));
  final String search;
  static final fallback = Scope<ProductProvider>.required('product.fallback');
  @override
  FutureOr<List<Product>> build(Ref<AsyncValue<List<Product>>> ref) async { /* ... */ }
}

ProviderScope(
  overrides: [
    ProductProvider.fallback.overrideWithValue(ProductProvider(search: 'jeans')),
  ],
  child: const App(),
);

final pp = ref.scope(ProductProvider.fallback);
final list = ref.watch(pp);
```

## autoDispose and lifecycle

- `autoDispose: true` destroys a provider after the last watcher disappears.
- `autoDisposeDelay` adds a grace period before disposal.
- `ref.onDispose(cb)` runs on rebuild or disposal.
- `ref.keepAlive()` returns a link you can close to allow disposal.

Note: `read` does not create a watcher, so autoDispose timers still run.

## Simple caching (optional)

`Ref` includes a tiny in-memory cache per container:

```dart
final cached = ref.cache<User>(#me);
if (cached != null) return cached;
ref.cacheSet(#me, user);
```

## Selective subscriptions (`select`) and nested scopes

- `provider.select((state) => slice, equals: ...)` subscribes only to derived slices (chainable).
- `WidgetRef.listen(...)` is safe inside `build()` and auto-cancels on unmount; use `WidgetRef.listenManual(...)` when managing a `ProviderSubscription` manually.
- Nested `ProviderScope` widgets (or `ProviderContainer(parent: ...)`) inherit ancestor providers and localize providers that depend on overridden scopes or providers.
- `container.reset()` purges cached state, cancels in-flight mutations, disposes unwatched nodes, and rebuilds externally watched providers fresh.

## Flutter APIs

- `ProviderScope` wraps the app. If you pass a `container`, you must dispose it (or use `UncontrolledProviderScope`).
- `Consumer` provides a builder with `WidgetRef`.
- `ConsumerWidget` and `ConsumerStatefulWidget` are Riverpod-compatible.
- Rebuilds mark dirty immediately when the scheduler is idle, and defer to post-frame during active build/frame phases to avoid "setState during build".

## Testing

```dart
test('basic', () {
  final c = ProviderContainer();
  final p = Provider<int>((ref) => 1);
  expect(c.read(p), 1);
  c.invalidate(p);
  expect(c.refresh(p), 1);
  c.dispose();
});
```

If you use an external `ProviderContainer` with `ProviderScope(container: ...)`,
dispose it at the end of the test.

`ProviderContainer.listen` does not emit the initial value unless
`fireImmediately: true` is provided.

## Troubleshooting

- setState during build: `Consumer` and related widgets mark dirty immediately when idle and defer to post-frame during active frame/build phases. If you manually listen via `ProviderContainer.listen` / `listenManual`, use post-frame callbacks when calling `setState` during a build.
- Streams: prefer `ref.emit(stream)` to ensure strict cancellation; if you
  manage a `StreamController`, close it in `ref.onDispose`.

