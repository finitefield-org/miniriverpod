import 'dart:async';

// ------------------------------
// AsyncValue<T>
// ------------------------------
/// Represents the state of an asynchronous computation.
sealed class AsyncValue<T> {
  /// Creates an async value base instance.
  const AsyncValue();

  /// Whether this value represents a loading state.
  bool get isLoading => this is AsyncLoading<T>;
  /// Whether this value represents an error state.
  bool get hasError => this is AsyncError<T>;
  /// Whether this value currently holds a resolved [AsyncData] value (even if `T` is nullable and `null`).
  bool get hasValue => this is AsyncData<T>;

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

  /// Returns the current data or throws if this is not [AsyncData] (supports nullable `T` holding `null`).
  T get requireValue => switch (this) {
    AsyncData<T>(:final value) => value,
    AsyncError<T>(:final error) => throw StateError(
      'AsyncValue does not contain data (error: $error)',
    ),
    AsyncLoading<T>() => throw StateError(
      'AsyncValue does not contain data (loading)',
    ),
  };

  /// Creates an [AsyncValue] that contains data.
  static AsyncValue<T> data<T>(T value) => AsyncData<T>(value);
}

/// Loading state for an [AsyncValue].
final class AsyncLoading<T> extends AsyncValue<T> {
  /// Creates a loading value, optionally with a previous value.
  const AsyncLoading({this.previous});
  final T? previous;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AsyncLoading<T> && other.previous == previous);

  @override
  int get hashCode => Object.hash(AsyncLoading, previous);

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
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AsyncData<T> &&
          other.isRefreshing == isRefreshing &&
          other.value == value);

  @override
  int get hashCode => Object.hash(AsyncData, value, isRefreshing);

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
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AsyncError<T> &&
          other.error == error &&
          other.stack == stack &&
          other.previous == previous);

  @override
  int get hashCode => Object.hash(AsyncError, error, stack, previous);

  @override
  /// Returns a debug-friendly string for this state.
  String toString() => 'AsyncError(error: $error)';
}

/// ------------------------------
/// ProviderKey = (providerType + structural args/identity)
/// ------------------------------
final class _InstanceIdentity {
  const _InstanceIdentity(this.instance);
  final Object instance;

  @override
  bool operator ==(Object other) =>
      other is _InstanceIdentity && identical(other.instance, instance);

  @override
  int get hashCode => identityHashCode(instance);
}

/// Unique, minification-safe, collision-free identifier for a provider based on its [Type] and arguments.
final class ProviderKey {
  /// Creates a key from a [providerType] and structural [identity] (or legacy string/hash pair).
  ProviderKey(this.providerType, this.identity, [int? precomputedHash])
    : argsHash = precomputedHash ?? _hashArgs(identity);

  /// The runtime [Type] object (minification-safe across `dart2js` / `dart2wasm`) or explicit key token.
  final Object providerType;

  /// Structural arguments (`Record` / collections) or instance identity token preventing hash collisions.
  final Object? identity;

  /// Precomputed deep structural hash code.
  final int argsHash;

  /// Debug type name string.
  String get type => providerType.toString();

  @override
  /// Returns whether [other] represents the exact same provider identity without hash-collision false positives.
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProviderKey &&
          other.providerType == providerType &&
          other.argsHash == argsHash &&
          _deepEqualsArgs(other.identity, identity));

  @override
  /// Hash code for this key.
  int get hashCode => Object.hash(providerType, argsHash);

  @override
  /// Returns a debug-friendly string for this key.
  String toString() => 'ProviderKey($providerType#$argsHash)';
}

int _hashArgs(Object? args) {
  if (args == null) return 0;
  if (args is _InstanceIdentity) return args.hashCode;
  if (args is List) return Object.hashAll(args.map(_hashArgs));
  if (args is Set) {
    var sum = 0;
    var xor = 0;
    for (final elem in args) {
      final h = _hashArgs(elem);
      sum = (sum + h) & 0x3fffffff;
      xor ^= h;
    }
    return Object.hash(args.length, sum, xor);
  }
  if (args is Map) {
    // Order-independent symmetric hash without relying on toString() sorting
    var sum = 0;
    var xor = 0;
    for (final e in args.entries) {
      final entryHash = Object.hash(_hashArgs(e.key), _hashArgs(e.value));
      sum = (sum + entryHash) & 0x3fffffff;
      xor ^= entryHash;
    }
    return Object.hash(args.length, sum, xor);
  }
  if (args is Record) {
    if (args == ()) return ().hashCode;
    final positional = _extractPurePositionalRecordValues(args);
    if (positional != null) {
      return Object.hashAll(positional.map(_hashArgs));
    }
    return args.hashCode;
  }
  return args.hashCode;
}

bool _deepEqualsArgs(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null) return false;
  if (a is _InstanceIdentity || b is _InstanceIdentity) {
    return a == b;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEqualsArgs(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Set && b is Set) {
    if (a.length != b.length) return false;
    if (a.every(b.contains) && b.every(a.contains)) return true;
    final bList = b.toList(growable: false);
    final used = List<bool>.filled(bList.length, false);
    for (final item in a) {
      var matched = false;
      for (var j = 0; j < bList.length; j++) {
        if (!used[j] && _deepEqualsArgs(item, bList[j])) {
          used[j] = true;
          matched = true;
          break;
        }
      }
      if (!matched) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    var allKeysLookup = true;
    for (final key in a.keys) {
      if (!b.containsKey(key)) {
        allKeysLookup = false;
        break;
      }
    }
    if (allKeysLookup) {
      for (final entry in a.entries) {
        if (!_deepEqualsArgs(entry.value, b[entry.key])) return false;
      }
      return true;
    }
    final bEntries = b.entries.toList(growable: false);
    final used = List<bool>.filled(bEntries.length, false);
    for (final entry in a.entries) {
      var matched = false;
      for (var j = 0; j < bEntries.length; j++) {
        if (!used[j] &&
            _deepEqualsArgs(entry.key, bEntries[j].key) &&
            _deepEqualsArgs(entry.value, bEntries[j].value)) {
          used[j] = true;
          matched = true;
          break;
        }
      }
      if (!matched) return false;
    }
    return true;
  }
  if (a is Record && b is Record) {
    if (a.runtimeType != b.runtimeType) return false;
    if (a == () && b == ()) return true;
    final posA = _extractPurePositionalRecordValues(a);
    final posB = _extractPurePositionalRecordValues(b);
    if (posA != null && posB != null) {
      if (posA.length != posB.length) return false;
      for (var i = 0; i < posA.length; i++) {
        if (!_deepEqualsArgs(posA[i], posB[i])) return false;
      }
      return true;
    }
    return a == b;
  }
  return a == b;
}

/// Extracts positional fields if and only if [record] is a pure positional Record of arity 1..12,
/// verified via `reconstructed.runtimeType == record.runtimeType` (100% minification-safe, zero `toString()`).
List<Object?>? _extractPurePositionalRecordValues(Record record) {
  final values = <Object?>[];
  final dyn = record as dynamic;
  for (var i = 1; i <= 12; i++) {
    try {
      values.add(_recordFieldAt(dyn, i));
    } on NoSuchMethodError {
      break;
    }
  }
  if (values.isEmpty) return null;
  final reconstructed = _reconstructPositionalRecord(values);
  if (reconstructed.runtimeType != record.runtimeType) {
    // Record has >12 positional fields or also has named fields (e.g. `(1, a: 2)`).
    return null;
  }
  return values;
}

Record _reconstructPositionalRecord(List<Object?> v) => switch (v.length) {
  1 => (v[0],),
  2 => (v[0], v[1]),
  3 => (v[0], v[1], v[2]),
  4 => (v[0], v[1], v[2], v[3]),
  5 => (v[0], v[1], v[2], v[3], v[4]),
  6 => (v[0], v[1], v[2], v[3], v[4], v[5]),
  7 => (v[0], v[1], v[2], v[3], v[4], v[5], v[6]),
  8 => (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7]),
  9 => (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8]),
  10 => (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9]),
  11 => (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10]),
  12 => (
    v[0],
    v[1],
    v[2],
    v[3],
    v[4],
    v[5],
    v[6],
    v[7],
    v[8],
    v[9],
    v[10],
    v[11],
  ),
  _ => (),
};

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

// ------------------------------
// ProviderListenable<State> & ProviderSelect<Source, Selected>
// ------------------------------
final class _SelectUpdater<Selected> {
  _SelectUpdater(this.rebind);
  final bool Function(
    ProviderSelect<Object?, Selected> nextSelect,
    void Function(Selected? previous, Selected next)? nextOnData,
  ) rebind;
}

final Expando<_SelectUpdater<dynamic>> _selectUpdaters =
    Expando<_SelectUpdater<dynamic>>('_selectUpdaters');

/// Common listenable interface implemented by [ProviderBase] and [ProviderSelect].
sealed class ProviderListenable<State> {
  /// Creates a provider listenable instance.
  const ProviderListenable();

  /// Key of the underlying origin provider.
  ProviderKey get originKey;

  /// Selects a derived slice of [State] and suppresses notifications when the
  /// selected value is equal according to [equals] (or `==` by default).
  ProviderListenable<Selected> select<Selected>(
    Selected Function(State value) selector, {
    bool Function(Selected previous, Selected next)? equals,
  });

  State _readFrom(ProviderContainer container);

  ProviderSubscription<State> _listenIn(
    ProviderContainer container,
    void Function(State? previous, State next) onData, {
    required bool fireImmediately,
    required bool notifyObservers,
    bool isExternal = false,
  });

  State _watchInRef(_RefCore ref);
}

/// Selective view over an [origin] provider that only notifies when the
/// projected value changes.
final class ProviderSelect<Source, Selected>
    extends ProviderListenable<Selected> {
  /// Creates a selective view over [origin].
  const ProviderSelect(
    this.origin,
    Selected Function(Source value) selector, {
    bool Function(Selected previous, Selected next)? equals,
  }) : _selector = selector,
       _equals = equals,
       _sourceUnchanged = null;

  const ProviderSelect._(
    this.origin,
    Selected Function(Source value) selector, {
    bool Function(Selected previous, Selected next)? equals,
    bool Function(Source previousSource, Source nextSource)? sourceUnchanged,
  }) : _selector = selector,
       _equals = equals,
       _sourceUnchanged = sourceUnchanged;

  /// Underlying provider being observed.
  final ProviderBase<Source> origin;

  final Selected Function(Source value) _selector;
  final bool Function(Selected previous, Selected next)? _equals;
  final bool Function(Source previousSource, Source nextSource)?
      _sourceUnchanged;

  @override
  ProviderKey get originKey => origin.key;

  bool _isEqual(Selected previous, Selected next) {
    final eq = _equals;
    return eq != null ? eq(previous, next) : previous == next;
  }

  /// Updates an existing selective [subscription] in place with this selector
  /// and optional [onData] listener, returning `false` if rebinding is incompatible.
  bool rebind(
    ProviderSubscription<Selected> subscription, [
    void Function(Selected? previous, Selected next)? onData,
  ]) {
    if (subscription.closed) return false;
    final updater = _selectUpdaters[subscription];
    if (updater is _SelectUpdater<Selected>) {
      return updater.rebind(this, onData);
    }
    return false;
  }

  @override
  ProviderListenable<Next> select<Next>(
    Next Function(Selected value) selector, {
    bool Function(Next previous, Next next)? equals,
  }) {
    final parentSelector = _selector;
    final parentUnchanged = _sourceUnchanged;
    return ProviderSelect<Source, Next>._(
      origin,
      (source) => selector(parentSelector(source)),
      equals: equals,
      sourceUnchanged: (prevSource, nextSource) {
        if (parentUnchanged != null && parentUnchanged(prevSource, nextSource)) {
          return true;
        }
        return _isEqual(parentSelector(prevSource), parentSelector(nextSource));
      },
    );
  }

  @override
  Selected _readFrom(ProviderContainer container) =>
      _selector(container._readProvider<Source>(origin));

  @override
  ProviderSubscription<Selected> _listenIn(
    ProviderContainer container,
    void Function(Selected? previous, Selected next) onData, {
    required bool fireImmediately,
    required bool notifyObservers,
    bool isExternal = false,
  }) {
    container._checkNotDisposed();
    final owner = container._ownerContainerFor(origin);
    final n = owner._ensureNode(origin);
    var activeSelect = this;
    var activeOnData = onData;
    var lastSource = n.state as Source;
    late Selected lastSelected;
    try {
      lastSelected = activeSelect._selector(lastSource);
    } catch (_) {
      n.scheduleDisposeIfNeeded(owner);
      rethrow;
    }
    var cachedReadSource = lastSource;
    var cachedReadSelected = lastSelected;
    var first = true;
    final sub = owner._listenLocal<Source>(
      origin,
      (_, nextSource) {
        if (fireImmediately && first) {
          first = false;
          lastSource = nextSource;
          final nextSelected = identical(nextSource, cachedReadSource)
              ? cachedReadSelected
              : activeSelect._selector(nextSource);
          lastSelected = nextSelected;
          cachedReadSource = nextSource;
          cachedReadSelected = nextSelected;
          activeOnData(null, nextSelected);
          return;
        }
        first = false;
        final unchanged = activeSelect._sourceUnchanged;
        if (unchanged != null && unchanged(lastSource, nextSource)) {
          return;
        }
        lastSource = nextSource;
        final nextSelected = activeSelect._selector(nextSource);
        cachedReadSource = nextSource;
        cachedReadSelected = nextSelected;
        if (!activeSelect._isEqual(lastSelected, nextSelected)) {
          final prev = lastSelected;
          lastSelected = nextSelected;
          activeOnData(prev, nextSelected);
        }
      },
      fireImmediately: fireImmediately,
      notifyObservers: notifyObservers,
      isExternal: isExternal,
    );
    final result = ProviderSubscription<Selected>(
      sub.close,
      () {
        container._checkNotDisposed();
        owner._checkNotDisposed();
        final curSource = n.state as Source;
        if (!identical(curSource, cachedReadSource)) {
          cachedReadSource = curSource;
          cachedReadSelected = activeSelect._selector(curSource);
        }
        return cachedReadSelected;
      },
    );
    _selectUpdaters[result] = _SelectUpdater<Selected>((nextSelect, nextOnData) {
      if (nextSelect is! ProviderSelect<Source, Selected>) return false;
      if (nextSelect.originKey != originKey) return false;
      activeSelect = nextSelect;
      if (nextOnData != null) {
        activeOnData = nextOnData;
      }
      final curSource = n.state as Source;
      cachedReadSource = curSource;
      cachedReadSelected = activeSelect._selector(curSource);
      final projectedLastSource = identical(lastSource, curSource)
          ? cachedReadSelected
          : activeSelect._selector(lastSource);
      if (!activeSelect._isEqual(lastSelected, projectedLastSource)) {
        lastSelected = projectedLastSource;
      }
      return true;
    });
    return result;
  }

  @override
  Selected _watchInRef(_RefCore ref) {
    ref._checkProbeForProvider(origin);
    final canonicalOriginKey = ref.container._canonicalKey(origin);
    ref._recordedDepsCollector?.add(canonicalOriginKey);
    if (ref._depsCollector != null && ref._lifecycle.mounted) {
      var invalidated = false;
      final sub = _listenIn(
        ref.container,
        (_, _) {
          if (invalidated ||
              !ref._lifecycle.mounted ||
              ref.container._isDisposed) {
            return;
          }
          invalidated = true;
          ref.container._invalidators[ref._ownerKey]?.call(true);
        },
        fireImmediately: false,
        notifyObservers: false,
        isExternal: false,
      );
      ref.onDispose(sub.close);
      return sub.read();
    }
    return _readFrom(ref.container);
  }
}

// ------------------------------
// ProviderBase<State>
// ------------------------------
/// Base class for all providers.
abstract class ProviderBase<State> extends ProviderListenable<State> {
  /// Creates a provider base instance.
  const ProviderBase();

  /// Arguments used to define provider identity for families.
  Record? get args => null;

  /// Optional debug name for this provider.
  String? get name => null;

  /// Exposes [args] for Riverpod compatibility.
  Object? get argument => args;

  /// Creates a minification-safe, collision-free key from the provider [Type] and [args].
  ProviderKey get key =>
      ProviderKey(runtimeType, args ?? _InstanceIdentity(this));

  @override
  ProviderKey get originKey => key;

  /// Whether to auto-dispose when there are no listeners.
  bool get autoDispose => false;

  /// Delay before auto-disposal when unused.
  Duration get autoDisposeDelay => Duration.zero;

  /// Returns whether listeners and dependents should be notified when state transitions from [previous] to [next].
  bool updateShouldNotify(covariant State previous, covariant State next) =>
      previous != next;

  ProviderBase<dynamic>? get _delegatedOrigin => null;

  @override
  ProviderListenable<Selected> select<Selected>(
    Selected Function(State value) selector, {
    bool Function(Selected previous, Selected next)? equals,
  }) => ProviderSelect<State, Selected>(this, selector, equals: equals);

  @override
  State _readFrom(ProviderContainer container) =>
      container._readProvider<State>(this);

  @override
  ProviderSubscription<State> _listenIn(
    ProviderContainer container,
    void Function(State? previous, State next) onData, {
    required bool fireImmediately,
    required bool notifyObservers,
    bool isExternal = false,
  }) => container._listenProvider<State>(
    this,
    onData,
    fireImmediately: fireImmediately,
    notifyObservers: notifyObservers,
    isExternal: isExternal,
  );

  @override
  State _watchInRef(_RefCore ref) => ref._watchProvider<State>(this);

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
  ProviderSubscription(this._cancel, [T Function()? read]) : _read = read;
  final void Function() _cancel;
  final T Function()? _read;
  bool _closed = false;

  /// Whether this subscription has already been closed.
  bool get closed => _closed;

  /// Reads the current snapshot value associated with this subscription.
  T read() {
    if (_closed) {
      throw StateError('Cannot read from a closed ProviderSubscription.');
    }
    final reader = _read;
    if (reader == null) {
      throw StateError('This ProviderSubscription does not support read().');
    }
    return reader();
  }

  /// Cancels the subscription (idempotent).
  void close() {
    if (_closed) return;
    _closed = true;
    _cancel();
  }
}

/// Extension exposing `.notifier` for any [ProviderBase] or provider subclass.
extension ProviderNotifierCompat<S, P extends ProviderBase<S>> on P {
  /// Returns a provider that exposes the notifier/instance for this provider.
  Provider<P> get notifier => _NotifierProvider<P, S>(this, key);
}

/// Extension helpers for overriding synchronous [Provider]s and subclasses.
extension ProviderOverrideCompat<T> on Provider<T> {
  /// Creates an override for this provider using a compatible factory.
  ProviderOverride<T> overrideWith(dynamic override) {
    if (override is ProviderBase<T>) {
      return ProviderOverride<T>(this, override);
    }
    if (override is ProviderBase<T> Function()) {
      return ProviderOverride<T>(this, override());
    }
    if (override is T Function(Ref<T> ref)) {
      return ProviderOverride<T>(
        this,
        Provider<T>(
          (ref) => override(ref),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is T Function()) {
      return ProviderOverride<T>(
        this,
        Provider<T>(
          (_) => override(),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is Object? Function(Ref<T> ref)) {
      return ProviderOverride<T>(
        this,
        Provider<T>(
          (ref) => override(ref) as T,
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is Object? Function()) {
      return ProviderOverride<T>(
        this,
        Provider<T>(
          (_) => override() as T,
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    throw ArgumentError('Unsupported override for $runtimeType');
  }

  /// Creates an override that always returns [value].
  ProviderOverride<T> overrideWithValue(T value) {
    return ProviderOverride<T>(
      this,
      Provider<T>(
        (_) => value,
        autoDispose: autoDispose,
        autoDisposeDelay: autoDisposeDelay,
        name: name,
      ),
    );
  }

  /// Creates an override that can access the original notifier.
  ProviderOverride<T> overrideWithBuild(
    T Function(Ref<T> ref, Provider<T> notifier) builder,
  ) {
    return ProviderOverride<T>(
      this,
      Provider<T>(
        (ref) => builder(ref, this),
        autoDispose: autoDispose,
        autoDisposeDelay: autoDisposeDelay,
        name: name,
      ),
    );
  }
}

/// Extension helpers for overriding [AsyncProvider]s and subclasses.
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
          name: name,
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
          name: name,
        ),
      );
    }
    if (override is AsyncValue<T> Function(Ref<AsyncValue<T>>)) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        Provider<AsyncValue<T>>(
          (ref) => override(ref),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is AsyncValue<T> Function()) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        Provider<AsyncValue<T>>(
          (_) => override(),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is Object? Function(Ref<AsyncValue<T>> ref)) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        AsyncProvider<T>(
          (ref) => _unwrapDynamicAsyncOverride<T>(ref, override(ref)),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
        ),
      );
    }
    if (override is Object? Function()) {
      return ProviderOverride<AsyncValue<T>>(
        this,
        AsyncProvider<T>(
          (ref) => _unwrapDynamicAsyncOverride<T>(ref, override()),
          autoDispose: autoDispose,
          autoDisposeDelay: autoDisposeDelay,
          name: name,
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
        name: name,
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
        name: name,
      ),
    );
  }
}

/// Fallback override helpers when holding a raw [ProviderBase] reference.
extension BaseProviderOverrideCompat<S> on ProviderBase<S> {
  /// Creates an override for a generic [ProviderBase].
  ProviderOverride<S> overrideWith(ProviderBase<S> override) =>
      ProviderOverride<S>(this, override);

  /// Creates an override that always returns [value].
  ProviderOverride<S> overrideWithValue(S value) => ProviderOverride<S>(
    this,
    Provider<S>(
      (_) => value,
      autoDispose: autoDispose,
      autoDisposeDelay: autoDisposeDelay,
      name: name,
    ),
  );
}

FutureOr<T> _unwrapDynamicAsyncOverride<T>(
  Ref<AsyncValue<T>> ref,
  Object? res,
) {
  if (res is Future) {
    return res.then<T>((v) => v as T);
  }
  if (res is AsyncValue<T> && res is! T) {
    switch (res) {
      case AsyncData<T>(:final value, :final isRefreshing) when !isRefreshing:
        return value;
      case AsyncError<T>(:final error, :final stack):
        return Future<T>.error(error, stack);
      case AsyncData<T>() || AsyncLoading<T>():
        ref.state = res;
        final pending = Completer<T>();
        unawaited(pending.future.then((_) {}, onError: (_, _) {}));
        return pending.future;
    }
  }
  return res as T;
}

final class _NotifierProvider<P extends ProviderBase<S>, S> extends Provider<P> {
  _NotifierProvider(this._origin, ProviderKey originKey)
    : super.args(
        (originKey,),
        autoDispose: _origin.autoDispose,
        autoDisposeDelay: Duration.zero,
      );

  final P _origin;

  @override
  ProviderBase<dynamic>? get _delegatedOrigin => _origin;

  @override
  P build(Ref<P> ref) {
    final owner = ref.container._ownerContainerFor(_origin);
    final canonicalKey = owner._canonicalKey(_origin);
    final originNode = owner._ensureNode(_origin);
    originNode.addWatcher(owner);
    ref.onDispose(() => originNode.removeWatcher(owner));
    final provider = owner._providers[canonicalKey];
    if (provider is P) {
      return provider;
    }
    return _origin;
  }
}

// ------------------------------
// Provider<T> (synchronous)
// ------------------------------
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
    symbol: symbol ?? #defaultMutation,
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

// ------------------------------
// AsyncProvider<T> (asynchronous)
// Use [ref.emit] to bind streams; [build] may return [FutureOr].
// ------------------------------
class _FutureProvider<T> extends Provider<Future<T>> {
  _FutureProvider(this._origin)
      : super.args(
          (_origin.key,),
          autoDispose: true,
        );

  final AsyncProvider<T> _origin;

  @override
  ProviderBase<dynamic>? get _delegatedOrigin => _origin;

  @override
  Future<T> build(Ref<Future<T>> ref) {
    final av = ref.watch(_origin);
    if (av case AsyncData<T>(:final value, :final isRefreshing)
        when !isRefreshing) {
      return Future<T>.value(value);
    }
    if (av case AsyncError<T>(:final error, :final stack)) {
      final errComp = Completer<T>();
      unawaited(errComp.future.then((_) {}, onError: (_, _) {}));
      errComp.completeError(error, stack);
      return errComp.future;
    }

    final comp = Completer<T>();
    // Prevent unhandled errors when this future is stored without listeners.
    unawaited(comp.future.then((_) {}, onError: (_, _) {}));
    final owner = ref.container._ownerContainerFor(_origin);
    late final ProviderSubscription<AsyncValue<T>> cancel;
    void onContainerReset() {
      cancel.close();
      if (!comp.isCompleted) {
        comp.completeError(CancelledMutation('container reset'));
      }
    }

    owner._resetCleanups.add(onContainerReset);
    cancel = owner._listenLocal<AsyncValue<T>>(
      _origin,
      (_, next) {
        switch (next) {
          case AsyncData<T>(:final value, :final isRefreshing)
              when !isRefreshing:
            if (!comp.isCompleted) comp.complete(value);
          case AsyncError<T>(:final error, :final stack):
            if (!comp.isCompleted) comp.completeError(error, stack);
          default:
            break;
        }
      },
      fireImmediately: false,
      notifyObservers: false,
      isExternal: false,
    );
    unawaited(
      comp.future
          .whenComplete(() {
            owner._resetCleanups.remove(onContainerReset);
            cancel.close();
          })
          .then((_) {}, onError: (_, _) {}),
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
        'Override build(ref) in your subclass, or use AsyncProvider((ref) async => ...).',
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
    symbol: symbol ?? #defaultMutation,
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
  bool operator ==(Object other) =>
      identical(this, other) || other is IdleMutationState<T>;

  @override
  int get hashCode => (IdleMutationState).hashCode;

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

typedef _MutationKey = (ProviderKey, Symbol, Type);

/// Provider token that exposes mutation state via `ref.watch(token)`.
final class MutationToken<T> extends ProviderBase<MutationState<T>> {
  /// Creates a mutation token owned by [owner] and identified by [symbol].
  const MutationToken({required this.owner, required this.symbol});
  final ProviderBase<dynamic> owner;
  final Symbol symbol;

  Type get _resultType => T;

  @override
  ProviderBase<dynamic>? get _delegatedOrigin => owner;

  @override
  Record? get args => (owner.key, symbol, T);

  @override
  bool get autoDispose => true; // トークンは未購読なら破棄してよい

  /// Creates the initial mutation state for this token.
  MutationState<T> initialState() => const IdleMutationState();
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

final class _LocalizeToChildSignal {
  const _LocalizeToChildSignal();
}

final class _ProbeContext {
  _ProbeContext({
    required this.ancestor,
    required this.descendant,
  });

  final ProviderContainer ancestor;
  final ProviderContainer descendant;
  bool isActive = true;
  bool localizedToChild = false;
  final Map<Object, (bool existed, Object? previousValue)> cacheUndoLog = {};

  bool isScopeOverriddenBelowAncestor(Scope<dynamic> scope) {
    ProviderContainer? cur = descendant;
    while (cur != null && !identical(cur, ancestor)) {
      if (cur._scopes.containsKey(scope)) return true;
      cur = cur.parent;
    }
    return false;
  }

  bool isProviderLocalizedBelowAncestor(ProviderBase<dynamic> dep) {
    final depOwner = descendant._ownerContainerFor(dep);
    ProviderContainer? cur = ancestor;
    while (cur != null) {
      if (identical(cur, depOwner)) return false;
      cur = cur.parent;
    }
    return true;
  }
}

final class _NodeEvent<T> {
  const _NodeEvent(this.seq, this.value);
  final int seq;
  final T value;
}

abstract class _Node<State> {
  _Node(
    this.key, {
    required this.autoDispose,
    required this.autoDisposeDelay,
    required bool Function(State previous, State next) shouldNotify,
  }) : _shouldNotify = shouldNotify;

  final ProviderKey key;
  final bool Function(State previous, State next) _shouldNotify;

  State get state;
  set state(State s);

  // --- Version & observer deduplication ---
  bool _disposed = false;
  int _version = 0;
  int _lastObserverNotifiedSeq = 0;

  // --- autoDispose 管理 ---
  final bool autoDispose;
  final Duration autoDisposeDelay;
  int _watchers = 0;
  int _externalWatchers = 0;
  int _keeps = 0;
  Timer? _disposeTimer;

  // --- Ref lifecycle tracking ---
  final List<_RefLifecycle> _refLifecycles = [];

  void _cancelDisposeTimer() {
    _disposeTimer?.cancel();
    _disposeTimer = null;
  }

  void addWatcher(ProviderContainer c, {bool external = false}) {
    if (_disposed) return;
    _watchers++;
    if (external) _externalWatchers++;
    _cancelDisposeTimer();
  }

  void removeWatcher(ProviderContainer c, {bool external = false}) {
    if (_watchers > 0) _watchers--;
    if (external && _externalWatchers > 0) _externalWatchers--;
    _maybeScheduleDispose(c);
  }

  KeepAliveLink keepAlive(ProviderContainer c) {
    if (_disposed) return KeepAliveLink._(() {});
    _keeps++;
    _cancelDisposeTimer();
    return KeepAliveLink._(() {
      if (_keeps > 0) _keeps--;
      _maybeScheduleDispose(c);
    });
  }

  void _maybeScheduleDispose(ProviderContainer c) {
    if (_disposed || c._isDisposed || !autoDispose) return;
    if (_watchers == 0 && _keeps == 0) {
      if (_disposeTimer != null) return;
      final delay = autoDisposeDelay;
      _disposeTimer = Timer(delay, () {
        _disposeTimer = null;
        if (_disposed || c._isDisposed) return;
        if (_watchers == 0 && _keeps == 0 && identical(c._nodes[key], this)) {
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
    required super.shouldNotify,
  });

  T _state;

  final _controller = StreamController<_NodeEvent<T>>.broadcast();

  @override
  T get state => _state;

  @override
  set state(T s) {
    if (_disposed || _controller.isClosed) return;
    final prev = _state;
    _state = s;
    if (_shouldNotify(prev, s)) {
      final seq = ++_version;
      _controller.add(_NodeEvent<T>(seq, s));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelDisposeTimer();
    runDisposers();
    _controller.close();
  }
}

/// Async nodes store provider state as `S` (typically `AsyncValue<T>`).
final class _AsyncNode<S> extends _Node<S> {
  _AsyncNode(
    super.key,
    this._state, {
    required super.autoDispose,
    required super.autoDisposeDelay,
    required super.shouldNotify,
  });

  S _state;
  int _buildId = 0;
  StreamSubscription<dynamic>? _sub;

  final _controller = StreamController<_NodeEvent<S>>.broadcast();

  @override
  S get state => _state;

  @override
  set state(S s) {
    if (_disposed || _controller.isClosed) return;
    final prev = _state;
    _state = s;
    if (_shouldNotify(prev, s)) {
      final seq = ++_version;
      _controller.add(_NodeEvent<S>(seq, s));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelDisposeTimer();
    runDisposers();
    _sub?.cancel();
    _sub = null;
    _controller.close();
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
  /// Creates a container with an optional [parent], [overrides], and [observers].
  ProviderContainer({
    this.parent,
    List<Override> overrides = const [],
    List<ProviderObserver> observers = const [],
  }) {
    _observers = observers;
    for (final o in overrides) {
      if (o is ScopeOverride<dynamic>) {
        _scopes[o.scope] = o.value;
      } else if (o is ProviderOverride<dynamic>) {
        final originKey = o.origin.key;
        _origins[originKey] = o.origin;
        _providerOverrides[originKey] = o.override;
        final overrideKey = o.override.key;
        if (overrideKey != originKey) {
          _overrideToOriginKey[overrideKey] = originKey;
        }
      }
    }
  }

  /// Optional parent container for nested scopes and inherited providers.
  final ProviderContainer? parent;

  final Map<ProviderKey, _Node<dynamic>> _nodes = {};
  final Map<ProviderKey, List<void Function()>> _pendingDisposers = {};
  final Map<ProviderKey, List<_RefLifecycle>> _pendingRefLifecycles = {};
  final Map<ProviderKey, List<_PendingKeepAlive>> _pendingKeepAlives = {};
  final Map<ProviderKey, ProviderBase<dynamic>> _origins = {};
  final Map<ProviderKey, ProviderBase<dynamic>> _providers = {};
  final Map<ProviderKey, ProviderKey> _overrideToOriginKey = {};
  final Map<ProviderKey, Set<ProviderKey>> _dependencies = {};
  final Map<ProviderKey, Set<ProviderKey>> _dependents = {};
  final Map<ProviderKey, Map<ProviderKey, int>> _depVersions = {};
  final Map<ProviderKey, Set<ProviderKey>> _recordedDependencies = {};
  final Map<ProviderKey, Set<Scope<dynamic>>> _scopeDependencies = {};
  final Map<Object, Object?> _cache = {};
  final Map<Scope<dynamic>, dynamic> _scopes = {};
  final Map<ProviderKey, ProviderBase<dynamic>> _providerOverrides = {};
  final Map<ProviderKey, void Function(bool keepPrevious)> _invalidators = {};
  late final List<ProviderObserver> _observers;
  final List<void Function()> _resetCleanups = [];
  final Map<_MutationKey, int> _activeMutationRuns = {};
  int _nextMutationRunId = 0;
  bool _isDisposed = false;
  int _epoch = 0;

  ProviderKey _canonicalKey(ProviderBase<dynamic> provider) {
    final raw = provider.key;
    ProviderContainer? cur = this;
    while (cur != null) {
      final mapped = cur._overrideToOriginKey[raw];
      if (mapped != null) return mapped;
      cur = cur.parent;
    }
    return raw;
  }

  ProviderBase<dynamic>? _lookupProviderOverride(ProviderKey key) {
    ProviderContainer? cur = this;
    while (cur != null) {
      final ov = cur._providerOverrides[key];
      if (ov != null) return ov;
      cur = cur.parent;
    }
    return null;
  }

  /// Whether this container has been disposed.
  bool get isDisposed => _isDisposed;

  // Mutationストア: (ownerKey, symbol, resultType) -> state/stream
  final Map<_MutationKey, MutationState<dynamic>> _mutations = {};
  final Map<_MutationKey, StreamController<MutationState<dynamic>>>
      _mutationStreams = {};

  // Concurrency 管理（tokenKey -> 状態）
  final Map<_MutationKey, _TokenConcurrencyState> _concStates = {};

  /// Reads the current snapshot value of [provider] (or a `.select(...)` slice).
  S read<S>(ProviderListenable<S> provider) {
    _checkNotDisposed();
    return provider._readFrom(this);
  }

  S _readProvider<S>(ProviderBase<S> provider) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    return owner._readLocal<S>(provider);
  }

  S _readLocal<S>(ProviderBase<S> provider) {
    _checkNotDisposed();
    final _Node<dynamic> n = _ensureNode(provider);
    n.scheduleDisposeIfNeeded(this);
    return n.state as S;
  }

  /// Subscribes to [provider] (or a `.select(...)` slice) changes and returns a cancel handle.
  ProviderSubscription<S> listen<S>(
    ProviderListenable<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) {
    _checkNotDisposed();
    return provider._listenIn(
      this,
      onData,
      fireImmediately: fireImmediately,
      notifyObservers: true,
      isExternal: true,
    );
  }

  ProviderSubscription<S> _listenProvider<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    required bool fireImmediately,
    bool notifyObservers = true,
    bool isExternal = false,
  }) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    return owner._listenLocal<S>(
      provider,
      onData,
      fireImmediately: fireImmediately,
      notifyObservers: notifyObservers,
      isExternal: isExternal,
    );
  }

  ProviderSubscription<S> _listenLocal<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    required bool fireImmediately,
    bool notifyObservers = true,
    bool isExternal = false,
  }) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    final _Node<dynamic> n = _ensureNode(provider);
    n.addWatcher(this, external: isExternal);
    var previous = n.state as S;
    void handleEvent(_NodeEvent<dynamic> event) {
      final typedNext = event.value as S;
      if (notifyObservers && n._lastObserverNotifiedSeq != event.seq) {
        n._lastObserverNotifiedSeq = event.seq;
        final actualProvider = _providers[key] ?? provider;
        _notifyDidUpdate(actualProvider, previous, typedNext);
      }
      onData(previous, typedNext);
      previous = typedNext;
    }

    late final StreamSubscription<_NodeEvent<dynamic>> sub;
    if (n is _SyncNode) {
      sub = n._controller.stream.listen(handleEvent);
    } else if (n is _AsyncNode) {
      sub = n._controller.stream.listen(handleEvent);
    } else {
      throw StateError('Unknown node type');
    }
    // 現在値を即時通知（Riverpod互換）
    if (fireImmediately) {
      if (notifyObservers) {
        final actualProvider = _providers[key] ?? provider;
        _notifyDidUpdate(actualProvider, null, previous);
      }
      onData(null, previous);
    }
    return ProviderSubscription<S>(
      () {
        sub.cancel();
        n.removeWatcher(this, external: isExternal);
      },
      () {
        _checkNotDisposed();
        return n.state as S;
      },
    );
  }

  /// Invalidates [provider] and optionally keeps the previous value.
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    owner._invalidateTyped(provider, keepPrevious: keepPrevious);
  }

  void _invalidateByKey(
    ProviderKey key, {
    bool keepPrevious = true,
    bool discardPrevious = false,
  }) {
    final origin = _origins[key] ?? _providers[key];
    if (origin == null) return;
    _invalidateTyped(
      origin,
      canonicalKey: key,
      keepPrevious: keepPrevious,
      discardPrevious: discardPrevious,
    );
  }

  void _invalidateTyped(
    ProviderBase<dynamic> provider, {
    ProviderKey? canonicalKey,
    bool keepPrevious = true,
    bool discardPrevious = false,
  }) {
    _checkNotDisposed();
    final key = canonicalKey ?? _canonicalKey(provider);
    final actualProvider = _lookupProviderOverride(key) ?? provider;
    _Node<dynamic>? node = _nodes[key];
    if (node is _SyncNode && node._controller.isClosed) {
      _nodes.remove(key);
      node = null;
    } else if (node is _AsyncNode && node._controller.isClosed) {
      _nodes.remove(key);
      node = null;
    }
    node ??= _ensureNode(provider);

    if (actualProvider is Provider) {
      try {
        _rebuildSync(
          key,
          actualProvider,
          node as _SyncNode<dynamic>,
        );
      } finally {
        node.scheduleDisposeIfNeeded(this);
      }
      return;
    }

    if (actualProvider is AsyncProvider) {
      final asyncNode = node as _AsyncNode<dynamic>;
      final ap = actualProvider as dynamic;

      final cur = asyncNode.state;
      final hasPrev = !discardPrevious && cur is AsyncValue && cur.hasValue;
      final prev = hasPrev ? cur.valueOrNull : null;

      // 再構築準備: disposer & stream cancel
      asyncNode._cancelDisposeTimer();
      asyncNode.runDisposers();
      asyncNode._sub?.cancel();
      asyncNode._sub = null;
      _attachDependencyListener(key, asyncNode);

      if (keepPrevious && hasPrev) {
        asyncNode.state = ap.makeRefreshing(prev);
      } else {
        asyncNode.state = ap.makeLoading(prev);
      }

      final deps = <ProviderKey>{};
      final recordedDeps = <ProviderKey>{};
      final scopeDeps = <Scope<dynamic>>{};
      final depVersions = <ProviderKey, int>{};
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        depsCollector: deps,
        recordedDepsCollector: recordedDeps,
        scopeDepsCollector: scopeDeps,
        depVersionsCollector: depVersions,
      );
      final buildId = ++asyncNode._buildId;
      try {
        final res = actualProvider._buildWithCore(ref);

        if (res is Future) {
          ref._asyncSuspended = true;
          if (!asyncNode._disposed &&
              !asyncNode._controller.isClosed &&
              asyncNode._buildId == buildId &&
              identical(_nodes[key], asyncNode)) {
            _setDependencies(
              key,
              Set<ProviderKey>.of(deps),
              Set<ProviderKey>.of(recordedDeps),
              Set<Scope<dynamic>>.of(scopeDeps),
              Map<ProviderKey, int>.of(depVersions),
            );
          }
          res.then(
            (value) {
              if (_isDisposed ||
                  asyncNode._disposed ||
                  asyncNode._controller.isClosed ||
                  asyncNode._buildId != buildId ||
                  !identical(_nodes[key], asyncNode)) {
                return;
              }
              asyncNode.state = ap.makeData(value);
            },
            onError: (e, st) {
              if (_isDisposed ||
                  asyncNode._disposed ||
                  asyncNode._controller.isClosed ||
                  asyncNode._buildId != buildId ||
                  !identical(_nodes[key], asyncNode)) {
                return;
              }
              asyncNode.state = hasPrev
                  ? ap.makeError(e, st, prev)
                  : ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() {
            if (_isDisposed ||
                asyncNode._disposed ||
                asyncNode._controller.isClosed ||
                asyncNode._buildId != buildId ||
                !identical(_nodes[key], asyncNode)) {
              return;
            }
            _finalizeAsyncDependencies(
              key,
              deps,
              recordedDeps,
              scopeDeps,
              depVersions,
            );
            asyncNode.scheduleDisposeIfNeeded(this);
          });
        } else {
          if (!asyncNode._disposed &&
              asyncNode._buildId == buildId &&
              identical(_nodes[key], asyncNode)) {
            _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
            asyncNode.state = ap.makeData(res);
            asyncNode.scheduleDisposeIfNeeded(this);
          }
        }
      } catch (e, st) {
        if (!asyncNode._disposed &&
            asyncNode._buildId == buildId &&
            identical(_nodes[key], asyncNode)) {
          _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
          asyncNode.state = hasPrev
              ? ap.makeError(e, st, prev)
              : ap.makeError(e, st);
          _notifyDidFail(actualProvider, e, st);
          asyncNode.scheduleDisposeIfNeeded(this);
        }
      }
      return;
    }
  }

  /// Rebuilds a synchronous [Provider] and returns its new value.
  T refresh<T>(Provider<T> provider) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    if (!identical(owner, this)) {
      return owner.refresh<T>(provider);
    }
    final key = _canonicalKey(provider);
    final actualProvider = _lookupProviderOverride(key) ?? provider;
    final node = _ensureNode(provider) as _SyncNode<dynamic>;
    try {
      return _rebuildSync(key, actualProvider as Provider<dynamic>, node) as T;
    } finally {
      node.scheduleDisposeIfNeeded(this);
    }
  }

  /// Rebuilds an async [AsyncProvider] and returns its future value.
  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    if (!identical(owner, this)) {
      return owner.refreshValue<T>(provider, keepPrevious: keepPrevious);
    }
    final key = _canonicalKey(provider);
    final actualProvider = _lookupProviderOverride(key) ?? provider;
    final rawNode = _ensureNode(provider);
    if (actualProvider is Provider) {
      final AsyncValue<T> nextAv;
      try {
        nextAv = _rebuildSync(
          key,
          actualProvider,
          rawNode as _SyncNode<dynamic>,
        ) as AsyncValue<T>;
      } finally {
        rawNode.scheduleDisposeIfNeeded(this);
      }
      return switch (nextAv) {
        AsyncData<T>(:final value, :final isRefreshing) when !isRefreshing =>
          Future<T>.value(value),
        AsyncError<T>(:final error, :final stack) =>
          Future<T>.error(error, stack),
        _ => read<Future<T>>(provider.future),
      };
    }

    final node = rawNode as _AsyncNode<dynamic>;
    final ap = actualProvider as dynamic;
    final cur = node.state as AsyncValue<dynamic>;
    final hasPrev = cur.hasValue;
    final prev = hasPrev ? cur.valueOrNull : null;

    node._cancelDisposeTimer();
    node.runDisposers();
    _attachDependencyListener(key, node);
    node._sub?.cancel();
    node._sub = null;

    if (keepPrevious && hasPrev) {
      node.state = ap.makeRefreshing(prev);
    } else {
      node.state = ap.makeLoading(hasPrev ? prev : null);
    }

    final deps = <ProviderKey>{};
    final recordedDeps = <ProviderKey>{};
    final scopeDeps = <Scope<dynamic>>{};
    final depVersions = <ProviderKey, int>{};
    final ref = _RefCore._(
      this,
      key,
      isBuild: true,
      depsCollector: deps,
      recordedDepsCollector: recordedDeps,
      scopeDepsCollector: scopeDeps,
      depVersionsCollector: depVersions,
    );
    final buildId = ++node._buildId;
    try {
      final res = (actualProvider as AsyncProvider<dynamic>)._buildWithCore(ref);
      if (res is Future) {
        ref._asyncSuspended = true;
        if (!node._disposed &&
            !node._controller.isClosed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          _setDependencies(
            key,
            Set<ProviderKey>.of(deps),
            Set<ProviderKey>.of(recordedDeps),
            Set<Scope<dynamic>>.of(scopeDeps),
            Map<ProviderKey, int>.of(depVersions),
          );
        }
        return res.then<T>(
          (value) {
            if (!_isDisposed &&
                !node._disposed &&
                !node._controller.isClosed &&
                node._buildId == buildId &&
                identical(_nodes[key], node)) {
              node.state = ap.makeData(value);
              _finalizeAsyncDependencies(
                key,
                deps,
                recordedDeps,
                scopeDeps,
                depVersions,
              );
              node.scheduleDisposeIfNeeded(this);
            }
            return value as T;
          },
          onError: (Object e, StackTrace st) {
            if (!_isDisposed &&
                !node._disposed &&
                !node._controller.isClosed &&
                node._buildId == buildId &&
                identical(_nodes[key], node)) {
              node.state = hasPrev
                  ? ap.makeError(e, st, prev)
                  : ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
              _finalizeAsyncDependencies(
                key,
                deps,
                recordedDeps,
                scopeDeps,
                depVersions,
              );
              node.scheduleDisposeIfNeeded(this);
            }
            return Future<T>.error(e, st);
          },
        );
      } else {
        if (!_isDisposed &&
            !node._disposed &&
            !node._controller.isClosed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          node.state = ap.makeData(res);
          _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
          node.scheduleDisposeIfNeeded(this);
        }
        return Future<T>.value(res as T);
      }
    } catch (e, st) {
      if (!_isDisposed &&
          !node._disposed &&
          !node._controller.isClosed &&
          node._buildId == buildId &&
          identical(_nodes[key], node)) {
        node.state = hasPrev
            ? ap.makeError(e, st, prev)
            : ap.makeError(e, st);
        _notifyDidFail(actualProvider, e, st);
        _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
        node.scheduleDisposeIfNeeded(this);
      }
      return Future<T>.error(e, st);
    }
  }

  /// Executes a [Call] with its configured concurrency policy.
  Future<R> invoke<R, State>(Call<R, State> call) async {
    _checkNotDisposed();
    final owner = _ownerContainerFor(call.owner);
    if (!identical(owner, this)) {
      return owner.invoke<R, State>(call);
    }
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

  // ---- concurrent: 即実行（破棄/リセット後は MutationState を汚染しない） ----
  Future<R> _executeSimple<R, State>(Call<R, State> call) async {
    call.ensureOwner(this);
    final tok = call.token;
    final ownerKey = _canonicalKey(call.owner);
    final keepLink = _keepAlive(ownerKey);
    final startEpoch = _epoch;
    final mutKey = tok != null ? _mutationKey(tok) : null;
    if (mutKey != null) _incActiveMutation(mutKey);
    final core = _RefCore._(this, ownerKey);
    final ref = Ref<State>._(core);

    if (tok != null) _setMutation<R>(tok, PendingMutationState<R>());

    try {
      final result = await call.body(ref);
      if (tok != null && !_isDisposed && _epoch == core._containerEpoch) {
        _setMutation<R>(tok, SuccessMutationState<R>(result));
      }
      return result;
    } catch (e, st) {
      if (tok != null &&
          e is! CancelledMutation &&
          !_isDisposed &&
          _epoch == core._containerEpoch) {
        _setMutation<R>(tok, ErrorMutationState<R>(e, st));
      }
      rethrow;
    } finally {
      core._disposeCallScope();
      keepLink.close();
      if (mutKey != null) _decActiveMutation(mutKey, startEpoch);
    }
  }

  // ---- queue: FIFOで直列実行 ----
  Future<R> _enqueue<R, State>(_MutationKey key, Call<R, State> call) {
    final state = _stateFor(key);
    final completer = Completer<R>();
    final startEpoch = _epoch;
    _incActiveMutation(key);
    state.queue.add(
      _QueuedCall<R, State>(call, completer, startEpoch),
    );
    _startNextIfIdle(key);
    return completer.future;
  }

  void _startNextIfIdle(_MutationKey key) {
    if (_isDisposed) return;
    final state = _stateFor(key);
    if (state.active != null) return;
    if (state.queue.isEmpty) return;
    final _QueuedOp item = state.queue.removeAt(0);

    final runId = ++_nextMutationRunId;
    state.active = _Active(runId);

    item.run(this, key, runId).whenComplete(() {
      if (identical(_concStates[key], state) && state.active?.runId == runId) {
        state.active = null;
      }
      if (!_isDisposed) {
        if (state.queue.isNotEmpty) {
          _startNextIfIdle(key);
        } else if (identical(_concStates[key], state) &&
            state.active == null &&
            (_activeMutationRuns[key] ?? 0) == 0) {
          _concStates.remove(key);
        }
      }
    });
  }

  // ---- restart: 既存実行をキャンセル扱い、新しいものだけ実行 ----
  Future<R> _restart<R, State>(_MutationKey key, Call<R, State> call) {
    final state = _stateFor(key);

    // 実行中を「無効化」 (= runId差し替え)。キューは破棄（Dropped）
    state.active = null;
    if (state.queue.isNotEmpty) {
      for (final q in state.queue) {
        q.drop(this, key, DroppedMutation('restart: queue cleared'));
      }
      state.queue.clear();
    }

    final runId = ++_nextMutationRunId;
    state.active = _Active(runId);
    final startEpoch = _epoch;
    _incActiveMutation(key);

    return _executeTracked<R, State>(key, runId, call).whenComplete(() {
      if (identical(_concStates[key], state) && state.active?.runId == runId) {
        state.active = null;
      }
      _decActiveMutation(key, startEpoch);
    });
  }

  // ---- dropLatest: 実行中なら捨てる ----
  Future<R> _dropLatest<R, State>(_MutationKey key, Call<R, State> call) {
    final state = _stateFor(key);
    if (state.active != null) {
      return Future<R>.error(DroppedMutation('dropLatest: busy'));
    }
    final runId = ++_nextMutationRunId;
    state.active = _Active(runId);
    final startEpoch = _epoch;
    _incActiveMutation(key);
    return _executeTracked<R, State>(key, runId, call).whenComplete(() {
      if (identical(_concStates[key], state) && state.active?.runId == runId) {
        state.active = null;
      }
      _decActiveMutation(key, startEpoch);
    });
  }

  /// Executes a tracked call and updates state only for the current run id.
  Future<R> _executeTracked<R, State>(
    _MutationKey key,
    int runId,
    Call<R, State> call,
  ) async {
    call.ensureOwner(this);
    final tok = call.token!;
    final ownerKey = _canonicalKey(call.owner);
    final keepLink = _keepAlive(ownerKey);
    final core = _RefCore._(
      this,
      ownerKey,
      mutationKey: key,
      runId: runId,
    );
    final ref = Ref<State>._(core);

    // 開始 -> Pending
    _setMutation<R>(tok, PendingMutationState<R>());

    try {
      final result = await call.body(ref);

      if (!_isDisposed &&
          _epoch == core._containerEpoch &&
          _isRunCurrent(key, runId)) {
        _setMutation<R>(tok, SuccessMutationState<R>(result));
      } else {
        throw CancelledMutation('runId changed during execution');
      }
      return result;
    } catch (e, st) {
      if (e is CancelledMutation) {
        return Future<R>.error(e, st);
      }
      if (!_isDisposed &&
          _epoch == core._containerEpoch &&
          _isRunCurrent(key, runId)) {
        _setMutation<R>(tok, ErrorMutationState<R>(e, st));
      }
      return Future<R>.error(e, st);
    } finally {
      core._disposeCallScope();
      keepLink.close();
    }
  }

  // --- Concurrency helpers ---
  _TokenConcurrencyState _stateFor(_MutationKey key) =>
      _concStates.putIfAbsent(key, () => _TokenConcurrencyState());

  void _incActiveMutation(_MutationKey key) {
    if (_isDisposed) return;
    _activeMutationRuns[key] = (_activeMutationRuns[key] ?? 0) + 1;
  }

  void _decActiveMutation(_MutationKey key, int startEpoch) {
    if (_isDisposed || _epoch != startEpoch) return;
    final cur = _activeMutationRuns[key];
    if (cur == null) return;
    if (cur <= 1) {
      _activeMutationRuns.remove(key);
      final conc = _concStates[key];
      if (conc != null && conc.active == null && conc.queue.isEmpty) {
        _concStates.remove(key);
      }
    } else {
      _activeMutationRuns[key] = cur - 1;
    }
  }

  bool _isRunCurrent(_MutationKey key, int runId) {
    if (_isDisposed) return false;
    final st = _concStates[key];
    return st != null && st.active != null && st.active!.runId == runId;
  }

  /// Reads the value for [s] (searching ancestor containers if nested), throwing if not provided.
  T getScope<T>(Scope<T> s) {
    _checkNotDisposed();
    if (_scopes.containsKey(s)) {
      return _scopes[s] as T;
    }
    final p = parent;
    if (p != null) {
      return p.getScope<T>(s);
    }
    throw StateError(
      'Scope value not provided: ${s.debugName ?? s.toString()}',
    );
  }

  /// Purges cached state, resets mutations, cancels in-flight runs via epoch bump,
  /// disposes un-watched provider nodes, and rebuilds actively watched nodes fresh
  /// (`keepPrevious: false`) while preserving scopes, overrides, and observers.
  void reset() {
    _checkNotDisposed();
    _epoch++;

    final resetCallbacks = List<void Function()>.of(_resetCleanups);
    _resetCleanups.clear();
    for (final cb in resetCallbacks) {
      try {
        cb();
      } catch (_) {}
    }

    for (final entry in _concStates.entries) {
      final state = entry.value;
      state.active = null;
      for (final q in state.queue) {
        q.drop(this, entry.key, CancelledMutation('container reset'));
      }
      state.queue.clear();
    }
    _concStates.clear();
    _activeMutationRuns.clear();
    _cache.clear();
    _mutations.clear();

    // Release keepAlive pins and any pending build buffers from the previous session.
    _pendingKeepAlives.clear();
    _pendingDisposers.clear();
    for (final lifecycles in _pendingRefLifecycles.values) {
      for (final lc in lifecycles) {
        lc.mounted = false;
      }
    }
    _pendingRefLifecycles.clear();
    for (final node in _nodes.values) {
      node._keeps = 0;
    }

    // Compute topological rebuild order of externally watched nodes while graph is intact.
    final allKeys = _nodes.keys.toList();
    final visited = <ProviderKey>{};
    final orderedAll = <ProviderKey>[];
    void visit(ProviderKey key) {
      if (!visited.add(key)) return;
      final deps = _recordedDependencies[key] ?? _dependencies[key];
      if (deps != null) {
        for (final dep in deps) {
          if (_nodes.containsKey(dep)) {
            visit(dep);
          }
        }
      }
      orderedAll.add(key);
    }

    for (final key in allKeys) {
      visit(key);
    }

    final orderedExternal = <ProviderKey>[
      for (final key in orderedAll)
        if ((_nodes[key]?._externalWatchers ?? 0) > 0) key,
    ];

    // Detach internal dependency edges of externally watched nodes before evicting
    // internal-only nodes so conditional/dropped dependencies are cleanly disposed
    // and freshly watched dependencies re-register watchers properly.
    for (final key in orderedExternal) {
      _clearDependencies(key);
    }

    // Evict all nodes without external watchers from RAM.
    while (true) {
      final unwatchedKeys = _nodes.entries
          .where((e) => e.value._externalWatchers == 0)
          .map((e) => e.key)
          .toList();
      if (unwatchedKeys.isEmpty) break;
      for (final key in unwatchedKeys) {
        _disposeNode(key);
      }
    }

    // Close any orphaned mutation stream controllers that have no active watched MutationToken node.
    final activeMutationKeys = <_MutationKey>{};
    for (final provider in _providers.values) {
      if (provider is MutationToken<dynamic>) {
        activeMutationKeys.add(_mutationKey(provider));
      }
    }
    for (final mutKey in _mutationStreams.keys.toList()) {
      if (!activeMutationKeys.contains(mutKey)) {
        _mutationStreams.remove(mutKey)?.close();
      }
    }

    for (final key in orderedExternal) {
      final provider = _providers[key];
      final node = _nodes[key];
      if (provider == null || node == null) continue;
      if (provider is MutationToken<dynamic>) {
        final idle = (provider as dynamic).initialState();
        node.state = idle;
      } else {
        _invalidateByKey(
          key,
          keepPrevious: false,
          discardPrevious: true,
        );
      }
    }
  }

  /// Disposes the container and all owned provider nodes.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _epoch++;

    _resetCleanups.clear();

    for (final entry in _concStates.entries) {
      final state = entry.value;
      state.active = null;
      for (final q in state.queue) {
        q.drop(this, entry.key, CancelledMutation('container disposed'));
      }
      state.queue.clear();
    }
    _concStates.clear();
    _activeMutationRuns.clear();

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

    _pendingDisposers.clear();
    for (final lifecycles in _pendingRefLifecycles.values) {
      for (final lc in lifecycles) {
        lc.mounted = false;
      }
    }
    _pendingRefLifecycles.clear();
    _pendingKeepAlives.clear();
    _origins.clear();
    _providers.clear();
    _overrideToOriginKey.clear();
    _dependencies.clear();
    _dependents.clear();
    _depVersions.clear();
    _recordedDependencies.clear();
    _scopeDependencies.clear();
    _invalidators.clear();
  }

  void _checkNotDisposed() {
    if (_isDisposed) {
      throw StateError('ProviderContainer is disposed.');
    }
  }

  // ------ Parent-child container resolution ------

  ProviderContainer _ownerContainerFor(ProviderBase<dynamic> provider) {
    final key = _canonicalKey(provider);
    if (_nodes.containsKey(key) || _providerOverrides.containsKey(key)) {
      return this;
    }
    final delegated = provider._delegatedOrigin;
    if (delegated != null) {
      return _ownerContainerFor(delegated);
    }
    if (parent == null) {
      return this;
    }
    final candidate = parent!._ownerContainerFor(provider);
    if (!_hasAnyOverridesBetween(candidate, this)) {
      return candidate;
    }
    if (candidate._nodes.containsKey(key)) {
      if (_dependsOnOverridesBetween(
        candidate,
        this,
        key,
        <ProviderKey>{},
      )) {
        return this;
      }
      return candidate;
    }
    final probe = _ProbeContext(ancestor: candidate, descendant: this);
    final builtOnCandidate = candidate._probeEnsureNode(provider, probe);
    return builtOnCandidate ? candidate : this;
  }

  static bool _hasAnyOverridesBetween(
    ProviderContainer ancestor,
    ProviderContainer descendant,
  ) {
    ProviderContainer? cur = descendant;
    while (cur != null && !identical(cur, ancestor)) {
      if (cur._scopes.isNotEmpty || cur._providerOverrides.isNotEmpty) {
        return true;
      }
      cur = cur.parent;
    }
    return false;
  }

  static ProviderContainer? _findHolderAtOrAbove(
    ProviderContainer start,
    ProviderKey key,
  ) {
    ProviderContainer? cur = start;
    while (cur != null) {
      if (cur._nodes.containsKey(key) ||
          cur._recordedDependencies.containsKey(key) ||
          cur._scopeDependencies.containsKey(key)) {
        return cur;
      }
      cur = cur.parent;
    }
    return null;
  }

  static bool _dependsOnOverridesBetween(
    ProviderContainer ancestor,
    ProviderContainer descendant,
    ProviderKey key,
    Set<ProviderKey> visited,
  ) {
    if (!visited.add(key)) return false;

    // Direct provider override or already-localized node below ancestor?
    ProviderContainer? cur = descendant;
    while (cur != null && !identical(cur, ancestor)) {
      if (cur._providerOverrides.containsKey(key) ||
          cur._nodes.containsKey(key)) {
        return true;
      }
      cur = cur.parent;
    }

    final holder = _findHolderAtOrAbove(ancestor, key);
    if (holder == null) return false;

    final scopes = holder._scopeDependencies[key];
    if (scopes != null && scopes.isNotEmpty) {
      ProviderContainer? c = descendant;
      while (c != null && !identical(c, ancestor)) {
        for (final s in scopes) {
          if (c._scopes.containsKey(s)) return true;
        }
        c = c.parent;
      }
    }

    final deps = holder._recordedDependencies[key] ?? holder._dependencies[key];
    if (deps != null) {
      for (final dep in deps) {
        if (_dependsOnOverridesBetween(ancestor, descendant, dep, visited)) {
          return true;
        }
      }
    }
    return false;
  }

  bool _probeEnsureNode(ProviderBase<dynamic> provider, _ProbeContext probe) {
    try {
      _ensureNode(provider, probe: probe);
      return !probe.localizedToChild;
    } on _LocalizeToChildSignal {
      return false;
    } finally {
      probe.isActive = false;
    }
  }

  void _rollbackProbeCache(_ProbeContext? probe) {
    if (probe == null || probe.cacheUndoLog.isEmpty) return;
    for (final entry in probe.cacheUndoLog.entries) {
      final (existed, prevVal) = entry.value;
      if (existed) {
        _cache[entry.key] = prevVal;
      } else {
        _cache.remove(entry.key);
      }
    }
    probe.cacheUndoLog.clear();
  }

  void _abortPendingBuild(
    ProviderKey key,
    Set<ProviderKey> deps, [
    _ProbeContext? probe,
  ]) {
    _rollbackProbeCache(probe);
    final pendRefs = _pendingRefLifecycles.remove(key);
    if (pendRefs != null) {
      for (final lc in pendRefs) {
        lc.mounted = false;
      }
    }
    final pendKeeps = _pendingKeepAlives.remove(key);
    if (pendKeeps != null) {
      for (final pk in pendKeeps) {
        pk.close();
      }
    }
    final pendDisposers = _pendingDisposers.remove(key);
    if (pendDisposers != null) {
      for (var i = pendDisposers.length - 1; i >= 0; i--) {
        try {
          pendDisposers[i]();
        } catch (_) {}
      }
    }
    for (final depKey in deps) {
      _nodes[depKey]?.scheduleDisposeIfNeeded(this);
    }
  }

  void _finalizeAsyncDependencies(
    ProviderKey key,
    Set<ProviderKey> deps,
    Set<ProviderKey> recordedDeps,
    Set<Scope<dynamic>> scopeDeps,
    Map<ProviderKey, int> depVersions,
  ) {
    _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
    for (final entry in depVersions.entries) {
      final depNode = _nodes[entry.key];
      if (depNode != null && depNode._version != entry.value) {
        _invalidators[key]?.call(true);
        break;
      }
    }
  }

  // ------ internal: ノード確保/再構築/helpers ------

  _Node<dynamic> _ensureNode(
    ProviderBase<dynamic> provider, {
    _ProbeContext? probe,
  }) {
    final key = _canonicalKey(provider);
    final existing = _nodes[key];
    if (existing != null) {
      return existing;
    }
    final override = _lookupProviderOverride(key);
    final actualProvider = override ?? provider;

    // --- Provider（同期） ---
    if (actualProvider is Provider) {
      final deps = <ProviderKey>{};
      final recordedDeps = <ProviderKey>{};
      final scopeDeps = <Scope<dynamic>>{};
      final depVersions = <ProviderKey, int>{};
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        depsCollector: deps,
        recordedDepsCollector: recordedDeps,
        scopeDepsCollector: scopeDeps,
        depVersionsCollector: depVersions,
        probe: probe,
      );
      final dynamic value;
      try {
        value = actualProvider._buildWithCore(ref);
        if (probe != null && probe.localizedToChild) {
          throw const _LocalizeToChildSignal();
        }
      } catch (_) {
        _abortPendingBuild(key, deps, probe);
        rethrow;
      }
      final node = _SyncNode<dynamic>(
        key,
        value,
        autoDispose: actualProvider.autoDispose,
        autoDisposeDelay: actualProvider.autoDisposeDelay,
        shouldNotify: (prev, next) =>
            (actualProvider as ProviderBase<dynamic>).updateShouldNotify(
              prev,
              next,
            ),
      );

      // 登録 & pending onDispose を移送
      _origins[key] ??= provider;
      _providers[key] = actualProvider;
      _registerInvalidator(key);
      _nodes[key] = node;
      _attachPendingKeepAlives(key, node);
      final pend = _pendingDisposers.remove(key);
      if (pend != null) {
        for (final cb in pend) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(key);
      if (pendRefs != null) {
        for (final lifecycle in pendRefs) {
          node.addRefLifecycle(lifecycle);
        }
      }
      _attachDependencyListener(key, node);
      _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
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
        shouldNotify: (prev, next) =>
            (actualProvider as ProviderBase<dynamic>).updateShouldNotify(
              prev,
              next,
            ),
      );

      // 先に登録（build内から onDispose/emit を安全に呼べる）
      final hadOrigin = _origins.containsKey(key);
      _origins[key] ??= provider;
      _providers[key] = actualProvider;
      _registerInvalidator(key);
      _nodes[key] = node;
      _attachPendingKeepAlives(key, node);
      final pend = _pendingDisposers.remove(key);
      if (pend != null) {
        for (final cb in pend) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(key);
      if (pendRefs != null) {
        for (final lifecycle in pendRefs) {
          node.addRefLifecycle(lifecycle);
        }
      }
      _attachDependencyListener(key, node);

      // buildを実行
      final deps = <ProviderKey>{};
      final recordedDeps = <ProviderKey>{};
      final scopeDeps = <Scope<dynamic>>{};
      final depVersions = <ProviderKey, int>{};
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        depsCollector: deps,
        recordedDepsCollector: recordedDeps,
        scopeDepsCollector: scopeDeps,
        depVersionsCollector: depVersions,
        probe: probe,
      );
      final buildId = ++node._buildId;
      try {
        final res = actualProvider._buildWithCore(ref);
        if (probe != null && probe.localizedToChild) {
          if (res is Future) {
            unawaited(res.then((_) {}, onError: (_, _) {}));
          }
          throw const _LocalizeToChildSignal();
        }
        if (res is Future) {
          ref._asyncSuspended = true;
          _notifyDidAdd(actualProvider, node.state);
          if (!node._disposed &&
              !node._controller.isClosed &&
              node._buildId == buildId &&
              identical(_nodes[key], node)) {
            _setDependencies(
              key,
              Set<ProviderKey>.of(deps),
              Set<ProviderKey>.of(recordedDeps),
              Set<Scope<dynamic>>.of(scopeDeps),
              Map<ProviderKey, int>.of(depVersions),
            );
          }
          res.then(
            (value) {
              if (_isDisposed ||
                  node._disposed ||
                  node._controller.isClosed ||
                  node._buildId != buildId ||
                  !identical(_nodes[key], node)) {
                return;
              }
              node.state = ap.makeData(value);
            },
            onError: (e, st) {
              if (_isDisposed ||
                  node._disposed ||
                  node._controller.isClosed ||
                  node._buildId != buildId ||
                  !identical(_nodes[key], node)) {
                return;
              }
              node.state = ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() {
            if (_isDisposed ||
                node._disposed ||
                node._controller.isClosed ||
                node._buildId != buildId ||
                !identical(_nodes[key], node)) {
              return;
            }
            _finalizeAsyncDependencies(
              key,
              deps,
              recordedDeps,
              scopeDeps,
              depVersions,
            );
          });
        } else {
          if (!node._disposed &&
              node._buildId == buildId &&
              identical(_nodes[key], node)) {
            _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
            node.state = ap.makeData(res);
          }
          _notifyDidAdd(actualProvider, node.state);
        }
      } on _LocalizeToChildSignal {
        _rollbackProbeCache(probe);
        _nodes.remove(key);
        _providers.remove(key);
        if (!hadOrigin) {
          _origins.remove(key);
        }
        _invalidators.remove(key);
        node.dispose();
        _clearDependencies(key);
        for (final depKey in deps) {
          _nodes[depKey]?.scheduleDisposeIfNeeded(this);
        }
        rethrow;
      } catch (e, st) {
        if (!node._disposed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
          node.state = ap.makeError(e, st);
        }
        _notifyDidAdd(actualProvider, node.state);
        _notifyDidFail(actualProvider, e, st);
      }
      return node;
    }

    // --- MutationToken（副作用トークン） ---
    if (provider is MutationToken) {
      final k = _mutationKey(provider);
      final init =
          _mutations[k] ?? (provider as dynamic).initialState();

      final node = _SyncNode<dynamic>(
        key,
        init,
        autoDispose: provider.autoDispose,
        autoDisposeDelay: provider.autoDisposeDelay,
        shouldNotify: (prev, next) =>
            (provider as ProviderBase<dynamic>).updateShouldNotify(prev, next),
      );
      final ctrl = _mutationStreams.putIfAbsent(
        k,
        () => StreamController<MutationState<dynamic>>.broadcast(),
      );
      final sub = ctrl.stream.listen((s) => node.state = s);
      node.addDispose(sub.cancel);

      _origins[key] ??= provider;
      _providers[key] = provider;
      _registerInvalidator(key);
      _nodes[key] = node;
      _attachPendingKeepAlives(key, node);
      _attachDependencyListener(key, node);
      // pending は通常発生しないが、あれば移送
      final pend2 = _pendingDisposers.remove(key);
      if (pend2 != null) {
        for (final cb in pend2) {
          node.addDispose(cb);
        }
      }
      final pendRefs = _pendingRefLifecycles.remove(key);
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

  dynamic _rebuildSync(
    ProviderKey key,
    Provider<dynamic> actualProvider,
    _SyncNode<dynamic> node,
  ) {
    node.runDisposers();
    final keepsAfterDisposers = node._keeps;
    final deps = <ProviderKey>{};
    final recordedDeps = <ProviderKey>{};
    final scopeDeps = <Scope<dynamic>>{};
    final depVersions = <ProviderKey, int>{};
    final ref = _RefCore._(
      this,
      key,
      isBuild: true,
      depsCollector: deps,
      recordedDepsCollector: recordedDeps,
      scopeDepsCollector: scopeDeps,
      depVersionsCollector: depVersions,
    );
    final dynamic value;
    try {
      value = actualProvider._buildWithCore(ref);
    } catch (_) {
      node.runDisposers();
      node._keeps = keepsAfterDisposers;
      _attachDependencyListener(key, node);
      for (final depKey in deps) {
        _nodes[depKey]?.scheduleDisposeIfNeeded(this);
      }
      rethrow;
    }
    _attachDependencyListener(key, node);
    node.state = value;
    _setDependencies(key, deps, recordedDeps, scopeDeps, depVersions);
    return value;
  }

  void _setMutation<T>(MutationToken<T> token, MutationState<T> state) {
    if (_isDisposed) return;
    final key = _mutationKey(token);
    _mutations[key] = state;
    final ctrl = _mutationStreams[key];
    if (ctrl != null && !ctrl.isClosed) {
      ctrl.add(state);
    }
    if (state is ErrorMutationState<T>) {
      _notifyDidFail(token, state.error, state.stack);
    }
  }

  _MutationKey _mutationKey(MutationToken<dynamic> token) =>
      (_canonicalKey(token.owner), token.symbol, token._resultType);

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
    if (!_providerOverrides.containsKey(key)) {
      _origins.remove(key);
    }
    final provider = _providers.remove(key);
    if (provider is MutationToken) {
      final mutKey = _mutationKey(provider);
      if ((_activeMutationRuns[mutKey] ?? 0) == 0) {
        _mutations.remove(mutKey);
        _mutationStreams.remove(mutKey)?.close();
      }
    } else if (provider != null && !_isDisposed) {
      final watchedMutationKeys = <_MutationKey>{
        for (final p in _providers.values)
          if (p is MutationToken<dynamic>) _mutationKey(p),
      };
      for (final mk in _mutations.keys.toList()) {
        if (mk.$1 == key &&
            (_activeMutationRuns[mk] ?? 0) == 0 &&
            !watchedMutationKeys.contains(mk)) {
          _mutations.remove(mk);
        }
      }
      for (final mk in _concStates.keys.toList()) {
        if (mk.$1 == key && (_activeMutationRuns[mk] ?? 0) == 0) {
          final st = _concStates[mk];
          if (st != null && st.active == null && st.queue.isEmpty) {
            _concStates.remove(mk);
          }
        }
      }
      for (final mk in _mutationStreams.keys.toList()) {
        if (mk.$1 == key &&
            (_activeMutationRuns[mk] ?? 0) == 0 &&
            !watchedMutationKeys.contains(mk)) {
          _mutationStreams.remove(mk)?.close();
        }
      }
    }
    if (provider != null) {
      _notifyDidDispose(provider);
    }
  }

  void _setDependencies(
    ProviderKey key,
    Set<ProviderKey> rawDeps, [
    Set<ProviderKey>? recordedDeps,
    Set<Scope<dynamic>>? scopeDeps,
    Map<ProviderKey, int>? depVersions,
  ]) {
    final deps = <ProviderKey>{
      for (final d in rawDeps)
        if (d != key) d,
    };
    final previous = _dependencies[key] ?? const <ProviderKey>{};
    for (final dep in deps) {
      if (!previous.contains(dep)) {
        _dependents.putIfAbsent(dep, () => <ProviderKey>{}).add(key);
        _nodes[dep]?.addWatcher(this);
      }
    }
    for (final dep in previous) {
      if (!deps.contains(dep)) {
        final dependents = _dependents[dep];
        dependents?.remove(key);
        if (dependents != null && dependents.isEmpty) {
          _dependents.remove(dep);
        }
        _nodes[dep]?.removeWatcher(this);
      }
    }
    _dependencies[key] = deps;
    if (depVersions != null) {
      _depVersions[key] = depVersions;
    } else {
      _depVersions.remove(key);
    }
    if (recordedDeps != null) {
      _recordedDependencies[key] = recordedDeps;
    }
    if (scopeDeps != null) {
      _scopeDependencies[key] = scopeDeps;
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
        _nodes[dep]?.removeWatcher(this);
      }
    }
    _depVersions.remove(key);
    _recordedDependencies.remove(key);
    _scopeDependencies.remove(key);
  }

  void _notifyDependents(ProviderKey key) {
    final directDependents = _dependents[key];
    if (directDependents == null || directDependents.isEmpty) {
      return;
    }
    final reachable = <ProviderKey>{};
    void collect(ProviderKey cur) {
      final deps = _dependents[cur];
      if (deps == null) return;
      for (final d in deps) {
        if (d != key && reachable.add(d)) {
          collect(d);
        }
      }
    }

    collect(key);
    if (reachable.isEmpty) return;

    if (reachable.length == 1) {
      final depKey = reachable.first;
      final sourceNode = _nodes[key];
      final currentVersion = sourceNode?._version;
      if (currentVersion != null) {
        final seenVersion = _depVersions[depKey]?[key];
        if (seenVersion == currentVersion) {
          return;
        }
      }
      _invalidators[depKey]?.call(true);
      return;
    }

    final visited = <ProviderKey>{};
    final ordered = <ProviderKey>[];
    void visit(ProviderKey k) {
      if (!visited.add(k)) return;
      final upstreams = _recordedDependencies[k] ?? _dependencies[k];
      if (upstreams != null) {
        for (final up in upstreams) {
          if (reachable.contains(up)) {
            visit(up);
          }
        }
      }
      ordered.add(k);
    }

    for (final k in reachable) {
      visit(k);
    }

    for (final depKey in ordered) {
      if (!_nodes.containsKey(depKey)) continue;
      final activeDeps = _dependencies[depKey];
      if (activeDeps == null || activeDeps.isEmpty) continue;
      final recordedVersions = _depVersions[depKey];
      var hasStaleDep = false;
      for (final upKey in activeDeps) {
        final upNode = _nodes[upKey];
        final seenVer = recordedVersions?[upKey];
        if (upNode == null || seenVer == null || upNode._version != seenVer) {
          hasStaleDep = true;
          break;
        }
      }
      if (!hasStaleDep) continue;
      _invalidators[depKey]?.call(true);
    }
  }

  void _attachDependencyListener(ProviderKey key, _Node<dynamic> node) {
    StreamSubscription<dynamic>? sub;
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

  void _registerInvalidator(ProviderKey key) {
    _invalidators[key] = (keepPrevious) {
      if (_isDisposed) return;
      _invalidateByKey(key, keepPrevious: keepPrevious);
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
  final List<_QueuedOp> queue = <_QueuedOp>[];
}

final class _Active {
  _Active(this.runId);
  final int runId;
}

/// Non-generic base for queued operations.
abstract class _QueuedOp {
  /// Executes within the given run id.
  Future<void> run(ProviderContainer c, _MutationKey key, int runId);

  /// Called when the operation is dropped from the queue.
  void drop(ProviderContainer c, _MutationKey key, Object error);
}

/// Queue entry that preserves the original result type.
final class _QueuedCall<R, State> implements _QueuedOp {
  _QueuedCall(this.call, this.completer, this.startEpoch);
  final Call<R, State> call;
  final Completer<R> completer;
  final int startEpoch;
  bool _released = false;

  void _release(ProviderContainer c, _MutationKey key) {
    if (_released) return;
    _released = true;
    c._decActiveMutation(key, startEpoch);
  }

  @override
  Future<void> run(ProviderContainer c, _MutationKey key, int runId) async {
    try {
      final v = await c._executeTracked<R, State>(key, runId, call);
      if (!completer.isCompleted) completer.complete(v);
    } catch (e, st) {
      if (!completer.isCompleted) completer.completeError(e, st);
    } finally {
      _release(c, key);
    }
  }

  @override
  void drop(ProviderContainer c, _MutationKey key, Object error) {
    _release(c, key);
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
    bool isBuild = false,
    _MutationKey? mutationKey,
    int? runId,
    Set<ProviderKey>? depsCollector,
    Set<ProviderKey>? recordedDepsCollector,
    Set<Scope<dynamic>>? scopeDepsCollector,
    Map<ProviderKey, int>? depVersionsCollector,
    _ProbeContext? probe,
  }) : _isBuild = isBuild,
       _mutationKey = mutationKey,
       _runId = runId,
       _depsCollector = depsCollector,
       _recordedDepsCollector = recordedDepsCollector,
       _scopeDepsCollector = scopeDepsCollector,
       _depVersionsCollector = depVersionsCollector,
       _probe = probe,
       _containerEpoch = container._epoch,
       _lifecycle = _RefLifecycle() {
    if (_isBuild) {
      container._registerRefLifecycle(_ownerKey, _lifecycle);
    }
  }

  final ProviderContainer container;
  final ProviderKey _ownerKey;
  final bool _isBuild;
  final int _containerEpoch;

  // Concurrency tracking (set only for mutate calls).
  final _MutationKey? _mutationKey;
  final int? _runId;
  final Set<ProviderKey>? _depsCollector;
  final Set<ProviderKey>? _recordedDepsCollector;
  final Set<Scope<dynamic>>? _scopeDepsCollector;
  final Map<ProviderKey, int>? _depVersionsCollector;
  final _ProbeContext? _probe;
  final _RefLifecycle _lifecycle;
  bool _asyncSuspended = false;
  List<void Function()>? _callDisposers;
  bool _registeredResetCleanup = false;

  void _disposeCallScope() {
    _lifecycle.mounted = false;
    if (_registeredResetCleanup) {
      _registeredResetCleanup = false;
      container._resetCleanups.remove(_disposeCallScope);
    }
    final disposers = _callDisposers;
    if (disposers != null && disposers.isNotEmpty) {
      _callDisposers = null;
      for (var i = disposers.length - 1; i >= 0; i--) {
        try {
          disposers[i]();
        } catch (_) {}
      }
    }
  }

  void _checkProbeForProvider(ProviderBase<dynamic> target) {
    final p = _probe;
    if (p != null && p.isActive && p.isProviderLocalizedBelowAncestor(target)) {
      p.localizedToChild = true;
      throw const _LocalizeToChildSignal();
    }
  }

  /// Whether the mutation run (or owning container session) for this ref has been cancelled.
  bool get isCancelled =>
      container._isDisposed ||
      container._epoch != _containerEpoch ||
      (_mutationKey != null &&
          _runId != null &&
          !container._isRunCurrent(_mutationKey, _runId));

  /// Whether this ref is still mounted.
  bool get mounted => _isBuild
      ? _lifecycle.mounted
      : (_lifecycle.mounted &&
            !container._isDisposed &&
            container._epoch == _containerEpoch &&
            !(container._nodes[_ownerKey]?._disposed ?? false));

  /// Throws if this ref is cancelled.
  void checkCancelled() {
    if (isCancelled) throw CancelledMutation('ref.checkCancelled()');
  }

  // ---- read/watch ----
  S watch<S>(ProviderListenable<S> provider) => provider._watchInRef(this);

  S _watchProvider<S>(ProviderBase<S> provider) {
    _checkProbeForProvider(provider);
    if (!mounted) {
      return container._readProvider<S>(provider);
    }
    final targetOwner = container._ownerContainerFor(provider);
    final depKey = targetOwner._canonicalKey(provider);
    _recordedDepsCollector?.add(depKey);
    if (identical(targetOwner, container)) {
      if (_depsCollector != null) {
        final depNode = targetOwner._ensureNode(provider);
        if (depKey != _ownerKey) {
          _depsCollector.add(depKey);
          _depVersionsCollector?[depKey] = depNode._version;
          if (_asyncSuspended && _lifecycle.mounted) {
            final ownerNode = container._nodes[_ownerKey];
            if (ownerNode != null &&
                !ownerNode._disposed &&
                identical(container._nodes[_ownerKey], ownerNode)) {
              container._setDependencies(
                _ownerKey,
                Set<ProviderKey>.of(_depsCollector),
                _recordedDepsCollector != null
                    ? Set<ProviderKey>.of(_recordedDepsCollector)
                    : null,
                _scopeDepsCollector != null
                    ? Set<Scope<dynamic>>.of(_scopeDepsCollector)
                    : null,
                _depVersionsCollector != null
                    ? Map<ProviderKey, int>.of(_depVersionsCollector)
                    : null,
              );
            }
          }
        }
        return depNode.state as S;
      }
      return targetOwner._readLocal<S>(provider);
    }
    // Cross-container dependency (ancestor provider watched by localized child provider)
    if (_depsCollector != null) {
      var invalidated = false;
      final sub = targetOwner._listenLocal<S>(
        provider,
        (_, _) {
          if (invalidated || !mounted || container._isDisposed) {
            return;
          }
          invalidated = true;
          container._invalidators[_ownerKey]?.call(true);
        },
        fireImmediately: false,
        notifyObservers: false,
        isExternal: false,
      );
      onDispose(sub.close);
      return sub.read();
    }
    return targetOwner._readLocal<S>(provider);
  }

  S read<S>(ProviderListenable<S> provider) {
    if (provider is ProviderBase<S>) {
      _checkProbeForProvider(provider);
      _recordedDepsCollector?.add(container._canonicalKey(provider));
    } else if (provider is ProviderSelect<dynamic, S>) {
      // Note: avoid accessing contravariant fields; origin is covariant in Source.
      _checkProbeForProvider(provider.origin);
      _recordedDepsCollector?.add(container._canonicalKey(provider.origin));
    }
    return container.read<S>(provider);
  }

  /// Subscribes to provider changes, auto-cancelling on dispose.
  void listen<S>(
    ProviderListenable<S> provider,
    void Function(S? previous, S next) onData, {
    bool fireImmediately = false,
  }) {
    if (provider is ProviderBase<S>) {
      _checkProbeForProvider(provider);
      _recordedDepsCollector?.add(container._canonicalKey(provider));
    } else if (provider is ProviderSelect<dynamic, S>) {
      _checkProbeForProvider(provider.origin);
      _recordedDepsCollector?.add(container._canonicalKey(provider.origin));
    }
    if (!mounted) return;
    final p = _probe;
    final sub = provider._listenIn(
      container,
      (prev, next) {
        if (!mounted) return;
        if (p != null && p.localizedToChild) return;
        onData(prev, next);
      },
      fireImmediately: fireImmediately && !(p != null && p.localizedToChild),
      notifyObservers: true,
      isExternal: false,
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
    // restartやcontainer破棄・reset等でキャンセル済みなら反映しない
    if (isCancelled) {
      throw CancelledMutation('state write after cancelled');
    }
    if (_isBuild && !_lifecycle.mounted) {
      throw StateError('Cannot set state on an unmounted Ref.');
    }
    final node = container._nodes[_ownerKey];
    if (node == null) throw StateError('State set on unknown provider.');
    if (node is _SyncNode) {
      node.state = value;
    } else if (node is _AsyncNode) {
      node.state = value;
    } else {
      throw StateError('Invalid node type');
    }
  }

  // ---- Stream emit (AsyncProvider only) ----
  void emit<T>(Stream<T> stream) {
    if (isCancelled) {
      throw CancelledMutation('emit after cancelled');
    }
    if (_isBuild && !_lifecycle.mounted) {
      throw StateError('Cannot emit stream on an unmounted Ref.');
    }
    final node = container._nodes[_ownerKey];
    if (node is _AsyncNode) {
      final prov = container._providers[_ownerKey];
      if (prov is! AsyncProvider) {
        throw StateError('ref.emit can only be used inside AsyncProvider.');
      }
      final expectedBuildId = node._buildId;
      // 既存の購読をキャンセルして差し替え
      node._sub?.cancel();
      node._sub = stream.listen(
        (data) {
          if (node._disposed || node._controller.isClosed) return;
          if (_isBuild &&
              (!_lifecycle.mounted || node._buildId != expectedBuildId)) {
            return;
          }
          final dyn = prov.makeData(data);
          node.state = dyn;
        },
        onError: (Object e, StackTrace st) {
          if (node._disposed || node._controller.isClosed) return;
          if (_isBuild &&
              (!_lifecycle.mounted || node._buildId != expectedBuildId)) {
            return;
          }
          final curState = node.state;
          final hasPrev = curState is AsyncValue && curState.hasValue;
          final prev = hasPrev ? curState.valueOrNull : null;
          final dyn = hasPrev
              ? (prov as dynamic).makeError(e, st, prev)
              : prov.makeError(e, st);
          node.state = dyn;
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
  void cacheSet<T>(Object key, T value) {
    final p = _probe;
    if (p != null && p.isActive && !p.cacheUndoLog.containsKey(key)) {
      p.cacheUndoLog[key] = (
        container._cache.containsKey(key),
        container._cache[key],
      );
    }
    container._cache[key] = value;
  }

  // ---- Scope access ----
  T scope<T>(Scope<T> s) {
    final p = _probe;
    if (p != null && p.isActive && p.isScopeOverriddenBelowAncestor(s)) {
      p.localizedToChild = true;
      throw const _LocalizeToChildSignal();
    }
    _scopeDepsCollector?.add(s);
    return container.getScope(s);
  }

  // ---- invalidate / refresh (sugar) ----
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      container.invalidate(provider, keepPrevious: keepPrevious);

  T refresh<T>(Provider<T> provider) => container.refresh(provider);

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => container.refreshValue(provider, keepPrevious: keepPrevious);

  // ---- onDispose (provider rebuild/dispose) ----
  void onDispose(void Function() cb) {
    if (!mounted) {
      try {
        cb();
      } catch (_) {}
      return;
    }
    if (!_isBuild) {
      final list = _callDisposers ??= <void Function()>[];
      list.add(cb);
      if (!_registeredResetCleanup) {
        _registeredResetCleanup = true;
        container._resetCleanups.add(_disposeCallScope);
      }
      return;
    }
    container._addDisposeCallback(
      _ownerKey,
      () {
        _lifecycle.mounted = false;
        cb();
      },
    );
  }

  // ---- keepAlive (prevent auto-dispose) ----
  KeepAliveLink keepAlive() {
    if (!mounted) {
      return KeepAliveLink._(() {});
    }
    return container._keepAlive(_ownerKey);
  }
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

  /// Watches [provider] (or a `.select(...)` slice) and rebuilds when it changes.
  S watch<S>(ProviderListenable<S> provider) => _core.watch(provider);
  /// Reads the current value of [provider] (or a `.select(...)` slice) without subscribing.
  S read<S>(ProviderListenable<S> provider) => _core.read(provider);

  /// Subscribes to [provider] (or a `.select(...)` slice) changes for this ref's lifetime.
  void listen<S>(
    ProviderListenable<S> provider,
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
