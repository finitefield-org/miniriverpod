import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'miniriverpod_core.dart';

/// Builds a widget using a [WidgetRef] tied to the current [ProviderScope].
typedef ConsumerBuilder = Widget Function(BuildContext context, WidgetRef ref);

/// Root widget that provides a [ProviderContainer] to descendants.
class ProviderScope extends StatefulWidget {
  /// Creates a scope with an optional external [ProviderContainer].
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

  /// Reads the nearest [ProviderContainer] from the widget tree.
  static ProviderContainer of(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_ProviderScopeInherited>();
    assert(inherited != null, 'No ProviderScope found in context');
    return inherited!.container;
  }

  @override
  /// Creates the state that manages the container lifecycle.
  State<ProviderScope> createState() => _ProviderScopeState();
}

/// Provider scope that always uses the given [ProviderContainer].
class UncontrolledProviderScope extends StatefulWidget {
  /// Creates a scope that does not own or dispose its container.
  const UncontrolledProviderScope({
    super.key,
    required this.container,
    required this.child,
  });

  final ProviderContainer container;
  final Widget child;

  @override
  /// Creates the state that exposes the provided container.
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
/// Consumer (stateful wrapper).
/// Injects a [WidgetRef] into [builder] and rebuilds on watched changes.
/// ------------------------------------------------------------------
/// Widget that rebuilds when watched providers change.
class Consumer extends StatefulWidget {
  /// Creates a consumer that uses [builder] to build its child.
  const Consumer({super.key, required this.builder});
  final ConsumerBuilder builder;

  @override
  /// Creates the state that manages provider subscriptions.
  State<Consumer> createState() => _ConsumerState();
}

class _ConsumerState extends State<Consumer> {
  ProviderContainer? _container;

  // key文字列 -> 解除関数
  final Map<String, ProviderSubscription<dynamic>> _cancels = {};
  final Set<String> _watchedThisBuild = {};

  bool _rebuildScheduled = false; // 再描画の二重スケジュール防止

  /// Schedules rebuild after the current frame.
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
/// ConsumerWidget (Riverpod-compatible build signature).
/// Uses a custom Element to inject a [WidgetRef].
/// ------------------------------------------------------------------
/// Base class for widgets that need a [WidgetRef] in [build].
abstract class ConsumerWidget extends Widget {
  /// Creates a consumer widget.
  const ConsumerWidget({super.key});

  /// Builds the widget with a [WidgetRef] scoped to the nearest container.
  @protected
  Widget build(BuildContext context, WidgetRef ref);

  @override
  /// Creates the custom element that wires provider subscriptions.
  ConsumerWidgetElement createElement() => ConsumerWidgetElement(this);
}

/// Element that drives [ConsumerWidget] rebuilds via provider updates.
class ConsumerWidgetElement extends ComponentElement {
  /// Creates an element for a [ConsumerWidget].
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
  /// Releases provider subscriptions when the element is removed.
  void unmount() {
    for (final c in _cancels.values) {
      c.close();
    }
    _cancels.clear();
    super.unmount();
  }

  @override
  /// Triggers a rebuild when the widget configuration changes.
  void update(covariant ConsumerWidget newWidget) {
    super.update(newWidget);
    markNeedsBuild();
  }

  @override
  /// Builds with a fresh [WidgetRef] and tracks watched providers.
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
/// ConsumerStatefulWidget / ConsumerState (Riverpod-compatible).
/// The element injects a [WidgetRef] and manages subscriptions.
/// ------------------------------------------------------------------
/// Base class for stateful widgets that need a [WidgetRef].
abstract class ConsumerStatefulWidget extends StatefulWidget {
  /// Creates a consumer stateful widget.
  const ConsumerStatefulWidget({super.key});

  @override
  /// Creates the custom element that injects a [WidgetRef].
  ConsumerStatefulElement createElement() => ConsumerStatefulElement(this);
}

/// State base class that exposes [ref] for provider access.
abstract class ConsumerState<T extends ConsumerStatefulWidget>
    extends State<T> {
  /// Returns the [WidgetRef] scoped to this element.
  WidgetRef get ref => (context as ConsumerStatefulElement)._ensureRef();
}

/// Element that injects a [WidgetRef] into [ConsumerState].
class ConsumerStatefulElement extends StatefulElement {
  /// Creates an element for a [ConsumerStatefulWidget].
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
  /// Releases provider subscriptions when the element is removed.
  void unmount() {
    for (final c in _cancels.values) {
      c.close();
    }
    _cancels.clear();
    super.unmount();
  }

  @override
  /// Marks the element for rebuild when the widget updates.
  void update(covariant ConsumerStatefulWidget newWidget) {
    super.update(newWidget);
    markNeedsBuild();
  }

  @override
  /// Ensures the ref exists and tracks watched providers for this rebuild.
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
/// WidgetRef API
/// ------------------------------------------------------------------
/// Public API for reading and watching providers in widgets.
abstract class WidgetRef {
  /// The current [ProviderContainer].
  ProviderContainer get container;

  /// Watches [provider] and rebuilds when it changes.
  S watch<S>(ProviderBase<S> provider);
  /// Reads the current value of [provider] without subscribing.
  S read<S>(ProviderBase<S> provider);

  /// Invokes a mutation call in this container.
  Future<R> invoke<R, S>(Call<R, S> call);

  /// Reads a scoped value from the nearest [ProviderScope].
  T scope<T>(Scope<T> token);

  /// Listens to [provider] without tying the subscription to rebuilds.
  ProviderSubscription<S> listenManual<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  });

  /// Listens to [provider] changes and returns a subscription handle.
  ProviderSubscription<S> listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  });

  /// Invalidates [provider] and optionally keeps previous values.
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true});
  /// Rebuilds a synchronous [Provider] and returns its new value.
  T refresh<T>(Provider<T> provider);
  /// Rebuilds an async [AsyncProvider] and returns its new future value.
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
