import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:miniriverpod/miniriverpod.dart';

/// ===== ダミードメイン =====

class User {
  const User({this.firstName = 'Anonymous'});
  final String firstName;

  User copyWith({String? firstName}) => User(firstName: firstName ?? this.firstName);

  @override
  String toString() => 'User($firstName)';
}

class UserApi {
  User _user = const User(firstName: 'Alice');

  Future<User> me() async {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    return _user;
  }

  Future<void> rename({String? firstName}) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _user = _user.copyWith(firstName: firstName);
  }

  Stream<User> live() async* {
    yield const User(firstName: 'Alice');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    yield const User(firstName: 'Bob');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    yield const User(firstName: 'Carol');
  }
}

class ProductsApi {
  Future<List<String>> search(String q) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return ['jeans', 'shirts', 'hats', 'food', 'jeans-classic']
        .where((e) => e.contains(q))
        .toList();
  }

  Future<void> addAll(List<String> items) async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

/// ===== Provider定義 =====

// シンプルProvider（同期）
final userApiProvider = Provider<UserApi>((ref) => UserApi());
final productsApiProvider = Provider<ProductsApi>((ref) => ProductsApi());

// 非同期（Future/Stream統合）
final currentUser = AsyncProvider<User>((ref) async {
  final api = ref.watch(userApiProvider);

  final cached = ref.cache<User>(#me);
  if (cached != null) return cached;

  final u = await api.me();
  ref.cacheSet(#me, u);
  return u;
});

// autoDisposeなストリームProvider（未購読で自動破棄）
final liveUser = AsyncProvider<User>((ref) {
  final api = ref.watch(userApiProvider);
  final stream = api.live();

  // Provider破棄/refresh時に必ず呼ばれる
  ref.onDispose(() {
    // ignore: avoid_print
    print('liveUser disposed (onDispose called)');
  });

  ref.emit(stream);

  // 初期値（同期）を返すことで初期Loadingを回避
  return const User(firstName: 'Alice');
}, autoDispose: true, autoDisposeDelay: const Duration(milliseconds: 250));

// サブクラス + ミューテーション
class UserProvider extends AsyncProvider<User?> {
  UserProvider(): super.args(null);

  @override
  FutureOr<User?> build(Ref<AsyncValue<User?>> ref) async {
    final api = ref.watch(userApiProvider);
    return api.me();
  }

  late final renameMut = mutation<void>(#rename);

  Call<void, AsyncValue<User?>> rename({String? firstName}) =>
      mutate(renameMut, (ref) async {
        final cur = ref.watch(this);
        final next = (cur.valueOrNull ?? const User()).copyWith(firstName: firstName);
        ref.state = AsyncData(next, isRefreshing: true);

        final api = ref.watch(userApiProvider);
        await api.rename(firstName: firstName);

        final fresh = await api.me();
        ref.state = AsyncData(fresh);
        ref.cacheSet(#me, fresh);
        ref.invalidate(currentUser);
      });
}
final userProvider = UserProvider();

// family → コンストラクタ + args
class ProductProvider extends AsyncProvider<List<String>> {
  ProductProvider({this.search = ''}): super.args((search,));

  final String search;

  static final fallback = Scope<ProductProvider>.required('ProductProvider.fallback');

  @override
  FutureOr<List<String>> build(Ref<AsyncValue<List<String>>> ref) async {
    final api = ref.watch(productsApiProvider);
    return api.search(search);
  }

  late final addAllToCartMut = mutation<void>(#addAllToCart);

  Call<void, AsyncValue<List<String>>> addAllToCart() =>
      mutate(addAllToCartMut, (ref) async {
        final av = ref.watch(this);
        final items = switch (av) {
          AsyncData<List<String>>(:final value) => value,
          _ => const <String>[],
        };
        final api = ref.watch(productsApiProvider);
        await api.addAll(items);
      });
}

/// --- autoDispose（同期）のデモ: 1秒ごとのtickを流す ---
final tickProvider = Provider<int>((ref) {
  var count = 0;
  final timer = Timer.periodic(const Duration(seconds: 1), (_) {
    count++;
    ref.state = count; // Sync Providerの状態更新
  });
  ref.onDispose(() {
    // ignore: avoid_print
    print('tickProvider disposed (timer canceled)');
    timer.cancel();
  });
  // 長めに保持したいなら keepAlive も可能:
  // final link = ref.keepAlive();
  // ref.onDispose(() => link.close());
  return count;
}, autoDispose: true, autoDisposeDelay: const Duration(milliseconds: 500));

/// ===== Flutterアプリ =====

void main() {
  runApp(
    ProviderScope(
      overrides: [
        ProductProvider.fallback.overrideWithValue(ProductProvider(search: 'jeans')),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mini Riverpod PoC',
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool showTick = true; // autoDisposeデモの表示切替

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mini Riverpod PoC')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Section(
                title: '1) AsyncProvider (currentUser) + refresh/invalidate',
                child: Consumer(builder: (context, ref) {
                    final av = ref.watch(currentUser); // AsyncValue<User>
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        switch (av) {
                          AsyncData<User>(:final value) => Text('Hello, ${value.firstName}!'),
                          AsyncLoading<User>() => const _LoadingTile('Loading user...'),
                          AsyncError<User>(error: final e) => _ErrorTile('Failed to load user: $e'),
                        },
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            ElevatedButton(
                              onPressed: () async {
                                final v = await ref.refreshValue(currentUser, keepPrevious: true);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Refreshed (keep prev): ${v.firstName}')),
                                  );
                                }
                              },
                              child: const Text('Refresh (keep prev)'),
                            ),
                            ElevatedButton(
                              onPressed: () {
                                ref.invalidate(currentUser, keepPrevious: false);
                              },
                              child: const Text('Invalidate (no keep)'),
                            ),
                          ],
                        ),
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: '2) Stream + autoDispose (liveUser)',
                  child: Consumer(builder: (context, ref) {
                    final av = ref.watch(liveUser); // AsyncValue<User> (stream emit, autoDispose)
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        switch (av) {
                          AsyncData<User>(:final value) => Text('Live: ${value.firstName}'),
                          AsyncLoading<User>() => const _LoadingTile('Subscribing stream...'),
                          AsyncError<User>(error: final e) => _ErrorTile('Stream error: $e'),
                        },
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            ElevatedButton(
                              onPressed: () async {
                                await ref.refreshValue(liveUser, keepPrevious: true);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('liveUser refreshed')),
                                  );
                                }
                              },
                              child: const Text('Refresh stream (keep prev)'),
                            ),
                            ElevatedButton(
                              onPressed: () {
                                ref.invalidate(liveUser, keepPrevious: false);
                                // コンソール: "liveUser disposed" （古い購読が確実に解放）
                              },
                              child: const Text('Invalidate stream (no keep)'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Unmount（画面遷移/非表示）で未購読になると自動破棄。consoleに "liveUser disposed" が出ます。',
                          style: TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: '3) Subclass + Mutation (UserProvider.rename)',
                  child: Consumer(builder: (context, ref) {
                    final av = ref.watch(userProvider); // AsyncValue<User?>
                    final m  = ref.watch(userProvider.renameMut); // MutationState<void>
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        switch (av) {
                          AsyncData<User?>(:final value) => Text('User: ${value?.firstName ?? '(null)'}'),
                          AsyncLoading<User?>() => const _LoadingTile('Loading user (subclass)...'),
                          AsyncError<User?>(error: final e) => _ErrorTile('User error: $e'),
                        },
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            ElevatedButton.icon(
                              onPressed: switch (m) {
                                PendingMutationState<void>() => null,
                                _ => () async {
                                  try {
                                    await ref.invoke(userProvider.rename(firstName: 'John'));
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Renamed to John')),
                                      );
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(content: Text('Rename failed: $e')),
                                      );
                                    }
                                  }
                                }
                              },
                              icon: const Icon(Icons.edit),
                              label: Text(switch (m) {
                                PendingMutationState<void>() => 'Renaming...',
                                SuccessMutationState<void>() => 'Rename again',
                                ErrorMutationState<void>() => 'Retry rename',
                                _ => 'Rename to John',
                              }),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('Mutation: $m'),
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: '4) Scope fallback (ProductProvider)',
                  child: Consumer(builder: (context, ref) {
                    final provider = ref.scope(ProductProvider.fallback);
                    final listAv   = ref.watch(provider);
                    final addState = ref.watch(provider.addAllToCartMut);

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Search = "${provider.search}"'),
                        const SizedBox(height: 8),
                        switch (listAv) {
                          AsyncData<List<String>>(:final value) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final item in value) Text('• $item'),
                              const SizedBox(height: 8),
                              ElevatedButton.icon(
                                onPressed: switch (addState) {
                                  PendingMutationState<void>() => null,
                                  _ => () async {
                                    await ref.invoke(provider.addAllToCart());
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Added all to cart')),
                                      );
                                    }
                                  }
                                },
                                icon: const Icon(Icons.add_shopping_cart),
                                label: Text(switch (addState) {
                                  PendingMutationState<void>() => 'Adding...',
                                  SuccessMutationState<void>() => 'Added! Add again',
                                  ErrorMutationState<void>() => 'Retry add',
                                  _ => 'Add all to cart',
                                }),
                              ),
                              Text('Add mutation: $addState'),
                            ],
                          ),
                          AsyncLoading<List<String>>() => const _LoadingTile('Loading products...'),
                          AsyncError<List<String>>(error: final e) => _ErrorTile('Products error: $e'),
                        },
                      ],
                    );
                  }),
                ),
                const SizedBox(height: 16),
                _Section(
                  title: '5) autoDispose（同期）デモ: tickProvider',
                  child: _AutoDisposeDemo(
                    show: showTick,
                    onToggle: () => setState(() => showTick = !showTick),
                  ),
                ),
              ],
            ),
        ),
      ),
    );
  }
}

class _AutoDisposeDemo extends StatelessWidget {
  const _AutoDisposeDemo({required this.show, required this.onToggle});
  final bool show;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          show
              ? '表示中: 未購読になると 500ms 後に自動破棄（console参照）'
              : '非表示: watchが0になったので自動破棄済み（再表示で再build）',
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            ElevatedButton(
              onPressed: onToggle,
              child: Text(show ? '非表示にする（autoDispose）' : '再表示'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (show)
          Consumer(builder: (context, ref) {
            final tick = ref.watch(tickProvider); // int
            return Text('tick: $tick');
          }),
      ],
    );
  }
}

/// ===== UIユーティリティ =====

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _LoadingTile extends StatelessWidget {
  const _LoadingTile(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          const SizedBox(
            width: 18, height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(message),
        ],
      );
}

class _ErrorTile extends StatelessWidget {
  const _ErrorTile(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          const Icon(Icons.error_outline),
          const SizedBox(width: 8),
          Flexible(child: Text(message)),
        ],
      );
}
