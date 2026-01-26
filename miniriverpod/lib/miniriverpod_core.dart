// ignore_for_file: unnecessary_this, unnecessary_cast

import 'dart:async';

/// ------------------------------
/// AsyncValue<T>
/// ------------------------------
/// Represents the state of an asynchronous computation.
sealed class AsyncValue<T> {
  /// Creates an async value base instance.
  const AsyncValue();

  /// Whether this value represents a loading state.
  bool get isLoading => this is AsyncLoading<T>;
  /// Whether this value represents an error state.
  bool get hasError => this is AsyncError<T>;

  /// Returns the current data value if available, otherwise null.
  T? get valueOrNull => switch (this) {
    AsyncData<T>(:final value) => value,
    _ => null,
  };

  /// Returns the latest data value, including cached/previous values.
  T? get value => switch (this) {
    AsyncData<T>(:final value) => value,
    AsyncLoading<T>(:final previous) => previous,
    AsyncError<T>(:final previous) => previous,
  };

  /// Returns this value as [AsyncData] if it holds data, otherwise null.
  AsyncData<T>? get asData => this is AsyncData<T> ? this as AsyncData<T> : null;

  /// Returns this value as [AsyncError] if it holds an error, otherwise null.
  AsyncError<T>? get asError =>
      this is AsyncError<T> ? this as AsyncError<T> : null;

  /// Returns the error if present, otherwise null.
  Object? get error => switch (this) {
    AsyncError<T>(:final error) => error,
    _ => null,
  };

  /// Returns the stack trace if present, otherwise null.
  StackTrace? get stackTrace => switch (this) {
    AsyncError<T>(:final stack) => stack,
    _ => null,
  };

  /// Returns the current data or throws if no data is available.
  T get requireValue {
    final value = valueOrNull;
    if (value == null) {
      throw StateError('AsyncValue does not contain data');
    }
    return value;
  }

  /// Creates an [AsyncValue] that contains data.
  static AsyncValue<T> data<T>(T value) => AsyncData<T>(value);
}

/// Loading state for an [AsyncValue].
final class AsyncLoading<T> extends AsyncValue<T> {
  /// Creates a loading value, optionally with a previous value.
  const AsyncLoading({this.previous});
  final T? previous;

  @override
  /// Returns a debug-friendly string for this state.
  String toString() => 'AsyncLoading(previous: $previous)';
}

/// Data state for an [AsyncValue].
final class AsyncData<T> extends AsyncValue<T> {
  /// Creates a data value, optionally marked as refreshing.
  const AsyncData(this.value, {this.isRefreshing = false});
  @override
  final T value;
  final bool isRefreshing;

  @override
  /// Returns a debug-friendly string for this state.
  String toString() => 'AsyncData(value: $value, refreshing: $isRefreshing)';
}

/// Error state for an [AsyncValue].
final class AsyncError<T> extends AsyncValue<T> {
  /// Creates an error value with its stack trace and optional previous data.
  const AsyncError(this.error, this.stack, {this.previous});
  @override
  final Object error;
  final StackTrace stack;
  final T? previous;

  @override
  /// Returns a debug-friendly string for this state.
  String toString() => 'AsyncError(error: $error)';
}

/// ------------------------------
/// ProviderKey = (type + args)
/// ------------------------------
/// Unique identifier for a provider based on its type and arguments.
final class ProviderKey {
  /// Creates a key from a type name and argument hash.
  ProviderKey(this.type, this.argsHash);
  final String type;
  final int argsHash;

  @override
  /// Returns whether [other] represents the same provider identity.
  bool operator ==(Object other) =>
      other is ProviderKey && other.type == type && other.argsHash == argsHash;

  @override
  /// Hash code for this key.
  int get hashCode => Object.hash(type, argsHash);

  @override
  /// Returns a debug-friendly string for this key.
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
/// ProviderBase<State>
/// ------------------------------
/// Base class for all providers.
abstract class ProviderBase<State> {
  /// Creates a provider base instance.
  const ProviderBase();

  /// Arguments used to define provider identity for families.
  Record? get args => null;

  /// Optional debug name for this provider.
  String? get name => null;

  /// Exposes [args] for Riverpod compatibility.
  Object? get argument => args;

  /// Creates a key from the provider type and [args].
  ProviderKey get key =>
      ProviderKey(runtimeType.toString(), _hashArgs(args ?? this));

  /// Whether to auto-dispose when there are no listeners.
  bool get autoDispose => false;

  /// Delay before auto-disposal when unused.
  Duration get autoDisposeDelay => Duration.zero;

  @override
  /// Returns a debug-friendly string for this provider.
  String toString() => '$runtimeType(args: $args)';
}

/// Observer for provider lifecycle events.
abstract class ProviderObserver {
  /// Called when a provider is first added to the container.
  void didAddProvider(ProviderObserverContext context, Object? value) {}
  /// Called when a provider updates its value.
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {}
  /// Called when a provider is disposed.
  void didDisposeProvider(ProviderObserverContext context) {}
  /// Called when a provider throws while building or updating.
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {}
}

/// Context passed to [ProviderObserver] callbacks.
final class ProviderObserverContext {
  /// Creates a context for the given provider.
  ProviderObserverContext(this.provider);
  final ProviderBase<dynamic> provider;
}

/// Handle returned by [ProviderContainer.listen] for cancelling a subscription.
final class ProviderSubscription<T> {
  /// Creates a subscription that calls [_cancel] when closed.
  ProviderSubscription(this._cancel);
  final void Function() _cancel;

  /// Cancels the subscription.
  void close() => _cancel();
}

/// Extension helpers for overriding providers.
extension ProviderOverrideCompat<S, P extends ProviderBase<S>> on P {
  /// Returns a provider that exposes the notifier/instance for this provider.
  Provider<P> get notifier => _NotifierProvider<P, S>(this, key);

  /// Creates an override for this provider using a compatible factory.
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

  /// Creates an override that always returns [value].
  ProviderOverride<S> overrideWithValue(S value) {
    return overrideWith((_) => value);
  }

  /// Creates an override that can access the original notifier.
  ProviderOverride<S> overrideWithBuild(
    S Function(Ref<S> ref, P notifier) builder,
  ) {
    return overrideWith((ref) => builder(ref, this));
  }
}

/// Extension helpers for overriding async providers.
extension AsyncProviderOverrideCompat<T> on AsyncProvider<T> {
  /// Creates an override for this async provider using a compatible factory.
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

  /// Creates an override that always returns [value].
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

  /// Creates an override that can access the original notifier.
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
/// Provider<T> (synchronous)
/// ------------------------------
/// Defines a synchronous provider that builds a value from [Ref].
class Provider<T> extends ProviderBase<T> {
  /// Riverpod-compatible constructor: `Provider((ref) => value, ...)`.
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

  /// Constructor for subclasses: `class X extends Provider<T>`.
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

  /// Builds the provider value.
  T build(Ref<T> ref) {
    final b = _builder;
    if (b == null) {
      throw UnimplementedError(
        'Override build(ref) in your subclass, or use Provider((ref) => ...).',
      );
    }
    return b(ref);
  }

  /// Runs [body] in the provider context without mutation tracking.
  Call<R, T> run<R>(Future<R> Function(Ref<T> ref) body) =>
      _RunCall<R, T>(this, body, (container) => container.read<T>(this));

  /// Creates a mutation token owned by this provider.
  MutationToken<R> mutation<R>([Symbol? symbol]) => MutationToken<R>(
    owner: this,
    symbol: symbol ?? Symbol('$runtimeType#${R.runtimeType}'),
  );

  /// Runs [body] as a tracked mutation with the given [token].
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
/// AsyncProvider<T> (asynchronous)
/// Use [ref.emit] to bind streams; [build] may return [FutureOr].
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
  /// Riverpod-compatible constructor: `AsyncProvider((ref) async => value, ...)`.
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

  /// Constructor for subclasses: `class Y extends AsyncProvider<T>`.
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

  /// Builds the provider value.
  FutureOr<T> build(Ref<AsyncValue<T>> ref) {
    final b = _builder;
    if (b == null) {
      throw UnimplementedError(
        'Override buildAsync(ref) in your subclass, or use AsyncProvider((ref) async => ...).',
      );
    }
    return b(ref);
  }

  /// Provider that exposes the current future value for this async provider.
  Provider<Future<T>> get future => _FutureProvider<T>(this);

  /// Creates a loading value, optionally carrying a previous value.
  AsyncValue<T> makeLoading([T? previous]) =>
      AsyncLoading<T>(previous: previous);
  /// Creates a data value.
  AsyncValue<T> makeData(T value) => AsyncData<T>(value);
  /// Creates a data value marked as refreshing.
  AsyncValue<T> makeRefreshing(T value) =>
      AsyncData<T>(value, isRefreshing: true);
  /// Creates an error value with optional previous data.
  AsyncValue<T> makeError(Object e, StackTrace st, [T? previous]) =>
      AsyncError<T>(e, st, previous: previous);

  /// Runs [body] in the provider context without mutation tracking.
  Call<R, AsyncValue<T>> run<R>(
    Future<R> Function(Ref<AsyncValue<T>> ref) body,
  ) => _RunCall<R, AsyncValue<T>>(
    this,
    body,
    (container) => container.read<AsyncValue<T>>(this),
  );

  /// Creates a mutation token owned by this provider.
  MutationToken<R> mutation<R>([Symbol? symbol]) => MutationToken<R>(
    owner: this,
    symbol: symbol ?? Symbol('$runtimeType#${R.runtimeType}'),
  );

  /// Runs [body] as a tracked mutation with the given [token].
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

/// Concurrency policy for tracked mutations.
enum Concurrency {
  /// Run concurrently (default).
  concurrent,

  /// Run sequentially in FIFO order.
  queue,

  /// Only the latest run is valid; previous runs are cancelled.
  restart,

  /// Drop new calls while a run is active.
  dropLatest,
}

/// Base class for mutation state.
sealed class MutationState<T> {
  /// Creates a mutation state.
  const MutationState();
}

/// Idle state for a mutation.
final class IdleMutationState<T> extends MutationState<T> {
  /// Creates an idle state.
  const IdleMutationState();
  @override
  String toString() => 'Idle';
}

/// Pending state for a mutation.
final class PendingMutationState<T> extends MutationState<T> {
  /// Creates a pending state.
  PendingMutationState();
  @override
  String toString() => 'Pending';
}

/// Success state for a mutation.
final class SuccessMutationState<T> extends MutationState<T> {
  /// Creates a success state with the resulting [value].
  SuccessMutationState(this.value);
  final T value;
  @override
  String toString() => 'Success';
}

/// Error state for a mutation.
final class ErrorMutationState<T> extends MutationState<T> {
  /// Creates an error state with the thrown [error] and [stack].
  ErrorMutationState(this.error, this.stack);
  final Object error;
  final StackTrace stack;
  @override
  String toString() => 'Error($error)';
}

/// Error thrown when a mutation is dropped before execution.
class DroppedMutation implements Exception {
  /// Creates a dropped-mutation error with an optional [reason].
  DroppedMutation([this.reason = '']);
  final String reason;
  @override
  String toString() => 'DroppedMutation($reason)';
}

/// Error thrown when a mutation is cancelled by a newer run.
class CancelledMutation implements Exception {
  /// Creates a cancelled-mutation error with an optional [reason].
  CancelledMutation([this.reason = '']);
  final String reason;
  @override
  String toString() => 'CancelledMutation($reason)';
}

/// Provider token that exposes mutation state via `ref.watch(token)`.
final class MutationToken<T> extends ProviderBase<MutationState<T>> {
  /// Creates a mutation token owned by [owner] and identified by [symbol].
  const MutationToken({required this.owner, required this.symbol});
  final ProviderBase<dynamic> owner;
  final Symbol symbol;

  @override
  Record? get args => (owner.key.toString(), symbol);

  @override
  bool get autoDispose => true; // トークンは未購読なら破棄してよい

  /// Creates the initial mutation state for this token.
  MutationState<T> initialState() => IdleMutationState<T>();
}

/// Interface for executable mutation or run calls.
abstract class Call<R, State> {
  /// The owner provider for this call.
  ProviderBase<State> get owner;
  /// The body to execute within a [Ref] context.
  Future<R> Function(Ref<State> ref) get body;
  /// Optional mutation token that enables tracking.
  MutationToken<R>? get token;
  /// Concurrency policy for this call.
  Concurrency get concurrency;
  /// Ensures the owner is built before execution.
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
/// Override (Scope/Provider shared)
/// ------------------------------
/// Base class for overrides passed to [ProviderContainer].
abstract class Override {
  /// Creates an override.
  const Override();
}

/// ------------------------------
/// Scope (token for dependency injection)
/// ------------------------------
/// Defines a scoped value that can be provided via overrides.
final class Scope<T> {
  /// Creates a required scope with an optional debug name.
  const Scope.required([this.debugName]);
  final String? debugName;

  /// Returns an override that supplies [value] for this scope.
  ScopeOverride<T> overrideWithValue(T value) => ScopeOverride<T>(this, value);
}

/// Override for a [Scope] value.
final class ScopeOverride<T> extends Override {
  /// Creates a scope override.
  const ScopeOverride(this.scope, this.value);
  final Scope<T> scope;
  final T value;
}

/// Override that replaces one provider with another.
final class ProviderOverride<T> extends Override {
  /// Creates a provider override.
  const ProviderOverride(this.origin, this.override);
  final ProviderBase<T> origin;
  final ProviderBase<T> override;
}

/// ------------------------------
/// Internal nodes (container storage)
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

/// Async nodes store provider state as `S` (typically `AsyncValue<T>`).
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

/// Handle returned by [Ref.keepAlive] to keep a provider alive.
final class KeepAliveLink {
  KeepAliveLink._(this._onClose);
  final void Function() _onClose;
  bool _closed = false;

  /// Releases the keep-alive handle.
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
/// ProviderContainer / Ref implementation
/// ------------------------------
/// Holds provider state, overrides, and subscriptions.
class ProviderContainer {
  /// Creates a container with optional [overrides] and [observers].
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

  /// Reads the current snapshot value of [provider].
  S read<S>(ProviderBase<S> provider) {
    _checkNotDisposed();
    final _Node<dynamic> n = _ensureNode(provider);
    n.scheduleDisposeIfNeeded(this);
    return n.state as S;
  }

  /// Subscribes to [provider] changes and returns a cancel handle.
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

  /// Invalidates [provider] and optionally keeps the previous value.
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

  /// Rebuilds a synchronous [Provider] and returns its new value.
  T refresh<T>(Provider<T> provider) {
    _checkNotDisposed();
    final actualProvider = _providerOverrides[provider.key] ?? provider;
    final node = _ensureNode(provider) as _SyncNode;
    return _rebuildSync(actualProvider as Provider<dynamic>, node) as T;
  }

  /// Rebuilds an async [AsyncProvider] and returns its future value.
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

  /// Executes a [Call] with its configured concurrency policy.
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

  /// Executes a tracked call and updates state only for the current run id.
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

  /// Reads the value for [s], throwing if it is not provided.
  T getScope<T>(Scope<T> s) {
    if (!_scopes.containsKey(s)) {
      throw StateError(
        'Scope value not provided: ${s.debugName ?? s.toString()}',
      );
    }
    return _scopes[s] as T;
  }

  /// Disposes the container and all owned provider nodes.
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

/// Internal state for concurrency tracking.
final class _TokenConcurrencyState {
  _Active? active;
  int nextRunId = 0;
  final List<_QueuedOp> queue = <_QueuedOp>[];
}

final class _Active {
  _Active(this.runId);
  final int runId;
}

/// Non-generic base for queued operations.
abstract class _QueuedOp {
  /// Executes within the given run id.
  Future<void> run(ProviderContainer c, String key, int runId);

  /// Called when the operation is dropped from the queue.
  void drop(Object error);
}

/// Queue entry that preserves the original result type.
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

/// Internal ref context used during provider and mutation execution.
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

  // Concurrency tracking (set only for mutate calls).
  final String? _mutationKey;
  final int? _runId;
  final Set<ProviderKey>? _depsCollector;
  final _RefLifecycle _lifecycle;

  /// Whether the mutation run for this ref has been cancelled.
  bool get isCancelled =>
      _mutationKey != null &&
      _runId != null &&
      !container._isRunCurrent(_mutationKey, _runId);

  /// Whether this ref is still mounted.
  bool get mounted => _lifecycle.mounted;

  /// Throws if this ref is cancelled.
  void checkCancelled() {
    if (isCancelled) throw CancelledMutation('ref.checkCancelled()');
  }

  // ---- read/watch ----
  S watch<S>(ProviderBase<S> provider) {
    _depsCollector?.add(provider.key);
    return container.read(provider);
  }

  S read<S>(ProviderBase<S> provider) => container.read(provider);

  /// Subscribes to provider changes, auto-cancelling on dispose.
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

  // ---- state writes (owner only) ----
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

  // ---- Stream emit (AsyncProvider only) ----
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

  // ---- Mutation execution (sugar) ----
  Future<R> invoke<R, S>(Call<R, S> call) => container.invoke(call);

  // ---- cache helpers ----
  T? cache<T>(Object key) => container._cache[key] as T?;
  void cacheSet<T>(Object key, T value) => container._cache[key] = value;

  // ---- Scope access ----
  T scope<T>(Scope<T> s) => container.getScope(s);

  // ---- invalidate / refresh (sugar) ----
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      container.invalidate(provider, keepPrevious: keepPrevious);

  T refresh<T>(Provider<T> provider) => container.refresh(provider);

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => container.refreshValue(provider, keepPrevious: keepPrevious);

  // ---- onDispose (provider rebuild/dispose) ----
  void onDispose(void Function() cb) => container._addDisposeCallback(
    _ownerKey,
    () {
      _lifecycle.mounted = false;
      cb();
    },
  );

  // ---- keepAlive (prevent auto-dispose) ----
  KeepAliveLink keepAlive() => container._keepAlive(_ownerKey);
}

final class _RefLifecycle {
  bool mounted = true;
}

/// Public ref passed to provider builders and mutations.
class Ref<State> {
  Ref._(this._core);

  final _RefCore _core;

  /// The container backing this ref.
  ProviderContainer get container => _core.container;
  /// Whether the current mutation run has been cancelled.
  bool get isCancelled => _core.isCancelled;
  /// Whether this ref is still mounted.
  bool get mounted => _core.mounted;

  /// Throws if this ref is cancelled.
  void checkCancelled() => _core.checkCancelled();

  /// Watches [provider] and rebuilds when it changes.
  S watch<S>(ProviderBase<S> provider) => _core.watch(provider);
  /// Reads the current value of [provider] without subscribing.
  S read<S>(ProviderBase<S> provider) => _core.read(provider);

  /// Subscribes to [provider] changes for this ref's lifetime.
  void listen<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) => _core.listen(
    provider,
    onData,
    fireImmediately: fireImmediately,
  );

  /// Reads the current state of the owning provider.
  State get state => _core.state as State;
  /// Updates the state of the owning provider.
  set state(State value) => _core.state = value;

  /// Emits values from [stream] into an async provider.
  void emit<T>(Stream<T> stream) => _core.emit(stream);

  /// Invokes a mutation call in this container.
  Future<R> invoke<R, S>(Call<R, S> call) => _core.invoke(call);

  /// Reads a cached value for [key].
  T? cache<T>(Object key) => _core.cache<T>(key);
  /// Stores a cached [value] for [key].
  void cacheSet<T>(Object key, T value) => _core.cacheSet(key, value);

  /// Reads a scoped value.
  T scope<T>(Scope<T> s) => _core.scope(s);

  /// Invalidates [provider] and optionally keeps the previous value.
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      _core.invalidate(provider, keepPrevious: keepPrevious);

  /// Rebuilds a synchronous [Provider] and returns its new value.
  T refresh<T>(Provider<T> provider) => _core.refresh(provider);

  /// Rebuilds an async [AsyncProvider] and returns its future value.
  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => _core.refreshValue(provider, keepPrevious: keepPrevious);

  /// Registers a callback to run when the provider is disposed.
  void onDispose(void Function() cb) => _core.onDispose(cb);
  /// Prevents auto-dispose until the returned handle is closed.
  KeepAliveLink keepAlive() => _core.keepAlive();
}
