import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'miniriverpod_core.dart';

typedef ConsumerBuilder = Widget Function(BuildContext context, WidgetRef ref);

class ProviderScope extends StatefulWidget {
  const ProviderScope({
    super.key,
    this.container,
    this.overrides = const [],
    required this.child,
  });

  final ProviderContainer? container;
  final List<ScopeOverride<dynamic>> overrides;
  final Widget child;

  static ProviderContainer of(BuildContext context) {
    final inherited =
        context.dependOnInheritedWidgetOfExactType<_ProviderScopeInherited>();
    assert(inherited != null, 'No ProviderScope found in context');
    return inherited!.container;
  }

  @override
  State<ProviderScope> createState() => _ProviderScopeState();
}

class _ProviderScopeState extends State<ProviderScope> {
  late ProviderContainer _container;
  late final bool _ownsContainer; // 内部生成かどうか

  @override
  void initState() {
    super.initState();
    _ownsContainer = widget.container == null;
    _container =
        widget.container ?? ProviderContainer(overrides: widget.overrides);
  }

  @override
  void didUpdateWidget(covariant ProviderScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部から別の container が渡されたら差し替え
    if (widget.container != null && !identical(widget.container, oldWidget.container)) {
      _container = widget.container!;
    }
  }

  @override
  void dispose() {
    // ProviderScope が内部で作ったコンテナだけ自動破棄
    if (_ownsContainer) {
      _container.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _ProviderScopeInherited(container: _container, child: widget.child);
  }
}

class _ProviderScopeInherited extends InheritedWidget {
  const _ProviderScopeInherited({
    required this.container,
    required super.child,
  });

  final ProviderContainer container;

  @override
  bool updateShouldNotify(covariant _ProviderScopeInherited oldWidget) =>
      !identical(oldWidget.container, container);
}

class Consumer extends StatefulWidget {
  const Consumer({super.key, required this.builder});
  final ConsumerBuilder builder;

  @override
  State<Consumer> createState() => _ConsumerState();
}

class _ConsumerState extends State<Consumer> {
  late ProviderContainer _container;

  // key文字列 -> 解除関数
  final Map<String, VoidCallback> _cancels = {};
  final Set<String> _watchedThisBuild = {};

  bool _rebuildScheduled = false; // 再描画の二重スケジュール防止

  /// build 中でも安全に再描画を要求する（常にポストフレームで実行）
  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
    // 念のため次フレームを保証
    if (!SchedulerBinding.instance.hasScheduledFrame) {
      WidgetsBinding.instance.scheduleFrame();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _rebuildScheduled = false;
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.of(context);
  }

  @override
  void dispose() {
    for (final c in _cancels.values) {
      c();
    }
    _cancels.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _watchedThisBuild.clear();

    final ref = _WidgetRefImpl(
      container: _container,
      onWatch: <S>(ProviderBase<S> provider) {
        final k = provider.key.toString();
        _watchedThisBuild.add(k);
        if (!_cancels.containsKey(k)) {
          // 変更通知時に build 中の setState を避ける
          final cancel = _container.listen<S>(provider, (_) {
            if (!mounted) return;
            _markNeedsBuildSafely();
          });
          _cancels[k] = cancel;
        }
      },
    );

    final child = widget.builder(context, ref);

    // 今回の build で参照しなかった購読を解除
    final toRemove =
        _cancels.keys.where((k) => !_watchedThisBuild.contains(k)).toList();
    for (final k in toRemove) {
      _cancels.remove(k)?.call();
    }
    return child;
  }
}

/// UIで使うRef
abstract class WidgetRef {
  ProviderContainer get container;

  S watch<S>(ProviderBase<S> provider);

  Future<R> invoke<R>(Call<R> call);

  T scope<T>(Scope<T> token);

  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true});
  T refresh<T>(Provider<T> provider);
  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  });
}

class _WidgetRefImpl implements WidgetRef {
  _WidgetRefImpl({
    required this.container,
    required void Function<S>(ProviderBase<S>) onWatch,
  }) : _onWatch = onWatch;

  @override
  final ProviderContainer container;

  final void Function<S>(ProviderBase<S>) _onWatch;

  @override
  S watch<S>(ProviderBase<S> provider) {
    _onWatch(provider);
    // スナップショットを返す（購読自体は onWatch 側で確立）
    return container.read(provider);
  }

  @override
  Future<R> invoke<R>(Call<R> call) => container.invoke(call);

  @override
  T scope<T>(Scope<T> token) => container.getScope(token);

  @override
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      container.invalidate(provider, keepPrevious: keepPrevious);

  @override
  T refresh<T>(Provider<T> provider) => container.refresh(provider);

  @override
  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) =>
      container.refreshValue(provider, keepPrevious: keepPrevious);
}

/// ------------------------------------------------------------------
/// ConsumerWidget
/// ------------------------------------------------------------------
/// RiverpodのAPIに倣った「Stateless + ref引数」のウィジェット。
/// 使用例:
///   class Header extends ConsumerWidget {
///     const Header({super.key});
///     @override
///     Widget build(BuildContext context, WidgetRef ref) {
///       final user = ref.watch(currentUser);
///       ...
///     }
///   }
abstract class ConsumerWidget extends StatelessWidget {
  const ConsumerWidget({super.key});

  /// サブクラスが実装するビルド（ref付き）
  Widget buildWithRef(BuildContext context, WidgetRef ref);

  /// StatelessWidgetのbuildを合成で実装（内部でConsumerを使う）
  @override
  Widget build(BuildContext context) {
    return Consumer(builder: (context, ref) => buildWithRef(context, ref));
  }
}

/// ------------------------------------------------------------------
/// ConsumerStatefulWidget / ConsumerState
/// ------------------------------------------------------------------
/// RiverpodのAPIに倣った「Stateful + ref引数」のウィジェット。
/// 使用例:
///   class HomePage extends ConsumerStatefulWidget {
///     const HomePage({super.key});
///     @override
///     ConsumerState<HomePage> createState() => _HomePageState();
///   }
///
///   class _HomePageState extends ConsumerState<HomePage> {
///     bool flag = false;
///     @override
///     Widget build(BuildContext context, WidgetRef ref) {
///       final value = ref.watch(tickProvider);
///       return SwitchListTile(
///         value: flag,
///         onChanged: (v) => setState(() => flag = v),
///         title: Text('tick = $value'),
///       );
///     }
///   }
abstract class ConsumerStatefulWidget extends StatefulWidget {
  const ConsumerStatefulWidget({super.key});
}

abstract class ConsumerState<T extends ConsumerStatefulWidget>
    extends State<T> {
  /// サブクラスが実装するビルド（ref付き）
  Widget buildWithRef(BuildContext context, WidgetRef ref);

  /// Stateのbuildを合成で実装（内部でConsumerを使う）
  @override
  Widget build(BuildContext context) {
    return Consumer(builder: (context, ref) => buildWithRef(context, ref));
  }
}
