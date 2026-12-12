import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';
import 'miniriverpod_core.dart';

/// Builds a widget using a [WidgetRef] tied to the current [ProviderScope].
typedef ConsumerBuilder = Widget Function(BuildContext context, WidgetRef ref);

/// Widget that provides a [ProviderContainer] to descendants.
///
/// When nested inside another [ProviderScope] without an explicit [container],
/// the created container automatically inherits the nearest ancestor container
/// as its [ProviderContainer.parent].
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

  /// Reads the nearest [ProviderContainer] from [context], or `null` if none exists.
  static ProviderContainer? maybeOf(
    BuildContext context, {
    bool listen = true,
  }) {
    final inherited = listen
        ? context.dependOnInheritedWidgetOfExactType<_ProviderScopeInherited>()
        : context.getInheritedWidgetOfExactType<_ProviderScopeInherited>();
    return inherited?.container;
  }

  /// Reads the nearest [ProviderContainer] from the widget tree.
  static ProviderContainer of(BuildContext context, {bool listen = true}) {
    final container = maybeOf(context, listen: listen);
    assert(container != null, 'No ProviderScope found in context');
    return container!;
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
  ProviderContainer? _parent;
  late bool _ownsContainer; // 内部生成かどうか

  @override
  void initState() {
    super.initState();
    _ownsContainer = widget.container == null;
    if (_ownsContainer) {
      _parent = ProviderScope.maybeOf(context, listen: false);
      _container = ProviderContainer(
        parent: _parent,
        overrides: widget.overrides,
        observers: widget.observers,
      );
    } else {
      _container = widget.container!;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextParent = ProviderScope.maybeOf(context, listen: true);
    if (_ownsContainer && !identical(nextParent, _parent)) {
      _container.dispose();
      _parent = nextParent;
      _container = ProviderContainer(
        parent: _parent,
        overrides: widget.overrides,
        observers: widget.observers,
      );
    }
  }

  @override
  void didUpdateWidget(covariant ProviderScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 外部から別の container が渡されたら差し替え
    if (widget.container != null &&
        !identical(widget.container, oldWidget.container)) {
      if (_ownsContainer) {
        _container.dispose();
      }
      _ownsContainer = false;
      _container = widget.container!;
    } else if (widget.container == null && oldWidget.container != null) {
      _ownsContainer = true;
      _parent = ProviderScope.maybeOf(context, listen: false);
      _container = ProviderContainer(
        parent: _parent,
        overrides: widget.overrides,
        observers: widget.observers,
      );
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
/// Internal Widget Subscription Manager (watch / select / build-safe listen)
/// ------------------------------------------------------------------

final class _SelectWatchSlot {
  _SelectWatchSlot(this.sub);
  final ProviderSubscription<dynamic> sub;
}

abstract class _AnyBuildListenSlot {
  ProviderKey get originKey;
  bool get isSelect;
  Type get valueType;
  bool get isClosed;
  bool consumed = false;
  void close();
}

final class _ProviderBuildListenSlot<S> extends _AnyBuildListenSlot {
  _ProviderBuildListenSlot({
    required this.originKey,
    required this.listener,
  });

  @override
  final ProviderKey originKey;

  @override
  bool get isSelect => false;

  @override
  Type get valueType => S;

  void Function(S? previous, S next) listener;
  ProviderSubscription<S>? sub;
  bool _manuallyClosed = false;

  @override
  bool get isClosed => _manuallyClosed || (sub?.closed ?? false);

  void invoke(S? previous, S next) {
    if (isClosed) return;
    listener(previous, next);
  }

  @override
  void close() {
    _manuallyClosed = true;
    sub?.close();
  }
}

final class _SelectBuildListenSlot<S> extends _AnyBuildListenSlot {
  _SelectBuildListenSlot({
    required this.originKey,
    required this.listener,
  });

  @override
  final ProviderKey originKey;

  @override
  bool get isSelect => true;

  @override
  Type get valueType => S;

  void Function(S? previous, S next) listener;
  ProviderSubscription<S>? sub;
  bool _manuallyClosed = false;

  @override
  bool get isClosed => _manuallyClosed || (sub?.closed ?? false);

  void invoke(S? previous, S next) {
    if (isClosed) return;
    listener(previous, next);
  }

  @override
  void close() {
    _manuallyClosed = true;
    sub?.close();
  }
}

final class _WidgetSubscriptionManager {
  _WidgetSubscriptionManager({required this.onMarkNeedsBuild});

  static int activeBuildDepth = 0;

  final void Function() onMarkNeedsBuild;

  // Whole-provider watches keyed by collision-free ProviderKey
  final Map<ProviderKey, ProviderSubscription<dynamic>> _providerWatches = {};
  final Set<ProviderKey> _watchedKeysThisBuild = {};

  // Ordered slots for `.select(...)` watches
  final List<_SelectWatchSlot> _selectWatchSlots = [];
  final List<ProviderSubscription<dynamic>> _retiredSelectSubs = [];
  int _selectWatchCursor = 0;

  // Ordered slots for `ref.listen(...)` called inside `build()`
  List<_AnyBuildListenSlot> _activeListenSlots = [];
  List<_AnyBuildListenSlot> _prevListenSlots = const [];

  // Lifecycle-bound `ref.listen(...)` called outside `build()` (e.g. `initState`)
  final List<ProviderSubscription<dynamic>> _lifecycleListens = [];

  bool _isBuilding = false;
  bool _isUnmounted = false;
  bool get isBuilding => _isBuilding;

  void markUnmounted() {
    _isUnmounted = true;
    disposeAll();
  }

  void beginBuild() {
    if (!_isBuilding) {
      _isBuilding = true;
      activeBuildDepth++;
    }
    _watchedKeysThisBuild.clear();
    _selectWatchCursor = 0;
    _prevListenSlots = _activeListenSlots;
    for (final slot in _prevListenSlots) {
      slot.consumed = false;
    }
    _activeListenSlots = <_AnyBuildListenSlot>[];
  }

  void endBuild() {
    if (_isBuilding) {
      _isBuilding = false;
      if (activeBuildDepth > 0) activeBuildDepth--;
    }

    final toRemove = <ProviderKey>[
      for (final k in _providerWatches.keys)
        if (!_watchedKeysThisBuild.contains(k)) k,
    ];
    for (final k in toRemove) {
      _providerWatches.remove(k)?.close();
    }

    while (_selectWatchSlots.length > _selectWatchCursor) {
      _selectWatchSlots.removeLast().sub.close();
    }
    if (_retiredSelectSubs.isNotEmpty) {
      for (final sub in _retiredSelectSubs) {
        sub.close();
      }
      _retiredSelectSubs.clear();
    }

    for (final slot in _prevListenSlots) {
      if (!slot.consumed) {
        slot.close();
      }
    }
    _prevListenSlots = const [];
  }

  S watch<S>(ProviderContainer container, ProviderListenable<S> target) {
    if (_isUnmounted) {
      throw StateError('Cannot use WidgetRef after widget unmount.');
    }
    if (!_isBuilding) {
      throw StateError(
        'WidgetRef.watch can only be used inside build(). Use ref.read or ref.listen outside build().',
      );
    }
    if (target is ProviderBase<S>) {
      final k = target.key;
      final sub = _providerWatches.putIfAbsent(
        k,
        () => container.listen<S>(target, (_, _) => onMarkNeedsBuild()),
      );
      _watchedKeysThisBuild.add(k);
      // Use the watch's lifetime. A separate read pins a pending .future
      // even after this widget stops watching it.
      return sub.read() as S;
    }

    if (_selectWatchCursor < _selectWatchSlots.length) {
      final existingSub = _selectWatchSlots[_selectWatchCursor].sub;
      if (existingSub is ProviderSubscription<S> &&
          target is ProviderSelect<Object?, S> &&
          target.rebind(existingSub, null, true)) {
        _selectWatchCursor++;
        return existingSub.read();
      }
    }

    // Attach new selective subscription and read its cached snapshot once,
    // deferring old slot closure until endBuild() so autoDispose watcher counts
    // never drop to 0 mid-build even when select order changes.
    final newSub = container.listen<S>(target, (_, _) {
      onMarkNeedsBuild();
    });
    final S value;
    try {
      value = newSub.read();
    } catch (_) {
      newSub.close();
      rethrow;
    }
    if (_selectWatchCursor < _selectWatchSlots.length) {
      final oldSlot = _selectWatchSlots[_selectWatchCursor];
      _selectWatchSlots[_selectWatchCursor] = _SelectWatchSlot(newSub);
      _retiredSelectSubs.add(oldSlot.sub);
    } else {
      _selectWatchSlots.add(_SelectWatchSlot(newSub));
    }
    _selectWatchCursor++;
    return value;
  }

  ProviderSubscription<S> listen<S>(
    ProviderContainer container,
    ProviderListenable<S> target,
    void Function(S? previous, S next) listener, {
    required bool fireImmediately,
  }) {
    if (_isUnmounted) {
      throw StateError('Cannot use WidgetRef after widget unmount.');
    }
    if (!_isBuilding) {
      final sub = container.listen<S>(
        target,
        listener,
        fireImmediately: fireImmediately,
      );
      _lifecycleListens.add(sub);
      return ProviderSubscription<S>(
        () {
          _lifecycleListens.remove(sub);
          sub.close();
        },
        sub.read,
        () => sub.closed,
      );
    }

    final originKey = target.originKey;
    if (target is ProviderBase<S>) {
      _ProviderBuildListenSlot<S>? matchedPrev;
      for (final slot in _prevListenSlots) {
        if (!slot.consumed &&
            !slot.isClosed &&
            !slot.isSelect &&
            slot.valueType == S &&
            slot.originKey == originKey &&
            slot is _ProviderBuildListenSlot<S>) {
          matchedPrev = slot;
          slot.consumed = true;
          break;
        }
      }

      if (matchedPrev != null) {
        matchedPrev.listener = listener;
        _activeListenSlots.add(matchedPrev);
        return ProviderSubscription<S>(
          matchedPrev.close,
          () => matchedPrev!.sub!.read(),
          () => matchedPrev!.isClosed,
        );
      }

      final slot = _ProviderBuildListenSlot<S>(
        originKey: originKey,
        listener: listener,
      );
      slot.sub = container.listen<S>(
        target,
        slot.invoke,
        fireImmediately: fireImmediately,
      );
      _activeListenSlots.add(slot);
      return ProviderSubscription<S>(
        slot.close,
        () => slot.sub!.read(),
        () => slot.isClosed,
      );
    }

    final selectTarget = target as ProviderSelect<Object?, S>;
    _SelectBuildListenSlot<S>? matchedPrev;
    for (final slot in _prevListenSlots) {
      if (!slot.consumed &&
          !slot.isClosed &&
          slot.isSelect &&
          slot.valueType == S &&
          slot.originKey == originKey &&
          slot is _SelectBuildListenSlot<S>) {
        final oldSub = slot.sub;
        if (oldSub != null && selectTarget.rebind(oldSub)) {
          matchedPrev = slot;
          slot.consumed = true;
          break;
        }
      }
    }

    if (matchedPrev != null) {
      matchedPrev.listener = listener;
      _activeListenSlots.add(matchedPrev);
      return ProviderSubscription<S>(
        matchedPrev.close,
        () => matchedPrev!.sub!.read(),
        () => matchedPrev!.isClosed,
      );
    }

    final slot = _SelectBuildListenSlot<S>(
      originKey: originKey,
      listener: listener,
    );
    slot.sub = container.listen<S>(
      target,
      slot.invoke,
      fireImmediately: fireImmediately,
    );
    _activeListenSlots.add(slot);
    return ProviderSubscription<S>(
      slot.close,
      () => slot.sub!.read(),
      () => slot.isClosed,
    );
  }

  void disposeAll() {
    if (_isBuilding) {
      _isBuilding = false;
      if (activeBuildDepth > 0) activeBuildDepth--;
    }

    for (final sub in _providerWatches.values) {
      sub.close();
    }
    _providerWatches.clear();
    _watchedKeysThisBuild.clear();

    for (final slot in _selectWatchSlots) {
      slot.sub.close();
    }
    _selectWatchSlots.clear();
    _selectWatchCursor = 0;

    for (final sub in _retiredSelectSubs) {
      sub.close();
    }
    _retiredSelectSubs.clear();

    for (final slot in _activeListenSlots) {
      slot.close();
    }
    _activeListenSlots = [];

    for (final slot in _prevListenSlots) {
      if (!slot.consumed) {
        slot.close();
      }
    }
    _prevListenSlots = const [];

    for (final sub in _lifecycleListens) {
      sub.close();
    }
    _lifecycleListens.clear();
  }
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
  late final _WidgetSubscriptionManager _subs = _WidgetSubscriptionManager(
    onMarkNeedsBuild: _markNeedsBuildSafely,
  );

  bool _rebuildScheduled = false; // 再描画の二重スケジュール防止

  /// Marks dirty immediately when idle, or schedules rebuild post-frame if inside a frame.
  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        _WidgetSubscriptionManager.activeBuildDepth == 0 &&
        !(context.owner?.debugBuilding ?? false) &&
        !_subs.isBuilding) {
      setState(() {});
      return;
    }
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
      _subs.disposeAll();
      _container = next;
    }
  }

  @override
  void dispose() {
    _subs.markUnmounted();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final container = _container ?? ProviderScope.of(context);
    _container = container;

    final ref = _WidgetRefImpl(
      container: container,
      subs: _subs,
    );

    _subs.beginBuild();
    try {
      return widget.builder(context, ref);
    } finally {
      _subs.endBuild();
    }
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
  late final _WidgetSubscriptionManager _subs = _WidgetSubscriptionManager(
    onMarkNeedsBuild: _markNeedsBuildSafely,
  );

  bool _rebuildScheduled = false;

  void _markNeedsBuildSafely() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        _WidgetSubscriptionManager.activeBuildDepth == 0 &&
        !(owner?.debugBuilding ?? false) &&
        !_subs.isBuilding) {
      markNeedsBuild();
      return;
    }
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
    _subs.markUnmounted();
    super.unmount();
  }

  @override
  /// Triggers a rebuild when the widget configuration changes.
  void update(covariant ConsumerWidget newWidget) {
    super.update(newWidget);
    assert(widget == newWidget);
    rebuild(force: true);
  }

  @override
  /// Builds with a fresh [WidgetRef] and tracks watched providers.
  Widget build() {
    // Inherited を取得（依存関係を張るため build 内で取得）
    final next = ProviderScope.of(this);
    if (!identical(_container, next)) {
      _subs.disposeAll();
      _container = next;
    }

    final ref = _WidgetRefImpl(
      container: _container!,
      subs: _subs,
    );

    final w = widget as ConsumerWidget;
    _subs.beginBuild();
    try {
      return w.build(this, ref);
    } finally {
      _subs.endBuild();
    }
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
  /// Returns the [WidgetRef] scoped to this element (safe in `initState`, `build`, and callbacks).
  WidgetRef get ref =>
      (context as ConsumerStatefulElement)._ensureRef(listen: false);
}

/// Element that injects a [WidgetRef] into [ConsumerState].
class ConsumerStatefulElement extends StatefulElement {
  /// Creates an element for a [ConsumerStatefulWidget].
  ConsumerStatefulElement(ConsumerStatefulWidget super.widget);

  ProviderContainer? _container;
  WidgetRef? _ref;
  late final _WidgetSubscriptionManager _subs = _WidgetSubscriptionManager(
    onMarkNeedsBuild: _markNeedsBuildSafely,
  );

  bool _rebuildScheduled = false;
  bool _isActive = true;
  bool _needsContainerCheck = true;

  void _markNeedsBuildSafely() {
    if (!mounted || !_isActive) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle &&
        _WidgetSubscriptionManager.activeBuildDepth == 0 &&
        !(owner?.debugBuilding ?? false) &&
        !_subs.isBuilding) {
      markNeedsBuild();
      return;
    }
    if (_rebuildScheduled) return;
    _rebuildScheduled = true;
    if (!SchedulerBinding.instance.hasScheduledFrame) {
      WidgetsBinding.instance.scheduleFrame();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isActive) {
        _rebuildScheduled = false;
        return;
      }
      _rebuildScheduled = false;
      // Element の再描画要求（State.setState は使わない）
      markNeedsBuild();
    });
  }

  @override
  /// Marks container lookup dirty when inherited [ProviderScope] changes before [State.didUpdateWidget].
  void didChangeDependencies() {
    _needsContainerCheck = true;
    super.didChangeDependencies();
  }

  @override
  /// Marks the element active again after reparenting so scope changes are re-checked.
  void activate() {
    _isActive = true;
    _needsContainerCheck = true;
    super.activate();
  }

  @override
  /// Marks the element inactive before [State.deactivate] runs so [ConsumerState.ref] avoids unsafe ancestor lookups.
  void deactivate() {
    _isActive = false;
    super.deactivate();
  }

  @override
  /// Releases provider subscriptions when the element is removed.
  void unmount() {
    _isActive = false;
    _subs.markUnmounted();
    super.unmount();
  }

  @override
  /// Ensures the ref exists and tracks the nearest scope before rebuild.
  void performRebuild() {
    _ensureRef(listen: true);
    super.performRebuild();
  }

  @override
  /// Builds [ConsumerState] while tracking watched and build-listened providers.
  Widget build() {
    _subs.beginBuild();
    try {
      return super.build();
    } finally {
      _subs.endBuild();
    }
  }

  WidgetRef _ensureRef({required bool listen}) {
    if ((!mounted || !_isActive) && _ref != null) {
      return _ref!;
    }
    if (!mounted || !_isActive) {
      throw StateError(
        'Cannot access WidgetRef while ConsumerStatefulElement is inactive or unmounted.',
      );
    }
    if (!listen && !_needsContainerCheck && _ref != null) {
      return _ref!;
    }
    final newContainer = ProviderScope.of(this, listen: listen);
    _needsContainerCheck = false;
    if (!identical(newContainer, _container)) {
      _subs.disposeAll();
      _container = newContainer;
      _ref = null;
    }
    _ref ??= _WidgetRefImpl(
      container: _container!,
      subs: _subs,
    );
    return _ref!;
  }
}

/// ------------------------------------------------------------------
/// WidgetRef API
/// ------------------------------------------------------------------
/// Public API for reading, watching, and listening to providers in widgets.
abstract class WidgetRef {
  /// The current [ProviderContainer].
  ProviderContainer get container;

  /// Watches [provider] (or a `.select(...)` slice) and rebuilds when it changes.
  S watch<S>(ProviderListenable<S> provider);
  /// Reads the current value of [provider] (or a `.select(...)` slice) without subscribing.
  S read<S>(ProviderListenable<S> provider);

  /// Invokes a mutation call in this container.
  Future<R> invoke<R, S>(Call<R, S> call);

  /// Reads a scoped value from the nearest [ProviderScope] (or ancestor scopes).
  T scope<T>(Scope<T> token);

  /// Listens to [provider] without tying the subscription to widget rebuilds or unmount.
  /// The caller is responsible for closing the returned [ProviderSubscription].
  ProviderSubscription<S> listenManual<S>(
    ProviderListenable<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  });

  /// Safely listens to [provider] (or a `.select(...)` slice) for the widget's lifecycle.
  ///
  /// Safe to call directly inside `build()` without duplicate subscriptions across rebuilds,
  /// and automatically cancelled when the widget unmounts (or when removed from `build()`).
  ProviderSubscription<S> listen<S>(
    ProviderListenable<S> provider,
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
    required _WidgetSubscriptionManager subs,
  }) : _subs = subs;

  @override
  final ProviderContainer container;

  final _WidgetSubscriptionManager _subs;

  @override
  S watch<S>(ProviderListenable<S> provider) =>
      _subs.watch<S>(container, provider);

  @override
  S read<S>(ProviderListenable<S> provider) => container.read<S>(provider);

  @override
  Future<R> invoke<R, S>(Call<R, S> call) => container.invoke(call);

  @override
  T scope<T>(Scope<T> token) => container.getScope(token);

  @override
  ProviderSubscription<S> listenManual<S>(
    ProviderListenable<S> provider,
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
    ProviderListenable<S> provider,
    void Function(S? previous, S next) listener, {
    bool fireImmediately = false,
  }) {
    return _subs.listen<S>(
      container,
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
