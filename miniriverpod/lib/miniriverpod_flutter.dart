import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'miniriverpod_core.dart';

typedef ConsumerBuilder = Widget Function(BuildContext context, WidgetRef ref);

class ProviderScope extends StatefulWidget {
  const ProviderScope({
    super.key,
    this.container,
    this.overrides = const [],
    this.observers = const [],
    required this.child,
  });

  final ProviderContainer? container;
  final List<Override> overrides;
  final List<ProviderObserver> observers;
  final Widget child;

  static ProviderContainer of(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_ProviderScopeInherited>();
    assert(inherited != null, 'No ProviderScope found in context');
    return inherited!.container;
  }

  @override
  State<ProviderScope> createState() => _ProviderScopeState();
}

class UncontrolledProviderScope extends StatefulWidget {
  const UncontrolledProviderScope({
    super.key,
    required this.container,
    required this.child,
  });

  final ProviderContainer container;
  final Widget child;

  @override
  State<UncontrolledProviderScope> createState() =>
      _UncontrolledProviderScopeState();
}

class _ProviderScopeState extends State<ProviderScope> {
  late ProviderContainer _container;
  late final bool _ownsContainer; // 内部生成かどうか

  @override
  void initState() {
    super.initState();
    _ownsContainer = widget.container == null;
    _container =
        widget.container ??
        ProviderContainer(
          overrides: widget.overrides,
          observers: widget.observers,
        );
  }

  @override
  void didUpdateWidget(covariant ProviderScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部から別の container が渡されたら差し替え
    if (widget.container != null &&
        !identical(widget.container, oldWidget.container)) {
      _container = widget.container!;
    }
    // 内部生成コンテナは維持し、overrides/observers の変更は反映しない。
  }

  @override
  void dispose() {
    // 外部 container は呼び出し側が管理するため、内部生成のみ破棄する。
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

class _UncontrolledProviderScopeState
    extends State<UncontrolledProviderScope> {
  @override
  Widget build(BuildContext context) {
    return _ProviderScopeInherited(
      container: widget.container,
      child: widget.child,
    );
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

/// ------------------------------------------------------------------
/// Consumer（従来のステートフル包み）
/// 内部で ref を注入して builder を呼ぶ
/// ------------------------------------------------------------------
class Consumer extends StatefulWidget {
  const Consumer({super.key, required this.builder});
  final ConsumerBuilder builder;

  @override
  State<Consumer> createState() => _ConsumerState();
}

class _ConsumerState extends State<Consumer> {
  ProviderContainer? _container;

  // key文字列 -> 解除関数
  final Map<String, ProviderSubscription<dynamic>> _cancels = {};
  final Set<String> _watchedThisBuild = {};

  bool _rebuildScheduled = false; // 再描画の二重スケジュール防止

  /// 常にポストフレームで再描画
  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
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
    final next = ProviderScope.of(context);
    if (!identical(_container, next)) {
      for (final c in _cancels.values) {
        c.close();
      }
      _cancels.clear();
      _container = next;
    }
  }

  @override
  void dispose() {
    for (final c in _cancels.values) {
      c.close();
    }
    _cancels.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _watchedThisBuild.clear();
    final container = _container ?? ProviderScope.of(context);
    _container = container;

    final ref = _WidgetRefImpl(
      container: container,
      onWatch: <S>(ProviderBase<S> provider) {
        final k = provider.key.toString();
        _watchedThisBuild.add(k);
        if (!_cancels.containsKey(k)) {
          // 現在値の即時通知が来ても、再描画は次フレームに延ばす
          final cancel = container.listen<S>(provider, (_, _) {
            if (!mounted) return;
            _markNeedsBuildSafely();
          });
          _cancels[k] = cancel;
        }
      },
    );

    final child = widget.builder(context, ref);

    // 今回の build で参照しなかった購読を解除
    final toRemove = _cancels.keys
        .where((k) => !_watchedThisBuild.contains(k))
        .toList();
    for (final k in toRemove) {
      _cancels.remove(k)?.close();
    }
    return child;
  }
}

/// ------------------------------------------------------------------
/// ConsumerWidget（Riverpod互換: build(BuildContext, WidgetRef)）
///  - StatelessWidgetではなく Widget を直継承し、専用 Element が ref を注入
/// ------------------------------------------------------------------
abstract class ConsumerWidget extends Widget {
  const ConsumerWidget({super.key});

  @protected
  Widget build(BuildContext context, WidgetRef ref);

  @override
  ConsumerWidgetElement createElement() => ConsumerWidgetElement(this);
}

class ConsumerWidgetElement extends ComponentElement {
  ConsumerWidgetElement(ConsumerWidget super.widget);

  ProviderContainer? _container;

  // key文字列 -> 解除関数
  final Map<String, ProviderSubscription<dynamic>> _cancels = {};
  final Set<String> _watchedThisBuild = {};

  bool _rebuildScheduled = false;

  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
    if (!SchedulerBinding.instance.hasScheduledFrame) {
      WidgetsBinding.instance.scheduleFrame();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _rebuildScheduled = false;
      markNeedsBuild();
    });
  }

  @override
  void unmount() {
    for (final c in _cancels.values) {
      c.close();
    }
    _cancels.clear();
    super.unmount();
  }

  @override
  void update(covariant ConsumerWidget newWidget) {
    super.update(newWidget);
    markNeedsBuild();
  }

  @override
  Widget build() {
    // Inherited を取得（依存関係を張るため build 内で取得）
    final next = ProviderScope.of(this);
    if (!identical(_container, next)) {
      for (final c in _cancels.values) {
        c.close();
      }
      _cancels.clear();
      _container = next;
    }

    _watchedThisBuild.clear();

    final ref = _WidgetRefImpl(
      container: _container!,
      onWatch: <S>(ProviderBase<S> provider) {
        final k = provider.key.toString();
        _watchedThisBuild.add(k);
        if (!_cancels.containsKey(k)) {
          final cancel = _container!.listen<S>(provider, (_, _) {
            _markNeedsBuildSafely();
          });
          _cancels[k] = cancel;
        }
      },
    );

    final w = widget as ConsumerWidget;
    final child = w.build(this, ref);

    // 今回の build で参照しなかった購読を解除
    final toRemove = _cancels.keys
        .where((k) => !_watchedThisBuild.contains(k))
        .toList();
    for (final k in toRemove) {
      _cancels.remove(k)?.close();
    }

    return child;
  }
}

/// ------------------------------------------------------------------
/// ConsumerStatefulWidget / ConsumerState（Riverpod互換）
///  - ConsumerState は build(BuildContext) を実装し、ref はプロパティで利用
///  - 専用 Element が ref 注入と購読管理を行う（state.buildを直接は呼ばない）
/// ------------------------------------------------------------------
abstract class ConsumerStatefulWidget extends StatefulWidget {
  const ConsumerStatefulWidget({super.key});

  @override
  ConsumerStatefulElement createElement() => ConsumerStatefulElement(this);
}

abstract class ConsumerState<T extends ConsumerStatefulWidget>
    extends State<T> {
  WidgetRef get ref => (context as ConsumerStatefulElement)._ensureRef();
}

class ConsumerStatefulElement extends StatefulElement {
  ConsumerStatefulElement(ConsumerStatefulWidget super.widget);

  ProviderContainer? _container;
  WidgetRef? _ref;

  // key文字列 -> 解除関数
  final Map<String, ProviderSubscription<dynamic>> _cancels = {};
  final Set<String> _watchedThisBuild = {};

  bool _rebuildScheduled = false;

  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
    if (!SchedulerBinding.instance.hasScheduledFrame) {
      WidgetsBinding.instance.scheduleFrame();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _rebuildScheduled = false;
      // Element の再描画要求（State.setState は使わない）
      markNeedsBuild();
    });
  }

  @override
  void unmount() {
    for (final c in _cancels.values) {
      c.close();
    }
    _cancels.clear();
    super.unmount();
  }

  @override
  void update(covariant ConsumerStatefulWidget newWidget) {
    super.update(newWidget);
    markNeedsBuild();
  }

  @override
  void performRebuild() {
    _ensureRef();

    // 今回のbuildで参照された provider を計測するためリセット
    _watchedThisBuild.clear();

    // ← ここで「state.build(...)」は呼ばず、フレームワークに任せる
    super.performRebuild();

    // 今回のbuildで参照されなかった購読を解除
    final toRemove = _cancels.keys
        .where((k) => !_watchedThisBuild.contains(k))
        .toList();
    for (final k in toRemove) {
      _cancels.remove(k)?.close();
    }
  }

  WidgetRef _ensureRef() {
    final newContainer = ProviderScope.of(this);
    if (!identical(newContainer, _container)) {
      for (final c in _cancels.values) {
        c.close();
      }
      _cancels.clear();
      _container = newContainer;
      _ref = null;
    }
    _ref ??= _WidgetRefImpl(
      container: _container!,
      onWatch: <S>(ProviderBase<S> provider) {
        final k = provider.key.toString();
        _watchedThisBuild.add(k);
        if (!_cancels.containsKey(k)) {
          final cancel = _container!.listen<S>(provider, (_, _) {
            _markNeedsBuildSafely();
          });
          _cancels[k] = cancel;
        }
      },
    );
    return _ref!;
  }
}

/// ------------------------------------------------------------------
/// WidgetRef 実装
/// ------------------------------------------------------------------
abstract class WidgetRef {
  ProviderContainer get container;

  S watch<S>(ProviderBase<S> provider);
  S read<S>(ProviderBase<S> provider);

  Future<R> invoke<R, S>(Call<R, S> call);

  T scope<T>(Scope<T> token);

  ProviderSubscription<S> listenManual<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  });

  ProviderSubscription<S> listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  });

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
  S read<S>(ProviderBase<S> provider) => container.read(provider);

  @override
  Future<R> invoke<R, S>(Call<R, S> call) => container.invoke(call);

  @override
  T scope<T>(Scope<T> token) => container.getScope(token);

  @override
  ProviderSubscription<S> listenManual<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  }) {
    return container.listen<S>(
      provider,
      listener,
      fireImmediately: fireImmediately,
    );
  }

  @override
  ProviderSubscription<S> listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  }) {
    return listenManual<S>(
      provider,
      listener,
      fireImmediately: fireImmediately,
    );
  }

  @override
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      container.invalidate(provider, keepPrevious: keepPrevious);

  @override
  T refresh<T>(Provider<T> provider) => container.refresh(provider);

  @override
  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => container.refreshValue(provider, keepPrevious: keepPrevious);
}
