// ignore_for_file: unnecessary_this, unnecessary_cast

import 'dart:async';

/// ------------------------------
/// AsyncValue`<T>`
/// ------------------------------

sealed class AsyncValue<T> {
  const AsyncValue();

  bool get isLoading => this is AsyncLoading<T>;
  bool get hasError => this is AsyncError<T>;

  T? get valueOrNull => switch (this) {
    AsyncData<T>(:final value) => value,
    _ => null,
  };

  T? get value => switch (this) {
    AsyncData<T>(:final value) => value,
    AsyncLoading<T>(:final previous) => previous,
    AsyncError<T>(:final previous) => previous,
  };

  AsyncData<T>? get asData => this is AsyncData<T> ? this as AsyncData<T> : null;

  AsyncError<T>? get asError =>
      this is AsyncError<T> ? this as AsyncError<T> : null;

  Object? get error => switch (this) {
    AsyncError<T>(:final error) => error,
    _ => null,
  };

  StackTrace? get stackTrace => switch (this) {
    AsyncError<T>(:final stack) => stack,
    _ => null,
  };

  T get requireValue {
    final value = valueOrNull;
    if (value == null) {
      throw StateError('AsyncValue does not contain data');
    }
    return value;
  }

  static AsyncValue<T> data<T>(T value) => AsyncData<T>(value);
}

final class AsyncLoading<T> extends AsyncValue<T> {
  const AsyncLoading({this.previous});
  final T? previous;

  @override
  String toString() => 'AsyncLoading(previous: $previous)';
}

final class AsyncData<T> extends AsyncValue<T> {
  const AsyncData(this.value, {this.isRefreshing = false});
  @override
  final T value;
  final bool isRefreshing;

  @override
  String toString() => 'AsyncData(value: $value, refreshing: $isRefreshing)';
}

final class AsyncError<T> extends AsyncValue<T> {
  const AsyncError(this.error, this.stack, {this.previous});
  @override
  final Object error;
  final StackTrace stack;
  final T? previous;

  @override
  String toString() => 'AsyncError(error: $error)';
}

/// ------------------------------
/// ProviderKey = (type + args)
/// ------------------------------

final class ProviderKey {
  ProviderKey(this.type, this.argsHash);
  final String type;
  final int argsHash;

  @override
  bool operator ==(Object other) =>
      other is ProviderKey && other.type == type && other.argsHash == argsHash;

  @override
  int get hashCode => Object.hash(type, argsHash);

  @override
  String toString() => 'ProviderKey($type#$argsHash)';
}

int _hashArgs(Object? args) {
  if (args == null) return 0;
  if (args is List) return Object.hashAll(args.map(_hashArgs));
  if (args is Map) {
    final entries = args.entries.toList()
      ..sort((a, b) => a.key.toString().compareTo(b.key.toString()));
    return Object.hashAll(
      entries.map((e) => Object.hash(_hashArgs(e.key), _hashArgs(e.value))),
    );
  }
  if (args is Record) {
    // Record fields are not introspectable, so only normalize positional fields.
    // Named fields fall back to Record.hashCode (type includes names).
    final typeName = args.runtimeType.toString();
    if (typeName.contains('{')) {
      return args.hashCode;
    }
    final positional = _recordPositionalValues(args);
    if (positional.isEmpty) {
      return args.hashCode;
    }
    return Object.hashAll(positional.map(_hashArgs));
  }
  return args.hashCode;
}

List<Object?> _recordPositionalValues(Record record) {
  final values = <Object?>[];
  final dyn = record as dynamic;
  for (var i = 1; i <= 12; i++) {
    try {
      values.add(_recordFieldAt(dyn, i));
    } on NoSuchMethodError {
      break;
    }
  }
  return values;
}

Object? _recordFieldAt(dynamic record, int index) {
  switch (index) {
    case 1:
      return record.$1;
    case 2:
      return record.$2;
    case 3:
      return record.$3;
    case 4:
      return record.$4;
    case 5:
      return record.$5;
    case 6:
      return record.$6;
    case 7:
      return record.$7;
    case 8:
      return record.$8;
    case 9:
      return record.$9;
    case 10:
      return record.$10;
    case 11:
      return record.$11;
    case 12:
      return record.$12;
    default:
      throw NoSuchMethodError.withInvocation(
        record,
        Invocation.getter(Symbol(r'$index')),
      );
  }
}

/// ------------------------------
/// ProviderBase`<State>`
/// ------------------------------

abstract class ProviderBase<State> {
  const ProviderBase();

  /// familyの等価性材料（==相当）。必要に応じてoverride。
  Record? get args => null;

  /// デバッグ名（Riverpod互換）。
  String? get name => null;

  /// 引数（Riverpod互換）。
  Object? get argument => args;

  /// args+型名からKeyを生成
  ProviderKey get key =>
      ProviderKey(runtimeType.toString(), _hashArgs(args ?? this));

  /// 未購読で自動破棄するか
  bool get autoDispose => false;

  /// 自動破棄の遅延
  Duration get autoDisposeDelay => Duration.zero;

  @override
  String toString() => '$runtimeType(args: $args)';
}

abstract class ProviderObserver {
  void didAddProvider(ProviderObserverContext context, Object? value) {}
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {}
  void didDisposeProvider(ProviderObserverContext context) {}
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {}
}

final class ProviderObserverContext {
  ProviderObserverContext(this.provider);
  final ProviderBase<dynamic> provider;
}

final class ProviderSubscription<T> {
  ProviderSubscription(this._cancel);
  final void Function() _cancel;

  void close() => _cancel();
}

extension ProviderOverrideCompat<S, P extends ProviderBase<S>> on P {
  Provider<P> get notifier => _NotifierProvider<P, S>(this, key);

  ProviderOverride<S> overrideWith(dynamic override) {
    if (override is ProviderBase<S>) {
      return ProviderOverride<S>(this, override);
    }
    if (override is ProviderBase<S> Function()) {
      return ProviderOverride<S>(this, override());
    }
    if (this is AsyncProvider) {
      if (override is FutureOr<dynamic> Function(Ref<AsyncValue<dynamic>>)) {
        return ProviderOverride<S>(
          this,
          AsyncProvider<dynamic>(
            (ref) => override(ref),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ) as ProviderBase<S>,
        );
      }
      if (override is FutureOr<dynamic> Function()) {
        return ProviderOverride<S>(
          this,
          AsyncProvider<dynamic>(
            (_) => override(),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ) as ProviderBase<S>,
        );
      }
    }
    if (override is S Function(Ref<S> ref)) {
      if (this is Provider<S>) {
        return ProviderOverride<S>(
          this,
          Provider<S>(
            (ref) => override(ref),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ),
        );
      }
      if (this is AsyncProvider) {
        return ProviderOverride<S>(
          this,
          Provider<S>(
            (ref) => override(ref),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ),
        );
      }
    }
    if (override is S Function()) {
      if (this is Provider<S>) {
        return ProviderOverride<S>(
          this,
          Provider<S>(
            (_) => override(),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ),
        );
      }
      if (this is AsyncProvider) {
        return ProviderOverride<S>(
          this,
          Provider<S>(
            (_) => override(),
            autoDispose: autoDispose,
            autoDisposeDelay: autoDisposeDelay,
          ),
        );
      }
    }
    throw ArgumentError('Unsupported override for $runtimeType');
  }

  ProviderOverride<S> overrideWithValue(S value) {
    return overrideWith((_) => value);
  }

  ProviderOverride<S> overrideWithBuild(
    S Function(Ref<S> ref, P notifier) builder,
  ) {
    return overrideWith((ref) => builder(ref, this));
  }
}

extension AsyncProviderOverrideCompat<T> on AsyncProvider<T> {
  ProviderOverride<AsyncValue<T>> overrideWith(dynamic override) {
    if (override is ProviderBase<AsyncValue<T>>) {
      return ProviderOverride<AsyncValue<T>>(this, override);
    }
    if (override is ProviderBase<AsyncValue<T>> Function()) {
      return ProviderOverride<AsyncValue<T>>(this, override());
    }
    if (override is FutureOr<T> Function(Ref<AsyncValue<T>>)) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        AsyncProvider<T>(
          (ref) => override(ref),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
        ),
      );
    }
    if (override is FutureOr<T> Function()) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        AsyncProvider<T>(
          (_) => override(),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
        ),
      );
    }
    throw ArgumentError('Unsupported override for $runtimeType');
  }

  ProviderOverride<AsyncValue<T>> overrideWithValue(AsyncValue<T> value) {
    return ProviderOverride<AsyncValue<T>>(
      this,
      Provider<AsyncValue<T>>(
        (_) => value,
        autoDispose: autoDispose,
        autoDisposeDelay: autoDisposeDelay,
      ),
    );
  }

  ProviderOverride<AsyncValue<T>> overrideWithBuild(
    AsyncValue<T> Function(Ref<AsyncValue<T>> ref, AsyncProvider<T> notifier)
        builder,
  ) {
    return ProviderOverride<AsyncValue<T>>(
      this,
      Provider<AsyncValue<T>>(
        (ref) => builder(ref, this),
        autoDispose: autoDispose,
        autoDisposeDelay: autoDisposeDelay,
      ),
    );
  }
}

final class _NotifierProvider<P extends ProviderBase<S>, S> extends Provider<P> {
  _NotifierProvider(this._origin, this._originKey)
      : super.args((_originKey.type, _originKey.argsHash));

  final P _origin;
  final ProviderKey _originKey;

  @override
  P build(Ref<P> ref) {
    ref.container._ensureNode(_origin);
    final provider = ref.container._providers[_originKey];
    if (provider is P) {
      return provider;
    }
    return _origin;
  }
}

/// ------------------------------
/// Provider`<T>`（同期）
/// ------------------------------
class Provider<T> extends ProviderBase<T> {
  /// Riverpod互換: Provider((ref) => value, autoDispose: ...)
  Provider(
    T Function(Ref<T> ref) builder, {
    bool autoDispose = false,
    Duration autoDisposeDelay = Duration.zero,
    String? name,
  }) : _builder = builder,
       _autoDispose = autoDispose,
       _autoDisposeDelay = autoDisposeDelay,
       _name = name,
       _args = null;

  /// サブクラス用: `class X extends Provider<T>`
  Provider.args(
    this._args, {
    bool autoDispose = false,
    Duration autoDisposeDelay = Duration.zero,
    String? name,
  }) : _builder = null,
       _autoDispose = autoDispose,
       _autoDisposeDelay = autoDisposeDelay,
       _name = name;

  final T Function(Ref<T> ref)? _builder;
  final bool _autoDispose;
  final Duration _autoDisposeDelay;
  final String? _name;
  final Record? _args;

  @override
  Record? get args => _args;

  @override
  bool get autoDispose => _autoDispose || super.autoDispose;

  @override
  Duration get autoDisposeDelay => _autoDisposeDelay;

  @override
  String? get name => _name ?? super.name;

  T _buildWithCore(_RefCore core) => build(Ref<T>._(core));

  T build(Ref<T> ref) {
    final b = _builder;
    if (b == null) {
      throw UnimplementedError(
        'Override build(ref) in your subclass, or use Provider((ref) => ...).',
      );
    }
    return b(ref);
  }

  // --- mutation helpers ---
  Call<R, T> run<R>(Future<R> Function(Ref<T> ref) body) =>
      _RunCall<R, T>(this, body, (container) => container.read<T>(this));

  MutationToken<R> mutation<R>([Symbol? symbol]) => MutationToken<R>(
    owner: this,
    symbol: symbol ?? Symbol('$runtimeType#${R.runtimeType}'),
  );

  Call<R, T> mutate<R>(
    MutationToken<R> token,
    Future<R> Function(Ref<T> ref) body, {
    Concurrency concurrency = Concurrency.concurrent,
  }) => _MutateCall<R, T>(
    this,
    token,
    body,
    concurrency: concurrency,
    ensureOwner: (container) => container.read<T>(this),
  );
}

/// ------------------------------
/// AsyncProvider`<T>`（非同期）
/// Future/Stream統合: buildAsyncはFutureOr`<T>`, ref.emit(stream)でStream結合
/// ------------------------------
class _FutureProvider<T> extends Provider<Future<T>> {
  _FutureProvider(this._origin)
      : super.args(
          (_origin.key.type, _origin.key.argsHash),
          autoDispose: true,
        );

  final AsyncProvider<T> _origin;

  @override
  Future<T> build(Ref<Future<T>> ref) {
    final av = ref.watch(_origin);
    if (av case AsyncData<T>(:final value, :final isRefreshing)
        when !isRefreshing) {
      return Future<T>.value(value);
    }

    final comp = Completer<T>();
    // Prevent unhandled errors when this future is stored without listeners.
    unawaited(comp.future.then((_) {}, onError: (_, _) {}));
    final cancel = ref.container.listen<AsyncValue<T>>(_origin, (_, next) {
      switch (next) {
        case AsyncData<T>(:final value, :final isRefreshing)
            when !isRefreshing:
          if (!comp.isCompleted) comp.complete(value);
        case AsyncError<T>(:final error, :final stack):
          if (!comp.isCompleted) comp.completeError(error, stack);
        default:
          break;
      }
    });
    if (av case AsyncError<T>(:final error, :final stack)) {
      if (!comp.isCompleted) comp.completeError(error, stack);
    }
    unawaited(
      comp.future.whenComplete(cancel.close).then((_) {}, onError: (_, _) {}),
    );
    return comp.future;
  }
}

class AsyncProvider<T> extends ProviderBase<AsyncValue<T>> {
  /// Riverpod互換: AsyncProvider((ref) async => value, autoDispose: ...)
  AsyncProvider(
    FutureOr<T> Function(Ref<AsyncValue<T>> ref) builder, {
    bool autoDispose = false,
    Duration autoDisposeDelay = Duration.zero,
    String? name,
  }) : _builder = builder,
       _autoDispose = autoDispose,
       _autoDisposeDelay = autoDisposeDelay,
       _name = name,
       _args = null;

  /// サブクラス用: `class Y extends AsyncProvider<T>`
  AsyncProvider.args(
    this._args, {
    bool autoDispose = false,
    Duration autoDisposeDelay = Duration.zero,
    String? name,
  }) : _builder = null,
       _autoDispose = autoDispose,
       _autoDisposeDelay = autoDisposeDelay,
       _name = name;

  final FutureOr<T> Function(Ref<AsyncValue<T>> ref)? _builder;
  final bool _autoDispose;
  final Duration _autoDisposeDelay;
  final String? _name;
  final Record? _args;

  @override
  Record? get args => _args;

  @override
  bool get autoDispose => _autoDispose || super.autoDispose;

  @override
  Duration get autoDisposeDelay => _autoDisposeDelay;

  @override
  String? get name => _name ?? super.name;

  FutureOr<T> _buildWithCore(_RefCore core) =>
      build(Ref<AsyncValue<T>>._(core));

  FutureOr<T> build(Ref<AsyncValue<T>> ref) {
    final b = _builder;
    if (b == null) {
      throw UnimplementedError(
        'Override buildAsync(ref) in your subclass, or use AsyncProvider((ref) async => ...).',
      );
    }
    return b(ref);
  }

  /// `ref.watch(p.future)` 相当のセレクタProvider
  Provider<Future<T>> get future => _FutureProvider<T>(this);

  // --- 正しい T で AsyncValue<T> を生成するためのヘルパ ---
  AsyncValue<T> makeLoading([T? previous]) =>
      AsyncLoading<T>(previous: previous);
  AsyncValue<T> makeData(T value) => AsyncData<T>(value);
  AsyncValue<T> makeRefreshing(T value) =>
      AsyncData<T>(value, isRefreshing: true);
  AsyncValue<T> makeError(Object e, StackTrace st, [T? previous]) =>
      AsyncError<T>(e, st, previous: previous);

  // --- mutation helpers ---
  Call<R, AsyncValue<T>> run<R>(
    Future<R> Function(Ref<AsyncValue<T>> ref) body,
  ) => _RunCall<R, AsyncValue<T>>(
    this,
    body,
    (container) => container.read<AsyncValue<T>>(this),
  );

  MutationToken<R> mutation<R>([Symbol? symbol]) => MutationToken<R>(
    owner: this,
    symbol: symbol ?? Symbol('$runtimeType#${R.runtimeType}'),
  );

  Call<R, AsyncValue<T>> mutate<R>(
    MutationToken<R> token,
    Future<R> Function(Ref<AsyncValue<T>> ref) body, {
    Concurrency concurrency = Concurrency.concurrent,
  }) => _MutateCall<R, AsyncValue<T>>(
    this,
    token,
    body,
    concurrency: concurrency,
    ensureOwner: (container) => container.read<AsyncValue<T>>(this),
  );
}

/// ------------------------------
/// Mutation primitives + Concurrency
/// ------------------------------

/// Concurrency ポリシー
enum Concurrency {
  /// 同時実行（既定）
  concurrent,

  /// 直列実行（FIFO）
  queue,

  /// 最新のみ有効（前の実行はキャンセル扱い）
  restart,

  /// 実行中なら新規を破棄
  dropLatest,
}

sealed class MutationState<T> {
  const MutationState();
}

final class IdleMutationState<T> extends MutationState<T> {
  const IdleMutationState();
  @override
  String toString() => 'Idle';
}

final class PendingMutationState<T> extends MutationState<T> {
  PendingMutationState();
  @override
  String toString() => 'Pending';
}

final class SuccessMutationState<T> extends MutationState<T> {
  SuccessMutationState(this.value);
  final T value;
  @override
  String toString() => 'Success';
}

final class ErrorMutationState<T> extends MutationState<T> {
  ErrorMutationState(this.error, this.stack);
  final Object error;
  final StackTrace stack;
  @override
  String toString() => 'Error($error)';
}

/// 破棄・キャンセル用の例外（UIで message を見たい場合に使えます）
class DroppedMutation implements Exception {
  DroppedMutation([this.reason = '']);
  final String reason;
  @override
  String toString() => 'DroppedMutation($reason)';
}

class CancelledMutation implements Exception {
  CancelledMutation([this.reason = '']);
  final String reason;
  @override
  String toString() => 'CancelledMutation($reason)';
}

/// MutationTokenをProvider化して `ref.watch(token)` を可能にする
final class MutationToken<T> extends ProviderBase<MutationState<T>> {
  const MutationToken({required this.owner, required this.symbol});
  final ProviderBase<dynamic> owner;
  final Symbol symbol;

  @override
  Record? get args => (owner.key.toString(), symbol);

  @override
  bool get autoDispose => true; // トークンは未購読なら破棄してよい

  // 追加: 正しい型 T で初期状態を生成
  MutationState<T> initialState() => IdleMutationState<T>();
}

abstract class Call<R, State> {
  ProviderBase<State> get owner;
  Future<R> Function(Ref<State> ref) get body;
  MutationToken<R>? get token;
  Concurrency get concurrency;
  void ensureOwner(ProviderContainer container);
}

final class _RunCall<R, State> implements Call<R, State> {
  _RunCall(this.owner, this.body, this._ensureOwner);
  @override
  final ProviderBase<State> owner;
  @override
  final Future<R> Function(Ref<State> ref) body;
  final void Function(ProviderContainer container) _ensureOwner;
  @override
  MutationToken<R>? get token => null;
  @override
  Concurrency get concurrency => Concurrency.concurrent;
  @override
  void ensureOwner(ProviderContainer container) => _ensureOwner(container);
}

final class _MutateCall<R, State> implements Call<R, State> {
  _MutateCall(
    this.owner,
    this.token,
    this.body, {
    this.concurrency = Concurrency.concurrent,
    required void Function(ProviderContainer container) ensureOwner,
  }) : _ensureOwner = ensureOwner;
  @override
  final ProviderBase<State> owner;
  @override
  final MutationToken<R> token;
  @override
  final Future<R> Function(Ref<State> ref) body;
  @override
  final Concurrency concurrency;
  final void Function(ProviderContainer container) _ensureOwner;
  @override
  void ensureOwner(ProviderContainer container) => _ensureOwner(container);
}

/// ------------------------------
/// Override（Scope/Provider 共通）
/// ------------------------------

abstract class Override {
  const Override();
}

/// ------------------------------
/// Scope（UIでのfallback注入用のトークン）
/// ------------------------------

final class Scope<T> {
  const Scope.required([this.debugName]);
  final String? debugName;

  ScopeOverride<T> overrideWithValue(T value) => ScopeOverride<T>(this, value);
}

final class ScopeOverride<T> extends Override {
  const ScopeOverride(this.scope, this.value);
  final Scope<T> scope;
  final T value;
}

final class ProviderOverride<T> extends Override {
  const ProviderOverride(this.origin, this.override);
  final ProviderBase<T> origin;
  final ProviderBase<T> override;
}

/// ------------------------------
/// 内部ノード（コンテナ保持）
/// ------------------------------

abstract class _Node<State> {
  _Node(this.key, {required this.autoDispose, required this.autoDisposeDelay});
  final ProviderKey key;

  State get state;
  set state(State s);

  // --- autoDispose 管理 ---
  final bool autoDispose;
  final Duration autoDisposeDelay;
  int _watchers = 0;
  int _keeps = 0;
  Timer? _disposeTimer;

  // --- Ref lifecycle tracking ---
  final List<_RefLifecycle> _refLifecycles = [];

  void _cancelDisposeTimer() {
    _disposeTimer?.cancel();
    _disposeTimer = null;
  }

  void addWatcher(ProviderContainer c) {
    _watchers++;
    _cancelDisposeTimer();
  }

  void removeWatcher(ProviderContainer c) {
    if (_watchers > 0) _watchers--;
    _maybeScheduleDispose(c);
  }

  KeepAliveLink keepAlive(ProviderContainer c) {
    _keeps++;
    _cancelDisposeTimer();
    return KeepAliveLink._(() {
      if (_keeps > 0) _keeps--;
      _maybeScheduleDispose(c);
    });
  }

  void _maybeScheduleDispose(ProviderContainer c) {
    if (!autoDispose) return;
    if (_watchers == 0 && _keeps == 0) {
      if (_disposeTimer != null) return;
      final delay = autoDisposeDelay;
      _disposeTimer = Timer(delay, () {
        if (_watchers == 0 && _keeps == 0) {
          c._disposeNode(key);
        }
      });
    }
  }

  void scheduleDisposeIfNeeded(ProviderContainer c) {
    _maybeScheduleDispose(c);
  }

  // --- LIFECYCLE ---
  final List<void Function()> _disposeCallbacks = [];

  void addDispose(void Function() cb) => _disposeCallbacks.add(cb);
  void addRefLifecycle(_RefLifecycle lifecycle) =>
      _refLifecycles.add(lifecycle);

  void runDisposers() {
    for (final lifecycle in _refLifecycles) {
      lifecycle.mounted = false;
    }
    for (var i = _disposeCallbacks.length - 1; i >= 0; i--) {
      try {
        _disposeCallbacks[i]();
      } catch (_) {}
    }
    _disposeCallbacks.clear();
    _refLifecycles.clear();
  }

  void dispose(); // subclassで実装（controller/streamを閉じる）
}

final class _SyncNode<T> extends _Node<T> {
  _SyncNode(
    super.key,
    this._state, {
    required super.autoDispose,
    required super.autoDisposeDelay,
  });

  T _state;

  final _controller = StreamController<T>.broadcast();

  @override
  T get state => _state;

  @override
  set state(T s) {
    _state = s;
    _controller.add(s);
  }

  @override
  void dispose() {
    runDisposers();
    _controller.close();
    _cancelDisposeTimer();
  }
}

/// Asyncノードは Provider の State 型 `S`（= AsyncValue`<T>`）で保持する
final class _AsyncNode<S> extends _Node<S> {
  _AsyncNode(
    super.key,
    this._state, {
    required super.autoDispose,
    required super.autoDisposeDelay,
  });

  S _state;
  int _buildId = 0;
  StreamSubscription? _sub;

  final _controller = StreamController<S>.broadcast();

  @override
  S get state => _state;

  @override
  set state(S s) {
    _state = s;
    _controller.add(s);
  }

  @override
  void dispose() {
    runDisposers();
    _sub?.cancel();
    _sub = null;
    _controller.close();
    _cancelDisposeTimer();
  }
}

/// keepAlive のハンドル
final class KeepAliveLink {
  KeepAliveLink._(this._onClose);
  final void Function() _onClose;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _onClose();
  }
}

final class _PendingKeepAlive {
  bool _closed = false;
  KeepAliveLink? _link;

  void attach(KeepAliveLink link) {
    _link = link;
    if (_closed) {
      link.close();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _link?.close();
  }
}

/// ------------------------------
/// ProviderContainer / Ref 実装
/// ------------------------------

class ProviderContainer {
  ProviderContainer({
    List<Override> overrides = const [],
    List<ProviderObserver> observers = const [],
  }) {
    _observers = observers;
    for (final o in overrides) {
      if (o is ScopeOverride<dynamic>) {
        _scopes[o.scope] = o.value;
      } else if (o is ProviderOverride<dynamic>) {
        _providerOverrides[o.origin.key] = o.override;
      }
    }
  }

  final Map<ProviderKey, _Node<dynamic>> _nodes = {};
  final Map<ProviderKey, List<void Function()>> _pendingDisposers = {};
  final Map<ProviderKey, List<_RefLifecycle>> _pendingRefLifecycles = {};
  final Map<ProviderKey, List<_PendingKeepAlive>> _pendingKeepAlives = {};
  final Map<ProviderKey, ProviderBase<dynamic>> _providers = {};
  final Map<ProviderKey, Set<ProviderKey>> _dependencies = {};
  final Map<ProviderKey, Set<ProviderKey>> _dependents = {};
  final Map<Object, Object?> _cache = {};
  final Map<Scope<dynamic>, dynamic> _scopes = {};
  final Map<ProviderKey, ProviderBase<dynamic>> _providerOverrides = {};
  final Map<ProviderKey, void Function(bool keepPrevious)> _invalidators = {};
  late final List<ProviderObserver> _observers;
  bool _isDisposed = false;

  // Mutationストア: (ownerKey|symbol) -> state/stream
  final Map<String, MutationState<dynamic>> _mutations = {};
  final Map<String, StreamController<MutationState<dynamic>>> _mutationStreams =
      {};

  // Concurrency 管理（tokenKey -> 状態）
  final Map<String, _TokenConcurrencyState> _concStates = {};

  /// スナップショットを読み取る（Provider/AsyncProvider/MutationToken いずれでもOK）
  S read<S>(ProviderBase<S> provider) {
    _checkNotDisposed();
    final _Node<dynamic> n = _ensureNode(provider);
    n.scheduleDisposeIfNeeded(this);
    return n.state as S;
  }

  /// 変更を購読（解除用Subscriptionを返す）
  ProviderSubscription<S> listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) {
    _checkNotDisposed();
    final _Node<dynamic> n = _ensureNode(provider);
    n.addWatcher(this);
    S? previous;
    var first = true;
    void handleNext(dynamic next) {
      final typedNext = next as S;
      if (!fireImmediately && first) {
        first = false;
        previous = typedNext;
        return;
      }
      final actualProvider = _providers[provider.key] ?? provider;
      _notifyDidUpdate(actualProvider, previous, typedNext);
      onData(previous, typedNext);
      previous = typedNext;
      first = false;
    }

    late final StreamSubscription sub;
    if (n is _SyncNode) {
      sub = n._controller.stream.listen(handleNext);
    } else if (n is _AsyncNode) {
      sub = n._controller.stream.listen(handleNext);
    } else {
      throw StateError('Unknown node type');
    }
    // 現在値を即時通知（Riverpod互換）
    if (fireImmediately) {
      handleNext(n.state);
    } else {
      previous = n.state as S;
      first = false;
    }
    return ProviderSubscription<S>(() {
      sub.cancel();
      n.removeWatcher(this);
    });
  }

  /// ---- invalidate / refresh ----

  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) {
    _invalidateTyped(provider, keepPrevious: keepPrevious);
  }

  void _invalidateTyped(
    ProviderBase<dynamic> provider, {
    bool keepPrevious = true,
  }) {
    _checkNotDisposed();
    final actualProvider = _providerOverrides[provider.key] ?? provider;
    _Node<dynamic>? node = _nodes[provider.key];
    if (node is _SyncNode && node._controller.isClosed) {
      _nodes.remove(provider.key);
      node = null;
    } else if (node is _AsyncNode && node._controller.isClosed) {
      _nodes.remove(provider.key);
      node = null;
    }
    node ??= _ensureNode(provider);

    if (actualProvider is Provider) {
      _rebuildSync(
        actualProvider as Provider<dynamic>,
        node as _SyncNode,
      );
      return;
    }

    if (actualProvider is AsyncProvider) {
      final asyncNode = node as _AsyncNode;
      final ap = actualProvider as dynamic;

      final cur = asyncNode.state;
      final prev = (cur is AsyncValue) ? cur.valueOrNull : null;

      // 再構築準備: disposer & stream cancel
      asyncNode.runDisposers();
      asyncNode._sub?.cancel();
      asyncNode._sub = null;
      _attachDependencyListener(provider.key, asyncNode);

      if (keepPrevious && prev != null) {
        asyncNode.state = ap.makeRefreshing(prev);
      } else {
        asyncNode.state = ap.makeLoading(prev);
      }

      final deps = <ProviderKey>{};
      final ref = _RefCore._(this, provider.key, depsCollector: deps);
      final buildId = ++asyncNode._buildId;
      try {
        final res = ap._buildWithCore(ref);

        if (res is Future) {
          res.then(
            (value) {
              if (asyncNode._controller.isClosed ||
                  asyncNode._buildId != buildId) {
                return;
              }
              asyncNode.state = ap.makeData(value);
            },
            onError: (e, st) {
              if (asyncNode._controller.isClosed ||
                  asyncNode._buildId != buildId) {
                return;
              }
              asyncNode.state = ap.makeError(e, st, prev);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() => _setDependencies(provider.key, deps));
        } else {
          _setDependencies(provider.key, deps);
          if (asyncNode._buildId == buildId) {
            asyncNode.state = ap.makeData(res);
          }
        }
      } catch (e, st) {
        _setDependencies(provider.key, deps);
        if (asyncNode._buildId == buildId) {
          asyncNode.state = ap.makeError(e, st, prev);
        }
        _notifyDidFail(actualProvider, e, st);
      }
      return;
    }
  }

  T refresh<T>(Provider<T> provider) {
    _checkNotDisposed();
    final actualProvider = _providerOverrides[provider.key] ?? provider;
    final node = _ensureNode(provider) as _SyncNode;
    return _rebuildSync(actualProvider as Provider<dynamic>, node) as T;
  }

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) {
    _checkNotDisposed();
    final actualProvider = _providerOverrides[provider.key] ?? provider;
    final node = _ensureNode(provider) as _AsyncNode;
    final prev = (node.state as AsyncValue<dynamic>).valueOrNull;

    node.runDisposers();
    _attachDependencyListener(provider.key, node);
    node._sub?.cancel();
    node._sub = null;

    if (keepPrevious && prev != null) {
      node.state = AsyncData<T>(prev as T, isRefreshing: true);
    } else {
      node.state = AsyncLoading<T>(previous: prev as T?);
    }

    final deps = <ProviderKey>{};
    final ref = _RefCore._(
      this,
      provider.key,
      depsCollector: deps,
    );
    final buildId = ++node._buildId;
    try {
      final res = (actualProvider as AsyncProvider<T>)._buildWithCore(ref);
      if (res is Future<T>) {
        return res.then(
          (value) {
            if (node._buildId == buildId) {
              node.state = AsyncData<T>(value);
            }
            _setDependencies(provider.key, deps);
            return value;
          },
          onError: (e, st) {
            if (node._buildId == buildId) {
              node.state = AsyncError<T>(e, st, previous: prev as T?);
            }
            _notifyDidFail(actualProvider, e, st);
            _setDependencies(provider.key, deps);
            return Future<T>.error(e, st);
          },
        );
      } else {
        if (node._buildId == buildId) {
          node.state = AsyncData<T>(res);
        }
        _setDependencies(provider.key, deps);
        return Future<T>.value(res);
      }
    } catch (e, st) {
      if (node._buildId == buildId) {
        node.state = AsyncError<T>(e, st, previous: prev as T?);
      }
      _notifyDidFail(actualProvider, e, st);
      _setDependencies(provider.key, deps);
      return Future<T>.error(e, st);
    }
  }

  /// ---- Mutation / Concurrency ----

  Future<R> invoke<R, State>(Call<R, State> call) async {
    _checkNotDisposed();
    final tok = call.token;
    // token を持たない run() は従来通り
    if (tok == null) {
      return _executeSimple<R, State>(call);
    }

    final key = _mutationKey(tok);
    switch (call.concurrency) {
      case Concurrency.concurrent:
        return _executeSimple<R, State>(call); // トラッキングなし
      case Concurrency.queue:
        return _enqueue<R, State>(key, call);
      case Concurrency.restart:
        return _restart<R, State>(key, call);
      case Concurrency.dropLatest:
        return _dropLatest<R, State>(key, call);
    }
  }

  // ---- concurrent: 今まで通り即実行（MutationStateはその都度上書き） ----
  Future<R> _executeSimple<R, State>(Call<R, State> call) async {
    call.ensureOwner(this);
    final tok = call.token;
    final ref = Ref<State>._(
      _RefCore._(this, call.owner.key),
    ); // 追跡なし

    if (tok != null) _setMutation<R>(tok, PendingMutationState<R>());

    try {
      final result = await call.body(ref);
      if (tok != null) _setMutation<R>(tok, SuccessMutationState<R>(result));
      return result;
    } catch (e, st) {
      if (tok != null) _setMutation<R>(tok, ErrorMutationState<R>(e, st));
      rethrow;
    }
  }

  // ---- queue: FIFOで直列実行 ----
  Future<R> _enqueue<R, State>(String key, Call<R, State> call) {
    final state = _stateFor(key);
    final completer = Completer<R>();
    state.queue.add(
      _QueuedCall<R, State>(call, completer),
    ); // ★ R を保ったまま格納
    _startNextIfIdle(key);
    return completer.future;
  }

  void _startNextIfIdle(String key) {
    final state = _stateFor(key);
    if (state.active != null) return;
    if (state.queue.isEmpty) return;
    final _QueuedOp item = state.queue.removeAt(0);

    final runId = ++state.nextRunId;
    state.active = _Active(runId);

    // ★ キュー要素自身が R で _executeTracked<R> を呼ぶ
    item.run(this, key, runId).whenComplete(() {
      if (state.active?.runId == runId) state.active = null;
      // 続きがあれば起動
      _startNextIfIdle(key);
    });
  }

  // ---- restart: 既存実行をキャンセル扱い、新しいものだけ実行 ----
  Future<R> _restart<R, State>(String key, Call<R, State> call) {
    final state = _stateFor(key);

    // 実行中を「無効化」 (= runId差し替え)。キューは破棄（Dropped）
    state.active = null; // いったん無効化（古いrunIdはもはやcurrentではない）
    if (state.queue.isNotEmpty) {
      for (final q in state.queue) {
        q.drop(DroppedMutation('restart: queue cleared'));
      }
      state.queue.clear();
    }

    final runId = ++state.nextRunId;
    state.active = _Active(runId);

    return _executeTracked<R, State>(key, runId, call).whenComplete(() {
      final st = _stateFor(key);
      if (st.active?.runId == runId) st.active = null;
    });
  }

  // ---- dropLatest: 実行中なら捨てる ----
  Future<R> _dropLatest<R, State>(String key, Call<R, State> call) {
    final state = _stateFor(key);
    if (state.active != null) {
      return Future<R>.error(DroppedMutation('dropLatest: busy'));
    }
    final runId = ++state.nextRunId;
    state.active = _Active(runId);
    return _executeTracked<R, State>(key, runId, call).whenComplete(() {
      final st = _stateFor(key);
      if (st.active?.runId == runId) st.active = null;
    });
  }

  /// 実行（tracked版）: runId が current のときだけ MutationState を更新
  Future<R> _executeTracked<R, State>(
    String key,
    int runId,
    Call<R, State> call,
  ) async {
    call.ensureOwner(this);
    final tok = call.token!;
    final ref = Ref<State>._(
      _RefCore._(
        this,
        call.owner.key,
        mutationKey: key,
        runId: runId,
      ),
    );

    // 開始 -> Pending
    _setMutation<R>(tok, PendingMutationState<R>());

    try {
      final result = await call.body(ref);

      if (_isRunCurrent(key, runId)) {
        _setMutation<R>(tok, SuccessMutationState<R>(result));
      } else {
        // 途中で無効化された（restartなど）→ Cancel 扱い
        throw CancelledMutation('runId changed during execution');
      }
      return result;
    } catch (e, st) {
      if (e is CancelledMutation) {
        // キャンセル扱い：現在のrunではないため状態は触らない
        return Future<R>.error(e, st);
      }
      if (_isRunCurrent(key, runId)) {
        _setMutation<R>(tok, ErrorMutationState<R>(e, st));
      }
      return Future<R>.error(e, st);
    }
  }

  // --- Concurrency helpers ---
  _TokenConcurrencyState _stateFor(String key) =>
      _concStates.putIfAbsent(key, () => _TokenConcurrencyState());

  bool _isRunCurrent(String key, int runId) {
    final st = _concStates[key];
    return st != null && st.active != null && st.active!.runId == runId;
  }

  /// Scopeの値を取得（未設定ならStateError）
  T getScope<T>(Scope<T> s) {
    if (!_scopes.containsKey(s)) {
      throw StateError(
        'Scope value not provided: ${s.debugName ?? s.toString()}',
      );
    }
    return _scopes[s] as T;
  }

  /// コンテナ全体の破棄
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    for (final key in _nodes.keys.toList()) {
      _disposeNode(key);
    }
    _nodes.clear();

    for (final ctrl in _mutationStreams.values) {
      ctrl.close();
    }
    _mutationStreams.clear();
    _mutations.clear();

    _cache.clear();
    _scopes.clear();

    _concStates.clear();
    _pendingDisposers.clear();
    _pendingRefLifecycles.clear();
    _pendingKeepAlives.clear();
    _providers.clear();
    _dependencies.clear();
    _dependents.clear();
    _invalidators.clear();
  }

  void _checkNotDisposed() {
    if (_isDisposed) {
      throw StateError('ProviderContainer is disposed.');
    }
  }

  // ------ internal: ノード確保/再構築/helpers ------

  _Node<dynamic> _ensureNode(ProviderBase<dynamic> provider) {
    final override = _providerOverrides[provider.key];
    final actualProvider = override ?? provider;
    final key = provider.key;
    final existing = _nodes[provider.key];
    if (existing != null) {
      return existing;
    }

    // --- Provider（同期） ---
    if (actualProvider is Provider) {
      final deps = <ProviderKey>{};
      final ref = _RefCore._(this, key, depsCollector: deps);
      final value = (actualProvider as Provider<dynamic>)._buildWithCore(ref);
      final node = _SyncNode<dynamic>(
        key,
        value,
        autoDispose: actualProvider.autoDispose,
        autoDisposeDelay: actualProvider.autoDisposeDelay,
      );

      // 登録 & pending onDispose を移送
      _providers[key] = actualProvider;
      _registerInvalidator(key, actualProvider);
      _nodes[provider.key] = node;
      _attachPendingKeepAlives(key, node);
      _attachPendingKeepAlives(key, node);
      final pend = _pendingDisposers.remove(provider.key);
      if (pend != null) {
        for (final cb in pend) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(provider.key);
      if (pendRefs != null) {
        for (final lifecycle in pendRefs) {
          node.addRefLifecycle(lifecycle);
        }
      }
      _attachDependencyListener(key, node);
      _setDependencies(key, deps);
      _notifyDidAdd(actualProvider, node.state);
      return node;
    }

    // --- AsyncProvider（非同期） ---
    if (actualProvider is AsyncProvider) {
      final ap = actualProvider as dynamic;
      final node = _AsyncNode<dynamic>(
        key,
        ap.makeLoading(null), // 初期値は型付き Loading
        autoDispose: actualProvider.autoDispose,
        autoDisposeDelay: actualProvider.autoDisposeDelay,
      );

      // 先に登録（buildAsync内から onDispose/emit を安全に呼べる）
      _providers[key] = actualProvider;
      _registerInvalidator(key, actualProvider);
      _nodes[provider.key] = node;
      final pend = _pendingDisposers.remove(provider.key);
      if (pend != null) {
        for (final cb in pend) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(provider.key);
      if (pendRefs != null) {
        for (final lifecycle in pendRefs) {
          node.addRefLifecycle(lifecycle);
        }
      }
      _attachDependencyListener(key, node);
      _notifyDidAdd(actualProvider, node.state);

      // buildAsyncを実行
      final deps = <ProviderKey>{};
      final ref = _RefCore._(this, key, depsCollector: deps);
      final buildId = ++node._buildId;
      try {
        final res = ap._buildWithCore(ref);
        if (res is Future) {
          res.then(
            (value) {
              if (node._controller.isClosed || node._buildId != buildId) return;
              node.state = ap.makeData(value);
            },
            onError: (e, st) {
              if (node._controller.isClosed || node._buildId != buildId) return;
              node.state = ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() => _setDependencies(key, deps));
        } else {
          _setDependencies(key, deps);
          if (node._buildId == buildId) {
            node.state = ap.makeData(res);
          }
        }
      } catch (e, st) {
        _setDependencies(key, deps);
        if (node._buildId == buildId) {
          node.state = ap.makeError(e, st);
        }
        _notifyDidFail(actualProvider, e, st);
      }
      return node;
    }

    // --- MutationToken（副作用トークン） ---
    if (provider is MutationToken) {
      final k = _mutationKey(provider as MutationToken);
      final init =
          (_mutations[k] as MutationState<dynamic>?) ??
          (provider as dynamic).initialState();

      final node = _SyncNode<dynamic>(
        provider.key,
        init,
        autoDispose: provider.autoDispose,
        autoDisposeDelay: provider.autoDisposeDelay,
      );
      final ctrl = _mutationStreams.putIfAbsent(
        k,
        () => StreamController<MutationState<dynamic>>.broadcast(),
      );
      final sub = ctrl.stream.listen((s) => node.state = s);
      node.addDispose(sub.cancel);

      _providers[provider.key] = provider;
      _registerInvalidator(provider.key, provider);
      _nodes[provider.key] = node;
      _attachPendingKeepAlives(provider.key, node);
      _attachDependencyListener(provider.key, node);
      // pending は通常発生しないが、あれば移送
      final pend2 = _pendingDisposers.remove(provider.key);
      if (pend2 != null) {
        for (final cb in pend2) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(provider.key);
      if (pendRefs != null) {
        for (final lifecycle in pendRefs) {
          node.addRefLifecycle(lifecycle);
        }
      }
      _notifyDidAdd(provider, node.state);
      return node;
    }

    throw UnsupportedError('Unknown provider type: ${provider.runtimeType}');
  }

  dynamic _rebuildSync(Provider<dynamic> provider, _SyncNode node) {
    node.runDisposers();
    _attachDependencyListener(provider.key, node);
    final deps = <ProviderKey>{};
    final ref = _RefCore._(this, provider.key, depsCollector: deps);
    final value = provider._buildWithCore(ref);
    node.state = value;
    _setDependencies(provider.key, deps);
    return value;
  }

  void _setMutation<T>(MutationToken<T> token, MutationState<T> state) {
    final key = _mutationKey(token);
    _mutations[key] = state;
    final ctrl = _mutationStreams.putIfAbsent(
      key,
      () => StreamController.broadcast(),
    );
    ctrl.add(state);
    if (state is ErrorMutationState<T>) {
      _notifyDidFail(token, state.error, state.stack);
    }
  }

  String _mutationKey(MutationToken token) =>
      '${token.owner.key}|${token.symbol}';

  void _addDisposeCallback(ProviderKey key, void Function() cb) {
    final node = _nodes[key];
    if (node != null) {
      node.addDispose(cb);
      return;
    }
    // まだノードが無い（build中など）→ 一時退避しておき、作成時に移送
    _pendingDisposers.putIfAbsent(key, () => <void Function()>[]).add(cb);
  }

  void _registerRefLifecycle(ProviderKey key, _RefLifecycle lifecycle) {
    final node = _nodes[key];
    if (node != null) {
      node.addRefLifecycle(lifecycle);
      return;
    }
    _pendingRefLifecycles
        .putIfAbsent(key, () => <_RefLifecycle>[])
        .add(lifecycle);
  }

  void _attachPendingKeepAlives(ProviderKey key, _Node<dynamic> node) {
    final pend = _pendingKeepAlives.remove(key);
    if (pend == null) return;
    for (final pending in pend) {
      pending.attach(node.keepAlive(this));
    }
  }

  void _disposeNode(ProviderKey key) {
    final node = _nodes.remove(key);
    node?.dispose();
    _clearDependencies(key);
    _invalidators.remove(key);
    final provider = _providers[key];
    if (provider is MutationToken) {
      final mutKey = _mutationKey(provider);
      _mutations.remove(mutKey);
      _mutationStreams.remove(mutKey)?.close();
    }
    if (provider != null) {
      _notifyDidDispose(provider);
    }
  }

  void _setDependencies(ProviderKey key, Set<ProviderKey> deps) {
    final previous = _dependencies[key];
    if (previous != null) {
      for (final dep in previous) {
        final dependents = _dependents[dep];
        dependents?.remove(key);
        if (dependents != null && dependents.isEmpty) {
          _dependents.remove(dep);
        }
      }
    }
    _dependencies[key] = deps;
    for (final dep in deps) {
      _dependents.putIfAbsent(dep, () => <ProviderKey>{}).add(key);
    }
  }

  void _clearDependencies(ProviderKey key) {
    final previous = _dependencies.remove(key);
    if (previous != null) {
      for (final dep in previous) {
        final dependents = _dependents[dep];
        dependents?.remove(key);
        if (dependents != null && dependents.isEmpty) {
          _dependents.remove(dep);
        }
      }
    }
    _dependents.remove(key);
  }

  void _notifyDependents(ProviderKey key) {
    final dependents = _dependents[key];
    if (dependents == null || dependents.isEmpty) {
      return;
    }
    for (final depKey in dependents.toList()) {
      final invalidate = _invalidators[depKey];
      invalidate?.call(true);
    }
  }

  void _attachDependencyListener(ProviderKey key, _Node<dynamic> node) {
    StreamSubscription? sub;
    if (node is _SyncNode) {
      sub = node._controller.stream.listen((_) {
        _notifyDependents(key);
      });
    } else if (node is _AsyncNode) {
      sub = node._controller.stream.listen((_) {
        _notifyDependents(key);
      });
    }
    if (sub != null) {
      node.addDispose(sub.cancel);
    }
  }

  void _notifyDidAdd(ProviderBase<dynamic> provider, Object? value) {
    if (_observers.isEmpty) return;
    final context = ProviderObserverContext(provider);
    for (final observer in _observers) {
      observer.didAddProvider(context, value);
    }
  }

  void _notifyDidUpdate(
    ProviderBase<dynamic> provider,
    Object? previous,
    Object? next,
  ) {
    if (_observers.isEmpty) return;
    final context = ProviderObserverContext(provider);
    for (final observer in _observers) {
      observer.didUpdateProvider(context, previous, next);
    }
  }

  void _notifyDidDispose(ProviderBase<dynamic> provider) {
    if (_observers.isEmpty) return;
    final context = ProviderObserverContext(provider);
    for (final observer in _observers) {
      observer.didDisposeProvider(context);
    }
  }

  void _notifyDidFail(
    ProviderBase<dynamic> provider,
    Object error,
    StackTrace stackTrace,
  ) {
    if (_observers.isEmpty) return;
    final context = ProviderObserverContext(provider);
    for (final observer in _observers) {
      observer.providerDidFail(context, error, stackTrace);
    }
  }

  void _registerInvalidator(ProviderKey key, ProviderBase<dynamic> provider) {
    _invalidators[key] = (keepPrevious) {
      _invalidateTyped(provider, keepPrevious: keepPrevious);
    };
  }

  KeepAliveLink _keepAlive(ProviderKey key) {
    final node = _nodes[key];
    if (node == null) {
      final pending = _PendingKeepAlive();
      _pendingKeepAlives
          .putIfAbsent(key, () => <_PendingKeepAlive>[])
          .add(pending);
      return KeepAliveLink._(pending.close);
    }
    return node.keepAlive(this);
  }
}

/// Concurrency 管理用の内部状態
final class _TokenConcurrencyState {
  _Active? active;
  int nextRunId = 0;
  final List<_QueuedOp> queue = <_QueuedOp>[];
}

final class _Active {
  _Active(this.runId);
  final int runId;
}

/// queue 用の非ジェネリックなベース
abstract class _QueuedOp {
  /// runId 単位で実行（内部で `_executeTracked<R>` を呼ぶ）
  Future<void> run(ProviderContainer c, String key, int runId);

  /// キューから破棄された時に呼ぶ（completer をエラーで完了）
  void drop(Object error);
}

/// 元の型 R を保持したまま動く queue 要素
final class _QueuedCall<R, State> implements _QueuedOp {
  _QueuedCall(this.call, this.completer);
  final Call<R, State> call;
  final Completer<R> completer;

  @override
  Future<void> run(ProviderContainer c, String key, int runId) async {
    try {
      final v = await c._executeTracked<R, State>(key, runId, call);
      if (!completer.isCompleted) completer.complete(v);
    } catch (e, st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    }
  }

  @override
  void drop(Object error) {
    if (!completer.isCompleted) {
      completer.completeError(error);
    }
  }
}

/// Ref: Provider実行/ミューテーション実行の文脈（内部コア）
final class _RefCore {
  _RefCore._(
    this.container,
    this._ownerKey, {
    String? mutationKey,
    int? runId,
    Set<ProviderKey>? depsCollector,
  }) : _mutationKey = mutationKey,
       _runId = runId,
       _depsCollector = depsCollector,
       _lifecycle = _RefLifecycle() {
    container._registerRefLifecycle(_ownerKey, _lifecycle);
  }

  final ProviderContainer container;
  final ProviderKey _ownerKey;

  // Concurrency トラッキング（mutate呼び出しからのみ設定）
  final String? _mutationKey;
  final int? _runId;
  final Set<ProviderKey>? _depsCollector;
  final _RefLifecycle _lifecycle;

  /// このRefが属するミューテーションがキャンセル扱い（restart等）かどうか
  bool get isCancelled =>
      _mutationKey != null &&
      _runId != null &&
      !container._isRunCurrent(_mutationKey, _runId);

  /// Ref が有効なら true（onDispose 発火後は false）
  bool get mounted => _lifecycle.mounted;

  /// キャンセルなら例外を投げる（任意で利用可）
  void checkCancelled() {
    if (isCancelled) throw CancelledMutation('ref.checkCancelled()');
  }

  // ---- read/watch系 ----
  S watch<S>(ProviderBase<S> provider) {
    _depsCollector?.add(provider.key);
    return container.read(provider);
  }

  S read<S>(ProviderBase<S> provider) => container.read(provider);

  /// Provider の変更をサブスクライブ（`Ref` のライフサイクルで自動キャンセル）
  void listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) {
    final sub = container.listen<S>(
      provider,
      (prev, next) {
        onData(prev, next);
      },
      fireImmediately: fireImmediately,
    );
    onDispose(sub.close);
  }

  // ---- state書き換え（ownerのstateのみ） ----
  dynamic get state {
    final node = container._nodes[_ownerKey];
    if (node == null) throw StateError('State read on unknown provider.');
    return node.state;
  }

  set state(dynamic value) {
    // restart等でキャンセル済みなら反映しない
    if (isCancelled) {
      throw CancelledMutation('state write after cancelled');
    }
    final node = container._nodes[_ownerKey];
    if (node == null) throw StateError('State set on unknown provider.');
    if (node is _SyncNode) {
      node.state = value;
    } else if (node is _AsyncNode) {
      (node as _AsyncNode).state = value;
    } else {
      throw StateError('Invalid node type');
    }
  }

  // ---- Stream emit（AsyncProvider専用） ----
  void emit<T>(Stream<T> stream) {
    if (isCancelled) {
      throw CancelledMutation('emit after cancelled');
    }
    final node = container._nodes[_ownerKey];
    if (node is _AsyncNode) {
      final prov = container._providers[_ownerKey];
      if (prov is! AsyncProvider) {
        throw StateError('ref.emit can only be used inside AsyncProvider.');
      }
      // 既存の購読をキャンセルして差し替え
      (node as _AsyncNode<dynamic>)._sub?.cancel();
      (node as _AsyncNode<dynamic>)._sub = stream.listen(
        (data) {
          final dyn = (prov as AsyncProvider<dynamic>).makeData(data);
          (node as _AsyncNode<dynamic>).state = dyn;
        },
        onError: (e, st) {
          final prev = ((node as _AsyncNode<dynamic>).state is AsyncValue)
              ? (((node as _AsyncNode<dynamic>).state as AsyncValue)
                    .valueOrNull)
              : null;
          final dyn = (prov as AsyncProvider<dynamic>).makeError(e, st, prev);
          (node as _AsyncNode<dynamic>).state = dyn;
          container._notifyDidFail(prov, e, st);
        },
        cancelOnError: false,
      );
    } else {
      throw StateError('ref.emit can only be used inside AsyncProvider.');
    }
  }

  // ---- ミューテーション実行（糖衣） ----
  Future<R> invoke<R, S>(Call<R, S> call) => container.invoke(call);

  // ---- cache/deps（簡易） ----
  T? cache<T>(Object key) => container._cache[key] as T?;
  void cacheSet<T>(Object key, T value) => container._cache[key] = value;

  // ---- Scope取得 ----
  T scope<T>(Scope<T> s) => container.getScope(s);

  // ---- invalidate / refresh（糖衣） ----
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      container.invalidate(provider, keepPrevious: keepPrevious);

  T refresh<T>(Provider<T> provider) => container.refresh(provider);

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => container.refreshValue(provider, keepPrevious: keepPrevious);

  // ---- onDispose（Providerのリビルド/破棄時） ----
  void onDispose(void Function() cb) => container._addDisposeCallback(
    _ownerKey,
    () {
      _lifecycle.mounted = false;
      cb();
    },
  );

  // ---- keepAlive（autoDispose抑止） ----
  KeepAliveLink keepAlive() => container._keepAlive(_ownerKey);
}

final class _RefLifecycle {
  bool mounted = true;
}

/// Ref: Provider実行/ミューテーション実行の文脈（公開API）
class Ref<State> {
  Ref._(this._core);

  final _RefCore _core;

  ProviderContainer get container => _core.container;
  bool get isCancelled => _core.isCancelled;
  bool get mounted => _core.mounted;

  void checkCancelled() => _core.checkCancelled();

  S watch<S>(ProviderBase<S> provider) => _core.watch(provider);
  S read<S>(ProviderBase<S> provider) => _core.read(provider);

  void listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) => _core.listen(
    provider,
    onData,
    fireImmediately: fireImmediately,
  );

  State get state => _core.state as State;
  set state(State value) => _core.state = value;

  void emit<T>(Stream<T> stream) => _core.emit(stream);

  Future<R> invoke<R, S>(Call<R, S> call) => _core.invoke(call);

  T? cache<T>(Object key) => _core.cache<T>(key);
  void cacheSet<T>(Object key, T value) => _core.cacheSet(key, value);

  T scope<T>(Scope<T> s) => _core.scope(s);

  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      _core.invalidate(provider, keepPrevious: keepPrevious);

  T refresh<T>(Provider<T> provider) => _core.refresh(provider);

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => _core.refreshValue(provider, keepPrevious: keepPrevious);

  void onDispose(void Function() cb) => _core.onDispose(cb);
  KeepAliveLink keepAlive() => _core.keepAlive();
}
