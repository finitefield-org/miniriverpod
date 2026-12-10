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
      (other is AsyncLoading<dynamic> &&
          other.runtimeType == runtimeType &&
          other.previous == previous);

  @override
  int get hashCode => Object.hash(runtimeType, previous);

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
      (other is AsyncData<dynamic> &&
          other.runtimeType == runtimeType &&
          other.isRefreshing == isRefreshing &&
          other.value == value);

  @override
  int get hashCode => Object.hash(runtimeType, value, isRefreshing);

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
      (other is AsyncError<dynamic> &&
          other.runtimeType == runtimeType &&
          other.error == error &&
          other.stack == stack &&
          other.previous == previous);

  @override
  int get hashCode => Object.hash(runtimeType, error, stack, previous);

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
  if (args is num && args.isNaN) return 0x7ff80000;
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
  if (a is num && b is num && a.isNaN && b.isNaN) return true;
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
    if (a.isEmpty) return true;
    if (a.length <= 8) {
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
    final buckets = <int, List<Object?>>{};
    for (final item in b) {
      buckets.putIfAbsent(_hashArgs(item), () => <Object?>[]).add(item);
    }
    for (final item in a) {
      final bucket = buckets[_hashArgs(item)];
      if (bucket == null || bucket.isEmpty) return false;
      var matchIdx = -1;
      for (var j = 0; j < bucket.length; j++) {
        if (_deepEqualsArgs(item, bucket[j])) {
          matchIdx = j;
          break;
        }
      }
      if (matchIdx < 0) return false;
      bucket[matchIdx] = bucket.last;
      bucket.removeLast();
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    if (a.isEmpty) return true;
    if (a.length <= 8) {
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
    final buckets = <int, List<MapEntry<dynamic, dynamic>>>{};
    for (final entry in b.entries) {
      final h = Object.hash(_hashArgs(entry.key), _hashArgs(entry.value));
      buckets
          .putIfAbsent(h, () => <MapEntry<dynamic, dynamic>>[])
          .add(entry);
    }
    for (final entry in a.entries) {
      final h = Object.hash(_hashArgs(entry.key), _hashArgs(entry.value));
      final bucket = buckets[h];
      if (bucket == null || bucket.isEmpty) return false;
      var matchIdx = -1;
      for (var j = 0; j < bucket.length; j++) {
        if (_deepEqualsArgs(entry.key, bucket[j].key) &&
            _deepEqualsArgs(entry.value, bucket[j].value)) {
          matchIdx = j;
          break;
        }
      }
      if (matchIdx < 0) return false;
      bucket[matchIdx] = bucket.last;
      bucket.removeLast();
    }
    return true;
  }
  if (a is Record && b is Record) {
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
    if (posA != null || posB != null) return false;
    return a == b;
  }
  if (a is List || b is List) return false;
  if (a is Set || b is Set) return false;
  if (a is Map || b is Map) return false;
  if (a is Record || b is Record) return false;
  return a == b;
}

/// Extracts positional fields if and only if [record] is a pure positional Record of arity 1..12,
/// using exact Dart 3 record shape pattern matching (zero exceptions, zero `toString()`, minification-safe).
List<Object?>? _extractPurePositionalRecordValues(Record record) =>
    switch (record) {
      (final Object? v1,) => [v1],
      (final Object? v1, final Object? v2) => [v1, v2],
      (final Object? v1, final Object? v2, final Object? v3) => [v1, v2, v3],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
      ) =>
        [v1, v2, v3, v4],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
      ) =>
        [v1, v2, v3, v4, v5],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
      ) =>
        [v1, v2, v3, v4, v5, v6],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
        final Object? v8,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7, v8],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
        final Object? v8,
        final Object? v9,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7, v8, v9],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
        final Object? v8,
        final Object? v9,
        final Object? v10,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7, v8, v9, v10],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
        final Object? v8,
        final Object? v9,
        final Object? v10,
        final Object? v11,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11],
      (
        final Object? v1,
        final Object? v2,
        final Object? v3,
        final Object? v4,
        final Object? v5,
        final Object? v6,
        final Object? v7,
        final Object? v8,
        final Object? v9,
        final Object? v10,
        final Object? v11,
        final Object? v12,
      ) =>
        [v1, v2, v3, v4, v5, v6, v7, v8, v9, v10, v11, v12],
      _ => null,
    };

// ------------------------------
// ProviderListenable<State> & ProviderSelect<Source, Selected>
// ------------------------------
final class _SelectUpdater {
  _SelectUpdater({
    required this.sourceType,
    required this.selectedType,
    required this.rebind,
  });
  final Type sourceType;
  final Type selectedType;
  final bool Function(
    Object? nextSelect,
    Object? nextOnData,
    bool syncAcceptedToCurrent,
  ) rebind;
}

final Expando<_SelectUpdater> _selectUpdaters =
    Expando<_SelectUpdater>('_selectUpdaters');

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
    ProviderKey? ownerBuildWatcherKey,
    bool Function()? commitOnChange,
    bool Function()? canCommitClean,
    void Function(Object? originNode, int originVer, void Function() rollback)?
    onCleanAdvance,
  });

  State _watchInRef(_RefCore ref);
}

final class _SelectStage {
  const _SelectStage({
    required this.project,
    required this.isEqual,
    required this.hasCustomEquals,
  });

  final Object? Function(Object? input) project;
  final bool Function(Object? previous, Object? next) isEqual;
  final bool hasCustomEquals;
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
  }) : _rootSelector = selector,
       _leafSelector = null,
       _equals = equals,
       _parentStages = const <_SelectStage>[];

  const ProviderSelect._(
    this.origin, {
    required Selected Function(Object? prevStageOut) leafSelector,
    required bool Function(Selected previous, Selected next)? equals,
    required List<_SelectStage> parentStages,
  }) : _rootSelector = null,
       _leafSelector = leafSelector,
       _equals = equals,
       _parentStages = parentStages;

  /// Underlying provider being observed.
  final ProviderBase<Source> origin;

  final Selected Function(Source value)? _rootSelector;
  final Selected Function(Object? prevStageOut)? _leafSelector;
  final bool Function(Selected previous, Selected next)? _equals;
  final List<_SelectStage> _parentStages;

  @override
  ProviderKey get originKey => origin.key;

  bool _isEqual(Selected previous, Selected next) {
    final eq = _equals;
    return eq != null ? eq(previous, next) : previous == next;
  }

  Selected _projectLeafFromPrev(Object? prevOut) => _parentStages.isEmpty
      ? _rootSelector!(prevOut as Source)
      : _leafSelector!(prevOut);

  Selected _evaluateLeaf(Source source) {
    if (_parentStages.isEmpty) {
      return _rootSelector!(source);
    }
    Object? cur = source;
    for (var i = 0; i < _parentStages.length; i++) {
      cur = _parentStages[i].project(cur);
    }
    return _leafSelector!(cur);
  }

  List<Object?> _evaluateAllStages(Source source) {
    if (_parentStages.isEmpty) {
      return <Object?>[_rootSelector!(source)];
    }
    final out = List<Object?>.filled(_parentStages.length + 1, null);
    Object? cur = source;
    for (var i = 0; i < _parentStages.length; i++) {
      cur = _parentStages[i].project(cur);
      out[i] = cur;
    }
    out[_parentStages.length] = _leafSelector!(cur);
    return out;
  }

  Object? _projectStageAt(int stageIndex, Object? stageInput) {
    if (stageIndex < _parentStages.length) {
      return _parentStages[stageIndex].project(stageInput);
    }
    return _parentStages.isEmpty
        ? _rootSelector!(stageInput as Source)
        : _leafSelector!(stageInput);
  }

  bool _stageEqualsAt(int stageIndex, Object? previous, Object? next) {
    if (stageIndex < _parentStages.length) {
      return _parentStages[stageIndex].isEqual(previous, next);
    }
    return _isEqual(previous as Selected, next as Selected);
  }

  Object? _evaluateStageAt(int stageIndex, Source source) {
    if (_parentStages.isEmpty) {
      return _rootSelector!(source);
    }
    Object? cur = source;
    final limit = stageIndex < _parentStages.length
        ? stageIndex
        : _parentStages.length - 1;
    for (var i = 0; i <= limit; i++) {
      cur = _parentStages[i].project(cur);
    }
    if (stageIndex < _parentStages.length) {
      return cur;
    }
    return _leafSelector!(cur);
  }

  (bool, bool, Selected?, int) _advanceStages(
    List<Object?> acceptedStages,
    Source nextSource,
  ) {
    if (_parentStages.isEmpty) {
      final nextLeaf = _rootSelector!(nextSource);
      if (_isEqual(acceptedStages[0] as Selected, nextLeaf)) {
        return (false, true, nextLeaf, -1);
      }
      acceptedStages[0] = nextLeaf;
      return (true, true, nextLeaf, 0);
    }
    final staged = List<Object?>.of(acceptedStages);
    Object? cur = nextSource;
    for (var i = 0; i < _parentStages.length; i++) {
      final stage = _parentStages[i];
      final nextStageVal = stage.project(cur);
      if (stage.isEqual(staged[i], nextStageVal)) {
        acceptedStages.setAll(0, staged);
        return (false, false, null, i - 1);
      }
      staged[i] = nextStageVal;
      cur = nextStageVal;
    }
    final nextLeaf = _leafSelector!(cur);
    final lastIdx = _parentStages.length;
    if (_isEqual(staged[lastIdx] as Selected, nextLeaf)) {
      acceptedStages.setAll(0, staged);
      return (false, true, nextLeaf, lastIdx - 1);
    }
    staged[lastIdx] = nextLeaf;
    acceptedStages.setAll(0, staged);
    return (true, true, nextLeaf, lastIdx);
  }

  /// Updates an existing selective [subscription] in place with this selector
  /// and optional [onData] listener, returning `false` if rebinding is incompatible.
  bool rebind(
    ProviderSubscription<Object?> subscription, [
    void Function(Selected? previous, Selected next)? onData,
    bool syncAcceptedToCurrent = false,
  ]) {
    if (subscription.closed) {
      _selectUpdaters[subscription] = null;
      return false;
    }
    final updater = _selectUpdaters[subscription];
    if (updater != null &&
        updater.sourceType == Source &&
        updater.selectedType == Selected) {
      return updater.rebind(this, onData, syncAcceptedToCurrent);
    }
    return false;
  }

  @override
  ProviderListenable<Next> select<Next>(
    Next Function(Selected value) selector, {
    bool Function(Next previous, Next next)? equals,
  }) {
    final currentStage = _SelectStage(
      project: (prevOut) => _projectLeafFromPrev(prevOut),
      isEqual: (prev, next) => _isEqual(prev as Selected, next as Selected),
      hasCustomEquals: _equals != null,
    );
    return ProviderSelect<Source, Next>._(
      origin,
      leafSelector: (prevOut) => selector(prevOut as Selected),
      equals: equals,
      parentStages: List<_SelectStage>.unmodifiable(<_SelectStage>[
        ..._parentStages,
        currentStage,
      ]),
    );
  }

  @override
  Selected _readFrom(ProviderContainer container) =>
      _evaluateLeaf(container._readProvider<Source>(origin));

  @override
  ProviderSubscription<Selected> _listenIn(
    ProviderContainer container,
    void Function(Selected? previous, Selected next) onData, {
    required bool fireImmediately,
    required bool notifyObservers,
    bool isExternal = false,
    ProviderKey? ownerBuildWatcherKey,
    bool Function()? commitOnChange,
    bool Function()? canCommitClean,
    void Function(Object? originNode, int originVer, void Function() rollback)?
    onCleanAdvance,
  }) {
    container._checkNotDisposed();
    (_Node<dynamic>?, int) currentOriginStamp() {
      final owner = container._ownerContainerFor(origin);
      final k = owner._canonicalKey(origin);
      final n = owner._nodes[k];
      return (n, n?._version ?? 0);
    }

    final initialOwner = container._ownerContainerFor(origin);
    initialOwner._flushPendingCascadeNodeIfNeeded(
      initialOwner._canonicalKey(origin),
    );
    final initialNode = initialOwner._ensureNode(origin);
    var activeSelect = this;
    var activeOnData = onData;
    var eventSeq = 0;
    var lastDeliveredSource = initialNode.state as Source;
    var lastDeliveredSeq = 0;
    _Node<dynamic>? deliveredNode = initialNode;
    var deliveredVersion = initialNode._version;
    _Node<dynamic>? syncedUntilNode;
    var syncedUntilVersion = -1;
    var suppressCurrentEvent = false;
    late List<Object?> acceptedStages;
    try {
      acceptedStages = activeSelect._evaluateAllStages(lastDeliveredSource);
    } catch (_) {
      initialNode.scheduleDisposeIfNeeded(initialOwner);
      rethrow;
    }
    var stageBaselines = List<(Source, int)>.filled(
      acceptedStages.length,
      (lastDeliveredSource, 0),
    );
    var lastSelected = acceptedStages.last as Selected;
    var cachedReadSource = lastDeliveredSource;
    var cachedReadSelected = lastSelected;
    var hasCachedRead = true;
    var first = true;
    var pendingDirtyRecovery = false;
    var failedOutsideAccepted = false;
    List<Object?>? lastFailedStages;
    final sub = container._listenProvider<Source>(
      origin,
      (_, nextSource) {
        if (suppressCurrentEvent) {
          suppressCurrentEvent = false;
          return;
        }
        final seq = ++eventSeq;
        lastDeliveredSource = nextSource;
        lastDeliveredSeq = seq;
        if (fireImmediately && first) {
          first = false;
          acceptedStages = activeSelect._evaluateAllStages(nextSource);
          stageBaselines = List<(Source, int)>.filled(
            acceptedStages.length,
            (nextSource, seq),
          );
          final nextSelected = acceptedStages.last as Selected;
          lastSelected = nextSelected;
          cachedReadSource = nextSource;
          cachedReadSelected = nextSelected;
          hasCachedRead = true;
          activeOnData(null, nextSelected);
          return;
        }
        first = false;
        final staged = List<Object?>.of(acceptedStages);
        final bool changed;
        final bool hasLeaf;
        final Object? nextSelectedObj;
        final int advancedThrough;
        try {
          (
            changed,
            hasLeaf,
            nextSelectedObj,
            advancedThrough,
          ) = activeSelect._advanceStages(
            staged,
            nextSource,
          );
        } catch (_) {
          hasCachedRead = false;
          if (commitOnChange == null) {
            rethrow;
          }
          pendingDirtyRecovery = true;
          failedOutsideAccepted = true;
          lastFailedStages = null;
          commitOnChange();
          return;
        }
        cachedReadSource = nextSource;
        if (hasLeaf) {
          cachedReadSelected = nextSelectedObj as Selected;
          hasCachedRead = true;
        } else {
          hasCachedRead = false;
        }
        if (!changed) {
          if (commitOnChange != null && pendingDirtyRecovery) {
            bool shouldAttemptRecovery;
            try {
              shouldAttemptRecovery =
                  failedOutsideAccepted ||
                  lastFailedStages == null ||
                  activeSelect
                      ._advanceStages(
                        List<Object?>.of(lastFailedStages!),
                        nextSource,
                      )
                      .$1;
            } catch (_) {
              hasCachedRead = false;
              pendingDirtyRecovery = true;
              failedOutsideAccepted = true;
              lastFailedStages = null;
              commitOnChange();
              return;
            }
            if (shouldAttemptRecovery) {
              if (!commitOnChange()) {
                failedOutsideAccepted = false;
                try {
                  lastFailedStages = activeSelect._evaluateAllStages(nextSource);
                } catch (_) {
                  failedOutsideAccepted = true;
                  lastFailedStages = null;
                }
                return;
              }
              pendingDirtyRecovery = false;
              failedOutsideAccepted = false;
              lastFailedStages = null;
              acceptedStages.setAll(0, staged);
              for (var i = 0; i <= advancedThrough; i++) {
                stageBaselines[i] = (nextSource, seq);
              }
              return;
            }
            return;
          }
          if (canCommitClean != null && !canCommitClean()) {
            return;
          }
          if (onCleanAdvance != null && advancedThrough >= 0) {
            final prevAccepted = List<Object?>.of(acceptedStages);
            final prevBaselines = List<(Source, int)>.of(stageBaselines);
            final snapNode = deliveredNode;
            final snapVer = deliveredVersion;
            acceptedStages.setAll(0, staged);
            for (var i = 0; i <= advancedThrough; i++) {
              stageBaselines[i] = (nextSource, seq);
            }
            onCleanAdvance(snapNode, snapVer, () {
              if (acceptedStages.length == prevAccepted.length &&
                  stageBaselines.length == prevBaselines.length) {
                acceptedStages.setAll(0, prevAccepted);
                stageBaselines.setAll(0, prevBaselines);
              }
            });
            return;
          }
          acceptedStages.setAll(0, staged);
          for (var i = 0; i <= advancedThrough; i++) {
            stageBaselines[i] = (nextSource, seq);
          }
          return;
        }
        if (commitOnChange != null && !commitOnChange()) {
          pendingDirtyRecovery = true;
          failedOutsideAccepted = true;
          try {
            lastFailedStages = activeSelect._evaluateAllStages(nextSource);
          } catch (_) {
            lastFailedStages = null;
          }
          return;
        }
        pendingDirtyRecovery = false;
        failedOutsideAccepted = false;
        lastFailedStages = null;
        acceptedStages.setAll(0, staged);
        for (var i = 0; i <= advancedThrough; i++) {
          stageBaselines[i] = (nextSource, seq);
        }
        final nextSelected = nextSelectedObj as Selected;
        final prev = lastSelected;
        lastSelected = nextSelected;
        activeOnData(prev, nextSelected);
      },
      fireImmediately: fireImmediately,
      notifyObservers: notifyObservers,
      isExternal: isExternal,
      ownerBuildWatcherKey: ownerBuildWatcherKey,
      onEventStamp: (node, ver) {
        if (identical(node, syncedUntilNode)) {
          if (ver <= syncedUntilVersion) {
            suppressCurrentEvent = true;
            return;
          }
          syncedUntilNode = null;
          syncedUntilVersion = -1;
        } else {
          syncedUntilNode = null;
          syncedUntilVersion = -1;
        }
        suppressCurrentEvent = false;
        deliveredNode = node;
        deliveredVersion = ver;
      },
      onSilentMigration: (migratedSource) {
        if (suppressCurrentEvent) {
          suppressCurrentEvent = false;
          return;
        }
        final seq = ++eventSeq;
        lastDeliveredSource = migratedSource;
        lastDeliveredSeq = seq;
        if (!identical(migratedSource, cachedReadSource)) {
          hasCachedRead = false;
        }
      },
    );
    final result = ProviderSubscription<Selected>(
      sub.close,
      () {
        final curSource = sub.read();
        if (!hasCachedRead || !identical(curSource, cachedReadSource)) {
          cachedReadSource = curSource;
          cachedReadSelected = activeSelect._evaluateLeaf(curSource);
          hasCachedRead = true;
        }
        return cachedReadSelected;
      },
      () => sub.closed,
    );
    _selectUpdaters[result] = _SelectUpdater(
      sourceType: Source,
      selectedType: Selected,
      rebind: (nextSelect, nextOnData, syncAcceptedToCurrent) {
        if (nextSelect is! ProviderSelect<Source, Selected>) return false;
        void Function(Selected? previous, Selected next)? typedOnData;
        if (nextOnData != null) {
          if (nextOnData is! void Function(Selected? previous, Selected next)) {
            return false;
          }
          typedOnData = nextOnData;
        }
        if (nextSelect.originKey != originKey) return false;
        final curSource = sub.read();
        final (curOriginNode, curOriginVer) = currentOriginStamp();
        final curStages = nextSelect._evaluateAllStages(curSource);
        final nextCachedSelected = curStages.last as Selected;

        if (syncAcceptedToCurrent) {
          final syncSeq = ++eventSeq;
          activeSelect = nextSelect;
          if (typedOnData != null) {
            activeOnData = typedOnData;
          }
          pendingDirtyRecovery = false;
          failedOutsideAccepted = false;
          lastFailedStages = null;
          cachedReadSource = curSource;
          cachedReadSelected = nextCachedSelected;
          hasCachedRead = true;
          acceptedStages = List<Object?>.of(curStages);
          stageBaselines = List<(Source, int)>.filled(
            curStages.length,
            (curSource, syncSeq),
          );
          lastSelected = nextCachedSelected;
          lastDeliveredSource = curSource;
          lastDeliveredSeq = syncSeq;
          deliveredNode = curOriginNode;
          deliveredVersion = curOriginVer;
          syncedUntilNode = curOriginNode;
          syncedUntilVersion = curOriginVer;
          suppressCurrentEvent = false;
          return true;
        }

        final isInFlight =
            !identical(deliveredNode, curOriginNode) ||
            deliveredVersion != curOriginVer;
        final settledSource = isInFlight ? lastDeliveredSource : curSource;
        final allocateNewSettledSeq =
            !isInFlight && !identical(curSource, lastDeliveredSource);
        final settledSeq = allocateNewSettledSeq
            ? eventSeq + 1
            : lastDeliveredSeq;

        final newLen = curStages.length;
        final nextAcceptedStages = List<Object?>.filled(newLen, null);
        final nextStageBaselines = List<(Source, int)>.filled(
          newLen,
          (settledSource, settledSeq),
        );
        final oldLen = stageBaselines.length;
        var upSrc = settledSource;
        var upSeq = settledSeq;
        Object? upInput = settledSource;
        var settledDomainFailed = false;

        for (var i = 0; i < newLen; i++) {
          final (baseSrc, baseSeq) = (i < newLen - 1 && i < oldLen - 1)
              ? stageBaselines[i]
              : stageBaselines.last;
          final Object? candVal;
          try {
            candVal = nextSelect._projectStageAt(i, upInput);
          } catch (_) {
            settledDomainFailed = true;
            break;
          }
          if (upSeq == baseSeq && identical(upSrc, baseSrc)) {
            nextAcceptedStages[i] = candVal;
            nextStageBaselines[i] = (upSrc, upSeq);
            upInput = candVal;
          } else {
            Object? baseVal;
            var isBaseEqual = false;
            try {
              baseVal = nextSelect._evaluateStageAt(i, baseSrc);
              isBaseEqual = nextSelect._stageEqualsAt(i, baseVal, candVal);
            } catch (_) {
              isBaseEqual = false;
            }
            if (isBaseEqual) {
              nextAcceptedStages[i] = baseVal;
              nextStageBaselines[i] = (baseSrc, baseSeq);
              upSrc = baseSrc;
              upSeq = baseSeq;
              upInput = baseVal;
            } else {
              nextAcceptedStages[i] = candVal;
              nextStageBaselines[i] = (upSrc, upSeq);
              upInput = candVal;
            }
          }
        }

        if (settledDomainFailed) {
          final syncSeq = ++eventSeq;
          activeSelect = nextSelect;
          if (typedOnData != null) {
            activeOnData = typedOnData;
          }
          pendingDirtyRecovery = false;
          failedOutsideAccepted = false;
          lastFailedStages = null;
          cachedReadSource = curSource;
          cachedReadSelected = nextCachedSelected;
          hasCachedRead = true;
          acceptedStages = List<Object?>.of(curStages);
          stageBaselines = List<(Source, int)>.filled(
            curStages.length,
            (curSource, syncSeq),
          );
          lastSelected = nextCachedSelected;
          lastDeliveredSource = curSource;
          lastDeliveredSeq = syncSeq;
          deliveredNode = curOriginNode;
          deliveredVersion = curOriginVer;
          syncedUntilNode = curOriginNode;
          syncedUntilVersion = curOriginVer;
          suppressCurrentEvent = false;
          return true;
        }
        final nextLastSelected = nextAcceptedStages.last as Selected;

        if (allocateNewSettledSeq) {
          eventSeq = settledSeq;
          lastDeliveredSource = settledSource;
          lastDeliveredSeq = settledSeq;
        }
        activeSelect = nextSelect;
        if (typedOnData != null) {
          activeOnData = typedOnData;
        }
        pendingDirtyRecovery = false;
        failedOutsideAccepted = false;
        lastFailedStages = null;
        cachedReadSource = curSource;
        cachedReadSelected = nextCachedSelected;
        hasCachedRead = true;
        acceptedStages = nextAcceptedStages;
        stageBaselines = nextStageBaselines;
        lastSelected = nextLastSelected;
        return true;
      },
    );
    return result;
  }

  @override
  Selected _watchInRef(_RefCore ref) {
    ref._checkProbeForProvider(origin);
    ref._checkCallMigrationForProvider(origin);
    if (!ref._isBuild && ref.container._isDisposed) {
      final err = ref._callCancelError;
      if (err is CancelledMutation) throw err;
      throw CancelledMutation('container disposed');
    }
    if (!ref.mounted) {
      return _readFrom(ref.container);
    }
    ref._recordDependency(origin);
    final targetOwner = ref.container._ownerContainerFor(origin);
    final buildDeps = ref._buildDeps;
    if (buildDeps != null && identical(targetOwner, ref.container)) {
      final depKey = targetOwner._canonicalKey(origin);
      final _Node<dynamic> depNode;
      try {
        ref.container._flushPendingCascadeNodeIfNeeded(depKey);
        depNode = targetOwner._ensureNode(origin);
      } catch (_) {
        if (depKey != ref._ownerKey) {
          buildDeps.deps.add(depKey);
          buildDeps.wholeDeps.add(depKey);
          final existingDep = targetOwner._nodes[depKey];
          buildDeps.depVersions[depKey] =
              (existingDep == null || existingDep._needsPostResetRecovery)
              ? -1
              : existingDep._version;
        }
        rethrow;
      }
      final currentSource = depNode.state as Source;
      final List<Object?> acceptedStages;
      try {
        acceptedStages = _evaluateAllStages(currentSource);
      } catch (_) {
        if (depKey != ref._ownerKey) {
          buildDeps.deps.add(depKey);
          buildDeps.wholeDeps.add(depKey);
          buildDeps.depVersions.putIfAbsent(depKey, () => depNode._version);
        }
        depNode.scheduleDisposeIfNeeded(targetOwner);
        rethrow;
      }
      final selected = acceptedStages.last as Selected;
      if (depKey != ref._ownerKey) {
        buildDeps.deps.add(depKey);
        if (depNode._needsPostResetRecovery) {
          buildDeps.wholeDeps.add(depKey);
          buildDeps.depVersions.putIfAbsent(depKey, () => depNode._version);
        } else {
          buildDeps.depVersions.putIfAbsent(depKey, () => depNode._version);
          var pendingDirtyRecovery = false;
          var failedOutsideAccepted = false;
          List<Object?>? lastFailedStages;
          int? lastFailedVersion;
          List<Object?>? stagedCleanStages;
          buildDeps.selectChecks
              .putIfAbsent(depKey, () => <_SelectDepCheck>[])
              .add(
                _SelectDepCheck(
                  canAdvanceVersionWhenClean:
                      _equals == null &&
                      _parentStages.every((s) => !s.hasCustomEquals),
                  commitClean: () {
                    final clean = stagedCleanStages;
                    if (clean != null) {
                      stagedCleanStages = null;
                      acceptedStages.setAll(0, clean);
                    }
                  },
                  isDirty: () {
                    stagedCleanStages = null;
                    final latestNode = ref.container._nodes[depKey];
                    if (latestNode == null) return true;
                    if (lastFailedVersion != null &&
                        latestNode._version == lastFailedVersion) {
                      return false;
                    }
                    try {
                      final nextSource = latestNode.state as Source;
                      final tempStages = List<Object?>.of(acceptedStages);
                      final (changed, _, _, _) = _advanceStages(
                        tempStages,
                        nextSource,
                      );
                      if (changed) {
                        pendingDirtyRecovery = true;
                        failedOutsideAccepted = true;
                        lastFailedStages = _evaluateAllStages(nextSource);
                        lastFailedVersion = latestNode._version;
                        return true;
                      }
                      if (pendingDirtyRecovery) {
                        final shouldAttemptRecovery =
                            failedOutsideAccepted ||
                            lastFailedStages == null ||
                            _advanceStages(
                              List<Object?>.of(lastFailedStages!),
                              nextSource,
                            ).$1;
                        if (shouldAttemptRecovery) {
                          failedOutsideAccepted = false;
                          lastFailedStages = _evaluateAllStages(nextSource);
                          lastFailedVersion = latestNode._version;
                          return true;
                        }
                        return false;
                      }
                      stagedCleanStages = tempStages;
                      return false;
                    } catch (_) {
                      pendingDirtyRecovery = true;
                      failedOutsideAccepted = true;
                      lastFailedStages = null;
                      lastFailedVersion = latestNode._version;
                      return true;
                    }
                  },
                ),
              );
        }
        ref._syncPostAwaitDependenciesIfNeeded();
      }
      return selected;
    }
    if (buildDeps != null) {
      return ref._watchCrossContainerListenable<Selected>(this, origin);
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
    ProviderKey? ownerBuildWatcherKey,
    bool Function()? commitOnChange,
    bool Function()? canCommitClean,
    void Function(Object? originNode, int originVer, void Function() rollback)?
    onCleanAdvance,
  }) => container._listenProvider<State>(
    this,
    commitOnChange == null
        ? onData
        : (prev, next) {
            if (!commitOnChange()) return;
            onData(prev, next);
          },
    fireImmediately: fireImmediately,
    notifyObservers: notifyObservers,
    isExternal: isExternal,
    ownerBuildWatcherKey: ownerBuildWatcherKey,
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
  ProviderSubscription(
    this._cancel, [
    T Function()? read,
    bool Function()? isClosed,
  ]) : _read = read,
       _isClosed = isClosed;
  final void Function() _cancel;
  final T Function()? _read;
  final bool Function()? _isClosed;
  bool _closed = false;

  /// Whether this subscription has already been closed.
  bool get closed => _closed || (_isClosed?.call() ?? false);

  /// Reads the current snapshot value associated with this subscription.
  T read() {
    if (closed) {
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
    if (_closed) {
      _selectUpdaters[this] = null;
      return;
    }
    _closed = true;
    _selectUpdaters[this] = null;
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
    final hostContainer = ref.container;
    final owner = hostContainer._ownerContainerFor(_origin);
    final isCrossContainer = !identical(owner, hostContainer);
    if (isCrossContainer) {
      var trackedOwner = owner;
      final sub = hostContainer._listenProvider<S>(
        _origin,
        (_, _) {
          final nextOwner = hostContainer._ownerContainerFor(_origin);
          if (!identical(nextOwner, trackedOwner)) {
            trackedOwner = nextOwner;
            hostContainer._invalidators[hostContainer._canonicalKey(this)]
                ?.call(true);
          }
        },
        fireImmediately: false,
        notifyObservers: false,
        isExternal: false,
        ownerBuildWatcherKey: hostContainer._canonicalKey(this),
      );
      ref.onDispose(sub.close);
    } else {
      final selfKey = owner._canonicalKey(this);
      final targetKey = owner._canonicalKey(_origin);
      final originNode = owner._ensureNode(_origin);
      originNode.addWatcher(owner, external: false);
      owner._incExtraInternalWatch(selfKey, targetKey);
      var removed = false;
      ref.onDispose(() {
        if (removed) return;
        removed = true;
        owner._decExtraInternalWatch(selfKey, targetKey);
        originNode.removeWatcher(owner, external: false);
      });
    }
    final resolvedOwner = hostContainer._ownerContainerFor(_origin);
    final resolvedKey = resolvedOwner._canonicalKey(_origin);
    final provider = resolvedOwner._providers[resolvedKey];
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
    final hostContainer = ref.container;
    final selfKey = hostContainer._canonicalKey(this);
    final av = ref.watch(_origin);
    final builtStamp = hostContainer._currentOriginStampFor(_origin);
    hostContainer._futureOriginStamps[selfKey] = builtStamp;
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
    final builtOriginNode = builtStamp.$1;
    final builtOriginVer = builtStamp.$3;
    var pinnedForRead = false;
    KeepAliveLink? selfKeep;
    KeepAliveLink? externalOriginPin;
    late final void Function({required bool isExternal}) pinForReader;
    void clearPinCallback() {
      if (identical(hostContainer._futureReadPinCallbacks[selfKey], pinForReader)) {
        hostContainer._futureReadPinCallbacks.remove(selfKey);
      }
    }

    pinForReader = ({required bool isExternal}) {
      if (comp.isCompleted || hostContainer._isDisposed) return;
      pinnedForRead = true;
      if (isExternal) {
        if (externalOriginPin == null &&
            identical(hostContainer._ownerContainerFor(_origin), hostContainer)) {
          externalOriginPin = hostContainer._keepAlive(
            hostContainer._canonicalKey(_origin),
            isBuild: false,
          );
        }
        selfKeep?.close();
        selfKeep = null;
      } else if (externalOriginPin == null && selfKeep == null) {
        selfKeep = hostContainer._keepAlive(selfKey, isBuild: true);
      }
    };
    hostContainer._futureReadPinCallbacks[selfKey] = pinForReader;

    late final ProviderSubscription<AsyncValue<T>> cancel;
    late final void Function() onNodeLifecycle;
    late final void Function() onContainerCleanup;
    final ancestorCleanups = <(ProviderContainer, void Function())>[];
    var anyDisposed = false;
    var cleanedUp = false;
    void cleanupListeners() {
      if (cleanedUp) return;
      cleanedUp = true;
      clearPinCallback();
      hostContainer._nodes[selfKey]?._disposeCallbacks.remove(onNodeLifecycle);
      hostContainer._resetCleanups.remove(onContainerCleanup);
      for (final (ancContainer, cb) in ancestorCleanups) {
        ancContainer._resetCleanups.remove(cb);
      }
      externalOriginPin?.close();
      externalOriginPin = null;
      selfKeep?.close();
      selfKeep = null;
      cancel.close();
    }

    onContainerCleanup = () {
      cleanupListeners();
      if (!comp.isCompleted) {
        comp.completeError(
          CancelledMutation(
            anyDisposed || hostContainer._isDisposed
                ? 'container disposed'
                : 'container reset',
          ),
        );
      }
    };

    ProviderContainer? anc = hostContainer.parent;
    while (anc != null) {
      final capturedAnc = anc;
      late void Function() onAncestorCleanup;
      void reRegisterIfStillPending() {
        if (!capturedAnc._isDisposed &&
            !hostContainer._isDisposed &&
            !comp.isCompleted &&
            !cleanedUp) {
          capturedAnc._resetCleanups.add(onAncestorCleanup);
        }
      }

      onAncestorCleanup = () {
        if (hostContainer._isDisposed) {
          anyDisposed = true;
          onContainerCleanup();
          return;
        }
        ProviderContainer? currentOwner;
        try {
          currentOwner = hostContainer._ownerContainerFor(_origin);
        } catch (_) {
          currentOwner = capturedAnc;
        }
        if (!identical(currentOwner, capturedAnc)) {
          if (!capturedAnc._isDisposed) {
            reRegisterIfStillPending();
            return;
          }
          var isBetween = false;
          ProviderContainer? c = hostContainer.parent;
          while (c != null && !identical(c, currentOwner)) {
            if (identical(c, capturedAnc)) {
              isBetween = true;
              break;
            }
            c = c.parent;
          }
          if (!isBetween) {
            reRegisterIfStillPending();
            return;
          }
        }
        if (capturedAnc._isDisposed) {
          anyDisposed = true;
        }
        onContainerCleanup();
      };

      capturedAnc._resetCleanups.add(onAncestorCleanup);
      ancestorCleanups.add((capturedAnc, onAncestorCleanup));
      anc = anc.parent;
    }

    hostContainer._resetCleanups.add(onContainerCleanup);
    var ignoreStampedEvent = false;
    cancel = hostContainer._listenProvider<AsyncValue<T>>(
      _origin,
      (_, next) {
        if (ignoreStampedEvent) {
          ignoreStampedEvent = false;
          return;
        }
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
      ownerBuildWatcherKey: selfKey,
      onEventStamp: (node, ver) {
        ignoreStampedEvent =
            identical(node, builtOriginNode) && ver <= builtOriginVer;
      },
    );
    onNodeLifecycle = () {
      if (cleanedUp) return;
      final currentNode = hostContainer._nodes[selfKey];
      final nodeDisposed = currentNode == null || currentNode._disposed;
      if (hostContainer._isDisposed ||
          hostContainer._evictingLocalizationKeys.contains(selfKey) ||
          (nodeDisposed && !pinnedForRead)) {
        cleanupListeners();
      } else {
        clearPinCallback();
        if (!comp.isCompleted && !pinnedForRead && currentNode != null) {
          currentNode.addDispose(onNodeLifecycle);
        }
      }
    };
    ref.onDispose(onNodeLifecycle);
    unawaited(
      comp.future
          .whenComplete(cleanupListeners)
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
      identical(this, other) ||
      (other is IdleMutationState<dynamic> && other.runtimeType == runtimeType);

  @override
  int get hashCode => Object.hash(IdleMutationState, runtimeType);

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
    required this.originProvider,
  }) : _descendants = <ProviderContainer>[descendant],
       _overriddenScopesBelowAncestor = _collectOverriddenScopesBetween(
         ancestor,
         descendant,
       ),
       _overriddenProvidersBelowAncestor = _collectOverriddenProvidersBetween(
         ancestor,
         descendant,
       );

  _ProbeContext._captured({
    required this.ancestor,
    required this.descendant,
    required this.originProvider,
    required Set<Scope<dynamic>> overriddenScopes,
    required Set<ProviderKey> overriddenProviders,
  }) : _descendants = <ProviderContainer>[descendant],
       _overriddenScopesBelowAncestor = Set<Scope<dynamic>>.of(overriddenScopes),
       _overriddenProvidersBelowAncestor = Set<ProviderKey>.of(
         overriddenProviders,
       );

  final ProviderContainer ancestor;
  final ProviderContainer descendant;
  final ProviderBase<dynamic> originProvider;
  final List<ProviderContainer> _descendants;
  final Set<Scope<dynamic>> _overriddenScopesBelowAncestor;
  final Set<ProviderKey> _overriddenProvidersBelowAncestor;
  bool isActive = true;
  bool isAsyncInFlight = false;
  bool localizedToChild = false;
  final Map<Object, (bool existed, Object? previousValue)> cacheUndoLog = {};
  final List<KeepAliveLink> probeKeepLinks = <KeepAliveLink>[];

  void closeProbeKeepLinks() {
    if (probeKeepLinks.isEmpty) return;
    for (final link in probeKeepLinks) {
      link.close();
    }
    probeKeepLinks.clear();
  }

  bool get allDescendantsDisposed => _descendants.every((d) => d._isDisposed);

  void absorbDescendant(ProviderContainer other) {
    if (other._isDisposed || identical(other, ancestor)) return;
    if (_descendants.any((d) => identical(d, other))) return;
    _descendants.add(other);
    _overriddenScopesBelowAncestor.addAll(
      _collectOverriddenScopesBetween(ancestor, other),
    );
    _overriddenProvidersBelowAncestor.addAll(
      _collectOverriddenProvidersBetween(ancestor, other),
    );
  }

  _ProbeContext? renewForRebuild() {
    if (localizedToChild) return null;
    final ancKey = ancestor._canonicalKey(originProvider);
    final stillDelegating = <ProviderContainer>[];
    for (final d in _descendants) {
      if (!d._isDisposed &&
          !identical(d, ancestor) &&
          !ProviderContainer._dependsOnOverridesBetween(
            ancestor,
            d,
            ancKey,
            <ProviderKey>{},
          )) {
        stillDelegating.add(d);
      }
    }
    if (stillDelegating.isEmpty) {
      if (!allDescendantsDisposed ||
          (_overriddenScopesBelowAncestor.isEmpty &&
              _overriddenProvidersBelowAncestor.isEmpty)) {
        return null;
      }
      return _ProbeContext._captured(
        ancestor: ancestor,
        descendant: descendant,
        originProvider: originProvider,
        overriddenScopes: _overriddenScopesBelowAncestor,
        overriddenProviders: _overriddenProvidersBelowAncestor,
      );
    }
    final primary = stillDelegating.first;
    final next = _ProbeContext(
      ancestor: ancestor,
      descendant: primary,
      originProvider: originProvider,
    );
    for (var i = 1; i < stillDelegating.length; i++) {
      next.absorbDescendant(stillDelegating[i]);
    }
    return next;
  }

  void localizeLiveDescendants(ProviderContainer host) {
    for (final desc in _descendants) {
      if (!desc._isDisposed) {
        final targetOwner = desc._ownerContainerFor(originProvider);
        if (!identical(targetOwner, host)) {
          final childNode = targetOwner._ensureNode(originProvider);
          childNode.scheduleDisposeIfNeeded(targetOwner);
        }
      }
    }
  }

  static Set<Scope<dynamic>> _collectOverriddenScopesBetween(
    ProviderContainer ancestor,
    ProviderContainer descendant,
  ) {
    final result = <Scope<dynamic>>{};
    ProviderContainer? cur = descendant;
    while (cur != null && !identical(cur, ancestor)) {
      result.addAll(cur._scopes.keys);
      cur = cur.parent;
    }
    return result;
  }

  static Set<ProviderKey> _collectOverriddenProvidersBetween(
    ProviderContainer ancestor,
    ProviderContainer descendant,
  ) {
    final result = <ProviderKey>{};
    ProviderContainer? cur = descendant;
    while (cur != null && !identical(cur, ancestor)) {
      result.addAll(cur._providerOverrides.keys);
      result.addAll(cur._nodes.keys);
      for (final origin in cur._origins.values) {
        result.add(ancestor._canonicalKey(origin));
        result.add(origin.key);
      }
      cur = cur.parent;
    }
    return result;
  }

  bool isScopeOverriddenBelowAncestor(Scope<dynamic> scope) =>
      _overriddenScopesBelowAncestor.contains(scope);

  bool _isAtOrAboveAncestor(ProviderContainer candidate) {
    ProviderContainer? cur = ancestor;
    while (cur != null) {
      if (identical(cur, candidate)) return true;
      cur = cur.parent;
    }
    return false;
  }

  bool _dependsOnCapturedOverrides(
    ProviderContainer start,
    ProviderKey key,
    Set<ProviderKey> visited,
  ) {
    if (!visited.add(key)) return false;
    if (_overriddenProvidersBelowAncestor.contains(key)) return true;
    final holder = ProviderContainer._findHolderAtOrAbove(start, key);
    if (holder == null) return false;
    final scopes = holder._scopeDependencies[key];
    if (scopes != null) {
      for (final s in scopes) {
        if (_overriddenScopesBelowAncestor.contains(s)) return true;
      }
    }
    final callScopes = holder._callScopeDependencies[key];
    if (callScopes != null) {
      for (final s in callScopes) {
        if (_overriddenScopesBelowAncestor.contains(s)) return true;
      }
    }
    final deps = holder._recordedDependencies[key] ?? holder._dependencies[key];
    if (deps != null) {
      for (final dep in deps) {
        if (_dependsOnCapturedOverrides(start, dep, visited)) return true;
      }
    }
    final callDeps = holder._callRecordedDependencies[key];
    if (callDeps != null) {
      for (final dep in callDeps) {
        if (_dependsOnCapturedOverrides(start, dep, visited)) return true;
      }
    }
    return false;
  }

  bool isProviderLocalizedBelowAncestor(ProviderBase<dynamic> dep) {
    ProviderBase<dynamic>? d = dep;
    while (d != null) {
      if (_overriddenProvidersBelowAncestor.contains(
            ancestor._canonicalKey(d),
          ) ||
          _overriddenProvidersBelowAncestor.contains(
            descendant._canonicalKey(d),
          ) ||
          _overriddenProvidersBelowAncestor.contains(d.key)) {
        return true;
      }
      for (final desc in _descendants) {
        if (_overriddenProvidersBelowAncestor.contains(desc._canonicalKey(d))) {
          return true;
        }
      }
      d = d._delegatedOrigin;
    }
    ProviderBase<dynamic> targetToCheck = dep;
    while (targetToCheck is _FutureProvider ||
        targetToCheck is _NotifierProvider) {
      targetToCheck = targetToCheck._delegatedOrigin!;
    }
    var checkedLiveDescendant = false;
    for (final desc in _descendants) {
      if (desc._isDisposed) continue;
      checkedLiveDescendant = true;
      final depOwner = desc._ownerContainerFor(targetToCheck);
      if (!_isAtOrAboveAncestor(depOwner)) {
        return true;
      }
    }
    if (checkedLiveDescendant) {
      return false;
    }
    // All probing descendants were disposed mid-flight while another retainer exists:
    // resolve transitive dependencies against pre-captured override sets.
    final depKey = ancestor._canonicalKey(targetToCheck);
    if (_dependsOnCapturedOverrides(ancestor, depKey, <ProviderKey>{})) {
      return true;
    }
    if (!ancestor._nodes.containsKey(depKey)) {
      final subProbe = _ProbeContext._captured(
        ancestor: ancestor,
        descendant: descendant,
        originProvider: targetToCheck,
        overriddenScopes: _overriddenScopesBelowAncestor,
        overriddenProviders: _overriddenProvidersBelowAncestor,
      );
      if (!ancestor._probeEnsureNode(targetToCheck, subProbe)) {
        return true;
      }
    }
    return false;
  }
}

final class _CrossWatchEntry {
  _CrossWatchEntry(this.sub);
  final ProviderSubscription<dynamic> sub;
  bool active = true;
  void Function()? _rollbackCleanAdvance;

  void recordCleanAdvance(
    Object? originNode,
    int originVer,
    void Function() rollback,
  ) {
    _rollbackCleanAdvance ??= rollback;
  }

  void rollbackAnyCleanAdvance() {
    final rb = _rollbackCleanAdvance;
    if (rb != null) {
      _rollbackCleanAdvance = null;
      rb();
    }
  }

  void close() {
    if (!active) return;
    active = false;
    _rollbackCleanAdvance = null;
    sub.close();
  }
}

final class _SelectDepCheck {
  const _SelectDepCheck({
    required this.isDirty,
    required this.commitClean,
    required this.canAdvanceVersionWhenClean,
  });
  final bool Function() isDirty;
  final void Function() commitClean;
  final bool canAdvanceVersionWhenClean;
}

final class _BuildDeps {
  final Set<ProviderKey> deps = <ProviderKey>{};
  final Set<ProviderKey> wholeDeps = <ProviderKey>{};
  final Set<ProviderKey> recordedDeps = <ProviderKey>{};
  final Set<Scope<dynamic>> scopeDeps = <Scope<dynamic>>{};
  final Map<ProviderKey, int> depVersions = <ProviderKey, int>{};
  final Map<ProviderKey, List<_SelectDepCheck>> selectChecks =
      <ProviderKey, List<_SelectDepCheck>>{};
  final List<_CrossWatchEntry> crossWatchSubs = <_CrossWatchEntry>[];

  _BuildDeps snapshot() {
    final copy = _BuildDeps();
    copy.deps.addAll(deps);
    copy.wholeDeps.addAll(wholeDeps);
    copy.recordedDeps.addAll(recordedDeps);
    copy.scopeDeps.addAll(scopeDeps);
    copy.depVersions.addAll(depVersions);
    for (final e in selectChecks.entries) {
      copy.selectChecks[e.key] = List<_SelectDepCheck>.of(e.value);
    }
    copy.crossWatchSubs.addAll(crossWatchSubs);
    return copy;
  }
}

final class _NodeEvent<T> {
  const _NodeEvent(this.seq, this.value, this.zone);
  final int seq;
  final T value;
  final Zone zone;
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
  bool _pendingRecoveryNotify = false;
  bool _needsPostResetRecovery = false;
  int _version = 0;
  int _lastObserverNotifiedSeq = 0;
  StreamSubscription<dynamic>? _depSub;

  // --- autoDispose 管理 ---
  final bool autoDispose;
  final Duration autoDisposeDelay;
  int _watchers = 0;
  int _externalWatchers = 0;
  int _keeps = 0;
  int _buildKeeps = 0;
  final List<KeepAliveLink> _committedBuildKeepLinks = <KeepAliveLink>[];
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

  KeepAliveLink keepAlive(ProviderContainer c, {bool isBuild = false}) {
    if (_disposed) return KeepAliveLink._(() {});
    _keeps++;
    if (isBuild) _buildKeeps++;
    _cancelDisposeTimer();
    final keepEpoch = c._epoch;
    return KeepAliveLink._(() {
      if (_disposed || c._isDisposed || c._epoch != keepEpoch) return;
      if (_keeps > 0) _keeps--;
      if (isBuild && _buildKeeps > 0) _buildKeeps--;
      _maybeScheduleDispose(c);
    });
  }

  void _replaceCommittedBuildKeepLinks(List<KeepAliveLink>? nextLinks) {
    if (_committedBuildKeepLinks.isNotEmpty) {
      final prev = List<KeepAliveLink>.of(_committedBuildKeepLinks);
      _committedBuildKeepLinks.clear();
      for (final link in prev) {
        link.close();
      }
    }
    if (nextLinks != null && nextLinks.isNotEmpty) {
      for (final link in nextLinks) {
        if (!link._closed) {
          _committedBuildKeepLinks.add(link);
        }
      }
    }
  }

  void _closeCommittedBuildKeepLinks() {
    _replaceCommittedBuildKeepLinks(null);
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
  final List<_CrossWatchEntry> _crossWatchSubs = [];

  void addDispose(void Function() cb) => _disposeCallbacks.add(cb);
  void addRefLifecycle(_RefLifecycle lifecycle) =>
      _refLifecycles.add(lifecycle);

  void _closeCrossWatchSubs() {
    if (_crossWatchSubs.isEmpty) return;
    final list = List<_CrossWatchEntry>.of(_crossWatchSubs);
    _crossWatchSubs.clear();
    for (final entry in list) {
      entry.close();
    }
  }

  void runDisposers() {
    if (_refLifecycles.isNotEmpty) {
      final lifecycles = List<_RefLifecycle>.of(_refLifecycles);
      _refLifecycles.clear();
      for (final lifecycle in lifecycles) {
        lifecycle.mounted = false;
      }
    }
    if (_disposeCallbacks.isNotEmpty) {
      final cbs = List<void Function()>.of(_disposeCallbacks);
      _disposeCallbacks.clear();
      for (var i = cbs.length - 1; i >= 0; i--) {
        try {
          cbs[i]();
        } catch (_) {}
      }
    }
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
  Object? _lastFailedCrossOriginNode;
  int _lastFailedCrossOriginVer = -1;
  bool _needsFailedRebuildRecovery = false;

  final _controller = StreamController<_NodeEvent<T>>.broadcast();

  @override
  T get state => _state;

  void _setRecoveredState(T s) {
    if (_disposed || _controller.isClosed) return;
    _needsFailedRebuildRecovery = false;
    final forceNotify = _needsPostResetRecovery;
    _needsPostResetRecovery = false;
    final prev = _state;
    _state = s;
    if (forceNotify || _shouldNotify(prev, s)) {
      final seq = ++_version;
      _controller.add(_NodeEvent<T>(seq, s, Zone.current));
    }
  }

  @override
  set state(T s) {
    if (_disposed || _controller.isClosed) return;
    final prev = _state;
    _state = s;
    if (_shouldNotify(prev, s)) {
      final seq = ++_version;
      _controller.add(_NodeEvent<T>(seq, s, Zone.current));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelDisposeTimer();
    _closeCommittedBuildKeepLinks();
    _closeCrossWatchSubs();
    runDisposers();
    _depSub?.cancel();
    _depSub = null;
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
  _ProbeContext? _activeProbe;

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
      _controller.add(_NodeEvent<S>(seq, s, Zone.current));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _activeProbe = null;
    _cancelDisposeTimer();
    _closeCommittedBuildKeepLinks();
    _closeCrossWatchSubs();
    runDisposers();
    _depSub?.cancel();
    _depSub = null;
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
  _PendingKeepAlive({this.isBuild = false});
  final bool isBuild;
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
        final prevOverride = _providerOverrides[originKey];
        if (prevOverride != null && prevOverride.key != originKey) {
          _overrideToOriginKey.remove(prevOverride.key);
        }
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
  final Map<ProviderKey, Set<ProviderKey>> _wholeDependencies = {};
  final Map<ProviderKey, Set<ProviderKey>> _dependents = {};
  final Map<ProviderKey, Map<ProviderKey, int>> _extraInternalWatchEdges = {};
  final Map<ProviderKey, void Function({required bool isExternal})>
      _futureReadPinCallbacks = {};
  final Map<ProviderKey, (_Node<dynamic>?, int, int)> _futureOriginStamps = {};
  final Set<ProviderKey> _evictingLocalizationKeys = {};
  int _internalBuildAccessDepth = 0;
  final Map<ProviderKey, Map<ProviderKey, int>> _depVersions = {};
  final Map<ProviderKey, Map<ProviderKey, List<_SelectDepCheck>>>
      _depSelectChecks = {};
  final Map<ProviderKey, Set<ProviderKey>> _recordedDependencies = {};
  final Map<ProviderKey, Set<Scope<dynamic>>> _scopeDependencies = {};
  final Map<ProviderKey, Set<ProviderKey>> _callRecordedDependencies = {};
  final Map<ProviderKey, Set<Scope<dynamic>>> _callScopeDependencies = {};
  final Map<ProviderKey, Set<void Function()>> _childMigrationCallbacks = {};
  final Map<ProviderKey, Set<void Function()>> _childCallMigrationCallbacks =
      {};
  final Set<ProviderSubscription<dynamic>> _delegatedSubscriptions = {};
  final Set<ProviderKey> _buildingSyncKeys = {};
  Set<ProviderKey>? _activeCascadePending;
  final Set<ProviderKey> _activeCascadeInProgress = {};
  final Set<ProviderKey> _flushingCascadeKeys = {};
  Set<ProviderKey>? _activeResetPending;
  Map<ProviderKey, (Object, StackTrace)>? _failedResetErrors;
  void Function(Object, StackTrace)? _onResetError;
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
      if (mapped != null) {
        if (identical(
          _lookupProviderOverride(mapped),
          cur._providerOverrides[mapped],
        )) {
          return mapped;
        }
        return raw;
      }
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

  // Mutationストア: (ownerKey, symbol, resultType) -> state
  final Map<_MutationKey, MutationState<dynamic>> _mutations = {};

  // Concurrency 管理（tokenKey -> 状態）
  final Map<_MutationKey, _TokenConcurrencyState> _concStates = {};
  Zone? _activeEventZone;

  /// Reads the current snapshot value of [provider] (or a `.select(...)` slice).
  S read<S>(ProviderListenable<S> provider) {
    _checkNotDisposed();
    return provider._readFrom(this);
  }

  S _readProvider<S>(ProviderBase<S> provider) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    final isExternal =
        _internalBuildAccessDepth == 0 && owner._internalBuildAccessDepth == 0;
    return owner._readLocal<S>(provider, isExternalAccess: isExternal);
  }

  S _readLocal<S>(ProviderBase<S> provider, {bool? isExternalAccess}) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    _flushPendingCascadeNodeIfNeeded(key);
    final _Node<dynamic> n = _ensureNode(provider);
    final isExternal = isExternalAccess ?? (_internalBuildAccessDepth == 0);
    _futureReadPinCallbacks[key]?.call(isExternal: isExternal);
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
    ProviderKey? ownerBuildWatcherKey,
    void Function(S migratedValue)? onSilentMigration,
    void Function(_Node<dynamic> node, int version)? onEventStamp,
  }) {
    _checkNotDisposed();
    var activeOwner = _ownerContainerFor(provider);
    if (identical(activeOwner, this)) {
      final sub = _listenLocal<S>(
        provider,
        onData,
        fireImmediately: fireImmediately,
        notifyObservers: notifyObservers,
        isExternal: isExternal,
        onEventStamp: onEventStamp,
      );
      if (ownerBuildWatcherKey == null) {
        return sub;
      }
      final targetKey = _canonicalKey(provider);
      _incExtraInternalWatch(ownerBuildWatcherKey, targetKey);
      var released = false;
      return ProviderSubscription<S>(
        () {
          if (!released) {
            released = true;
            _decExtraInternalWatch(ownerBuildWatcherKey, targetKey);
          }
          sub.close();
        },
        sub.read,
        () => sub.closed,
      );
    }

    var outerClosed = false;
    ProviderSubscription<S>? innerSub;
    ProviderKey? trackedLocalWatchTarget;
    late final ProviderSubscription<S> outerSub;
    late void Function() maybeMigrate;
    late S lastVal;

    void registerMigrationKeys(ProviderContainer target) {
      ProviderBase<dynamic>? cur = provider;
      while (cur != null) {
        final k = target._canonicalKey(cur);
        target._childMigrationCallbacks
            .putIfAbsent(k, () => <void Function()>{})
            .add(maybeMigrate);
        cur = cur._delegatedOrigin;
      }
    }

    void unregisterMigrationKeys(ProviderContainer target) {
      ProviderBase<dynamic>? cur = provider;
      while (cur != null) {
        final k = target._canonicalKey(cur);
        final callbacks = target._childMigrationCallbacks[k];
        callbacks?.remove(maybeMigrate);
        if (callbacks != null && callbacks.isEmpty) {
          target._childMigrationCallbacks.remove(k);
        }
        cur = cur._delegatedOrigin;
      }
    }

    void handleInnerEvent(S? prev, S next) {
      if (_isDisposed || outerClosed) return;
      final resolvedOwner = _ownerContainerFor(provider);
      if (!identical(resolvedOwner, activeOwner)) {
        maybeMigrate();
        return;
      }
      lastVal = next;
      onData(prev, next);
    }

    void detachFromActiveOwner() {
      if (ownerBuildWatcherKey != null && trackedLocalWatchTarget != null) {
        _decExtraInternalWatch(ownerBuildWatcherKey, trackedLocalWatchTarget!);
        trackedLocalWatchTarget = null;
      }
      unregisterMigrationKeys(activeOwner);
      innerSub?.close();
      innerSub = null;
    }

    void attachToActiveOwner() {
      final cross = !identical(activeOwner, this);
      if (cross) {
        registerMigrationKeys(activeOwner);
      }
      innerSub = activeOwner._listenLocal<S>(
        provider,
        handleInnerEvent,
        fireImmediately: false,
        notifyObservers: notifyObservers,
        isExternal: isExternal || cross,
        onEventStamp: onEventStamp,
      );
      if (!cross && ownerBuildWatcherKey != null) {
        final targetKey = _canonicalKey(provider);
        trackedLocalWatchTarget = targetKey;
        _incExtraInternalWatch(ownerBuildWatcherKey, targetKey);
      }
    }

    maybeMigrate = () {
      if (_isDisposed || outerClosed) return;
      final resolvedOwner = _ownerContainerFor(provider);
      if (identical(resolvedOwner, activeOwner)) {
        _notifyChildMigrationCheck(_canonicalKey(provider));
        return;
      }
      final prevVal = lastVal;
      detachFromActiveOwner();
      activeOwner = resolvedOwner;
      attachToActiveOwner();
      final migratedVal = innerSub!.read();
      lastVal = migratedVal;
      final activeKey = activeOwner._canonicalKey(provider);
      final migratedNode = activeOwner._nodes[activeKey];
      if (migratedNode != null) {
        onEventStamp?.call(migratedNode, migratedNode._version);
      }
      final actualProv = activeOwner._providers[activeKey] ?? provider;
      if (actualProv.updateShouldNotify(prevVal, migratedVal)) {
        onData(prevVal, migratedVal);
      } else {
        onSilentMigration?.call(migratedVal);
      }
      _notifyChildMigrationCheck(_canonicalKey(provider));
    };

    activeOwner._flushPendingCascadeNodeIfNeeded(
      activeOwner._canonicalKey(provider),
    );
    final initNode = activeOwner._ensureNode(provider);
    lastVal = initNode.state as S;
    attachToActiveOwner();

    outerSub = ProviderSubscription<S>(
      () {
        if (outerClosed) return;
        outerClosed = true;
        _delegatedSubscriptions.remove(outerSub);
        detachFromActiveOwner();
      },
      () {
        _checkNotDisposed();
        maybeMigrate();
        return innerSub!.read();
      },
      () => _isDisposed || outerClosed || (innerSub?.closed ?? true),
    );
    _delegatedSubscriptions.add(outerSub);

    if (fireImmediately) {
      try {
        final activeKey = activeOwner._canonicalKey(provider);
        final activeNode = activeOwner._nodes[activeKey];
        if (activeNode != null) {
          onEventStamp?.call(activeNode, activeNode._version);
        }
        if (notifyObservers) {
          final actualProvider = activeOwner._providers[activeKey] ?? provider;
          activeOwner._notifyDidUpdate(actualProvider, null, lastVal);
        }
        onData(null, lastVal);
      } catch (_) {
        outerSub.close();
        rethrow;
      }
    }
    return outerSub;
  }

  ProviderSubscription<S> _listenLocal<S>(
    ProviderBase<S> provider,
    void Function(S? previous, S next) onData, {
    required bool fireImmediately,
    bool notifyObservers = true,
    bool isExternal = false,
    void Function(_Node<dynamic> node, int version)? onEventStamp,
  }) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    _flushPendingCascadeNodeIfNeeded(key);
    final _Node<dynamic> n = _ensureNode(provider);
    n.addWatcher(this, external: isExternal);
    var previous = n.state as S;
    void handleEvent(_NodeEvent<dynamic> event) {
      final typedNext = event.value as S;
      final prev = previous;
      previous = typedNext;
      final prevEventZone = _activeEventZone;
      _activeEventZone = event.zone;
      try {
        onEventStamp?.call(n, event.seq);
        if (notifyObservers && n._lastObserverNotifiedSeq != event.seq) {
          n._lastObserverNotifiedSeq = event.seq;
          final actualProvider = _providers[key] ?? provider;
          _notifyDidUpdate(actualProvider, prev, typedNext);
        }
        onData(prev, typedNext);
      } finally {
        _activeEventZone = prevEventZone;
      }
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
      try {
        onEventStamp?.call(n, n._version);
        if (notifyObservers) {
          final actualProvider = _providers[key] ?? provider;
          _notifyDidUpdate(actualProvider, null, previous);
        }
        onData(null, previous);
      } catch (_) {
        sub.cancel();
        n.removeWatcher(this, external: isExternal);
        rethrow;
      }
    }
    return ProviderSubscription<S>(
      () {
        sub.cancel();
        n.removeWatcher(this, external: isExternal);
      },
      () {
        _checkNotDisposed();
        _flushPendingCascadeNodeIfNeeded(key);
        return (_nodes[key] ?? n).state as S;
      },
      () => _isDisposed,
    );
  }

  /// Invalidates [provider] and optionally keeps the previous value.
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) {
    _checkNotDisposed();
    final owner = _ownerContainerFor(provider);
    if (!identical(owner, this) && _hasAnyOverridesBetween(owner, this)) {
      final probe = _ProbeContext(
        ancestor: owner,
        descendant: this,
        originProvider: provider,
      );
      try {
        owner._invalidateTyped(
          provider,
          keepPrevious: keepPrevious,
          probe: probe,
        );
        return;
      } on _LocalizeToChildSignal {
        final localizedOwner = _ownerContainerFor(provider);
        final localKey = localizedOwner._canonicalKey(provider);
        if (localizedOwner._nodes.containsKey(localKey)) {
          localizedOwner._invalidateTyped(provider, keepPrevious: keepPrevious);
        } else {
          final n = localizedOwner._ensureNode(provider);
          n.scheduleDisposeIfNeeded(localizedOwner);
        }
        return;
      }
    }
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
    _ProbeContext? probe,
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
    if (actualProvider is MutationToken) {
      final mutKey = _mutationKey(actualProvider);
      if ((_activeMutationRuns[mutKey] ?? 0) == 0) {
        _mutations.remove(mutKey);
        for (final entry in _providers.entries) {
          final p = entry.value;
          if (p is MutationToken<dynamic> && _mutationKey(p) == mutKey) {
            _nodes[entry.key]?.state = (p as dynamic).initialState();
          }
        }
      }
      node?.scheduleDisposeIfNeeded(this);
      return;
    }
    node ??= _ensureNode(provider, probe: probe);

    if (actualProvider is Provider) {
      try {
        _rebuildSync(
          key,
          actualProvider,
          node as _SyncNode<dynamic>,
          probe: probe,
          preservePartialDepsOnFail: discardPrevious,
        );
      } finally {
        if (identical(_nodes[key], node)) {
          node.scheduleDisposeIfNeeded(this);
        }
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
      final prevProbe = asyncNode._activeProbe;
      var effectiveProbe = probe;
      var inheritedProbe = false;
      if (prevProbe != null && !identical(prevProbe, probe)) {
        if (prevProbe.isActive) {
          _rollbackProbeCache(prevProbe);
          prevProbe.closeProbeKeepLinks();
          prevProbe.isActive = false;
          if (effectiveProbe == null) {
            effectiveProbe = prevProbe.renewForRebuild();
            inheritedProbe = effectiveProbe != null;
          } else {
            for (final d in prevProbe._descendants) {
              effectiveProbe.absorbDescendant(d);
            }
          }
        }
      }
      asyncNode._cancelDisposeTimer();
      asyncNode._closeCommittedBuildKeepLinks();
      asyncNode._closeCrossWatchSubs();
      asyncNode.runDisposers();
      asyncNode._sub?.cancel();
      asyncNode._sub = null;
      asyncNode._activeProbe = effectiveProbe;

      if (keepPrevious && hasPrev) {
        asyncNode.state = ap.makeRefreshing(prev);
      } else {
        asyncNode.state = ap.makeLoading(prev);
      }

      final buildDeps = _BuildDeps();
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        buildDeps: buildDeps,
        probe: effectiveProbe,
      );
      final buildId = ++asyncNode._buildId;
      try {
        final res = actualProvider._buildWithCore(ref);
        if (effectiveProbe != null && effectiveProbe.localizedToChild) {
          if (res is Future) {
            unawaited(res.then((_) {}, onError: (_, _) {}));
          }
          throw const _LocalizeToChildSignal();
        }

        if (res is Future) {
          ref._asyncSuspended = true;
          if (effectiveProbe != null) {
            effectiveProbe.isAsyncInFlight = true;
          }
          if (!asyncNode._disposed &&
              !asyncNode._controller.isClosed &&
              asyncNode._buildId == buildId &&
              identical(_nodes[key], asyncNode)) {
            _setDependencies(key, buildDeps.snapshot());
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
              if (effectiveProbe != null && effectiveProbe.localizedToChild) {
                effectiveProbe.isActive = false;
                if (identical(asyncNode._activeProbe, effectiveProbe)) {
                  asyncNode._activeProbe = null;
                }
                ref._closeBuildKeepLinks();
                _rollbackProbeCache(effectiveProbe);
                _preserveProbeDependencies(key, buildDeps);
                if (_hasNoExternalRetainers(key)) {
                  _disposeUnretainedReverseDependentsOf(key);
                  _disposeNode(key, preserveRecordedOverrides: true);
                } else {
                  _invalidateTyped(
                    provider,
                    canonicalKey: key,
                    keepPrevious: keepPrevious,
                    discardPrevious: discardPrevious,
                  );
                }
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
              if (e is _LocalizeToChildSignal ||
                  (effectiveProbe != null && effectiveProbe.localizedToChild)) {
                effectiveProbe?.isActive = false;
                if (identical(asyncNode._activeProbe, effectiveProbe)) {
                  asyncNode._activeProbe = null;
                }
                ref._closeBuildKeepLinks();
                _rollbackProbeCache(effectiveProbe);
                _preserveProbeDependencies(key, buildDeps);
                if (_hasNoExternalRetainers(key)) {
                  _disposeUnretainedReverseDependentsOf(key);
                  _disposeNode(key, preserveRecordedOverrides: true);
                } else {
                  _invalidateTyped(
                    provider,
                    canonicalKey: key,
                    keepPrevious: keepPrevious,
                    discardPrevious: discardPrevious,
                  );
                }
                return;
              }
              asyncNode.state = hasPrev
                  ? ap.makeError(e, st, prev)
                  : ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() {
            effectiveProbe?.isActive = false;
            if (identical(asyncNode._activeProbe, effectiveProbe)) {
              asyncNode._activeProbe = null;
            }
            if (_isDisposed ||
                asyncNode._disposed ||
                asyncNode._controller.isClosed ||
                asyncNode._buildId != buildId ||
                !identical(_nodes[key], asyncNode)) {
              return;
            }
            _finalizeAsyncDependencies(key, buildDeps);
            asyncNode.scheduleDisposeIfNeeded(this);
          });
        } else {
          effectiveProbe?.isActive = false;
          if (identical(asyncNode._activeProbe, effectiveProbe)) {
            asyncNode._activeProbe = null;
          }
          if (!asyncNode._disposed &&
              asyncNode._buildId == buildId &&
              identical(_nodes[key], asyncNode)) {
            _setDependencies(key, buildDeps);
            asyncNode.state = ap.makeData(res);
            asyncNode.scheduleDisposeIfNeeded(this);
          }
        }
      } on _LocalizeToChildSignal {
        void handleSyncLocalize() {
          effectiveProbe?.isActive = false;
          if (identical(asyncNode._activeProbe, effectiveProbe)) {
            asyncNode._activeProbe = null;
          }
          for (final entry in buildDeps.crossWatchSubs) {
            entry.close();
          }
          ref._closeBuildKeepLinks();
          _rollbackProbeCache(effectiveProbe);
          _preserveProbeDependencies(key, buildDeps);
          asyncNode._closeCrossWatchSubs();
          asyncNode.runDisposers();
          asyncNode._sub?.cancel();
          asyncNode._sub = null;
          for (final depKey in buildDeps.deps) {
            _nodes[depKey]?.scheduleDisposeIfNeeded(this);
          }
          if (inheritedProbe) {
            _notifyChildMigrationCheck(key);
            effectiveProbe?.localizeLiveDescendants(this);
          }
          if (_hasNoExternalRetainers(key)) {
            _disposeUnretainedReverseDependentsOf(key);
            _disposeNode(key, preserveRecordedOverrides: true);
          } else {
            _invalidateTyped(
              provider,
              canonicalKey: key,
              keepPrevious: keepPrevious,
              discardPrevious: discardPrevious,
            );
          }
        }

        handleSyncLocalize();
        if (inheritedProbe) {
          return;
        }
        rethrow;
      } catch (e, st) {
        if (effectiveProbe != null && effectiveProbe.localizedToChild) {
          effectiveProbe.isActive = false;
          if (identical(asyncNode._activeProbe, effectiveProbe)) {
            asyncNode._activeProbe = null;
          }
          for (final entry in buildDeps.crossWatchSubs) {
            entry.close();
          }
          ref._closeBuildKeepLinks();
          _rollbackProbeCache(effectiveProbe);
          _preserveProbeDependencies(key, buildDeps);
          asyncNode._closeCrossWatchSubs();
          asyncNode.runDisposers();
          asyncNode._sub?.cancel();
          asyncNode._sub = null;
          for (final depKey in buildDeps.deps) {
            _nodes[depKey]?.scheduleDisposeIfNeeded(this);
          }
          if (inheritedProbe) {
            _notifyChildMigrationCheck(key);
            effectiveProbe.localizeLiveDescendants(this);
          }
          if (_hasNoExternalRetainers(key)) {
            _disposeUnretainedReverseDependentsOf(key);
            _disposeNode(key, preserveRecordedOverrides: true);
          } else {
            _invalidateTyped(
              provider,
              canonicalKey: key,
              keepPrevious: keepPrevious,
              discardPrevious: discardPrevious,
            );
          }
          if (inheritedProbe) {
            return;
          }
          throw const _LocalizeToChildSignal();
        }
        effectiveProbe?.isActive = false;
        if (identical(asyncNode._activeProbe, effectiveProbe)) {
          asyncNode._activeProbe = null;
        }
        if (!asyncNode._disposed &&
            asyncNode._buildId == buildId &&
            identical(_nodes[key], asyncNode)) {
          _setDependencies(key, buildDeps);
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
      if (_hasAnyOverridesBetween(owner, this)) {
        final probe = _ProbeContext(
          ancestor: owner,
          descendant: this,
          originProvider: provider,
        );
        try {
          return owner._refreshLocal<T>(provider, probe: probe);
        } on _LocalizeToChildSignal {
          final localizedOwner = _ownerContainerFor(provider);
          final localKey = localizedOwner._canonicalKey(provider);
          if (localizedOwner._nodes.containsKey(localKey)) {
            return localizedOwner._refreshLocal<T>(provider);
          }
          return localizedOwner._readLocal<T>(provider);
        }
      }
      return owner.refresh<T>(provider);
    }
    return _refreshLocal<T>(provider);
  }

  T _refreshLocal<T>(Provider<T> provider, {_ProbeContext? probe}) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    final actualProvider = _lookupProviderOverride(key) ?? provider;
    if (actualProvider is! Provider) {
      _invalidateTyped(provider, canonicalKey: key, probe: probe);
      final n = _nodes[key]!;
      n.scheduleDisposeIfNeeded(this);
      return n.state as T;
    }
    final existing = _nodes[key];
    final node =
        (existing is _SyncNode && !existing._controller.isClosed
                ? existing
                : _ensureNode(provider, probe: probe))
            as _SyncNode<dynamic>;
    try {
      final value = _rebuildSync(key, actualProvider, node, probe: probe) as T;
      if (identical(_nodes[key], node)) {
        _futureReadPinCallbacks[key]?.call(
          isExternal: _internalBuildAccessDepth == 0,
        );
      }
      return value;
    } finally {
      if (identical(_nodes[key], node)) {
        node.scheduleDisposeIfNeeded(this);
      }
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
      if (_hasAnyOverridesBetween(owner, this)) {
        final probe = _ProbeContext(
          ancestor: owner,
          descendant: this,
          originProvider: provider,
        );
        try {
          return owner._refreshValueLocal<T>(
            provider,
            keepPrevious: keepPrevious,
            probe: probe,
          );
        } on _LocalizeToChildSignal {
          final localizedOwner = _ownerContainerFor(provider);
          final localKey = localizedOwner._canonicalKey(provider);
          if (localizedOwner._nodes.containsKey(localKey)) {
            return localizedOwner._refreshValueLocal<T>(
              provider,
              keepPrevious: keepPrevious,
            );
          }
          return localizedOwner.read<Future<T>>(provider.future);
        }
      }
      return owner.refreshValue<T>(provider, keepPrevious: keepPrevious);
    }
    return _refreshValueLocal<T>(provider, keepPrevious: keepPrevious);
  }

  Future<T> _refreshValueLocal<T>(
    AsyncProvider<T> provider, {
    required bool keepPrevious,
    _ProbeContext? probe,
  }) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    final actualProvider = _lookupProviderOverride(key) ?? provider;
    final rawNode = _ensureNode(provider, probe: probe);
    if (actualProvider is Provider) {
      final AsyncValue<T> nextAv;
      try {
        nextAv = _rebuildSync(
          key,
          actualProvider,
          rawNode as _SyncNode<dynamic>,
          probe: probe,
        ) as AsyncValue<T>;
      } finally {
        if (identical(_nodes[key], rawNode)) {
          rawNode.scheduleDisposeIfNeeded(this);
        }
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

    final prevProbe = node._activeProbe;
    var effectiveProbe = probe;
    var inheritedProbe = false;
    if (prevProbe != null && !identical(prevProbe, probe)) {
      if (prevProbe.isActive) {
        _rollbackProbeCache(prevProbe);
        prevProbe.closeProbeKeepLinks();
        prevProbe.isActive = false;
        if (effectiveProbe == null) {
          effectiveProbe = prevProbe.renewForRebuild();
          inheritedProbe = effectiveProbe != null;
        } else {
          for (final d in prevProbe._descendants) {
            effectiveProbe.absorbDescendant(d);
          }
        }
      }
    }

    node._cancelDisposeTimer();
    node._closeCommittedBuildKeepLinks();
    node._closeCrossWatchSubs();
    node.runDisposers();
    node._sub?.cancel();
    node._sub = null;
    node._activeProbe = effectiveProbe;

    if (keepPrevious && hasPrev) {
      node.state = ap.makeRefreshing(prev);
    } else {
      node.state = ap.makeLoading(hasPrev ? prev : null);
    }

    final buildDeps = _BuildDeps();
    final ref = _RefCore._(
      this,
      key,
      isBuild: true,
      buildDeps: buildDeps,
      probe: effectiveProbe,
    );
    final buildId = ++node._buildId;
    try {
      final res = (actualProvider as AsyncProvider<dynamic>)._buildWithCore(ref);
      if (effectiveProbe != null && effectiveProbe.localizedToChild) {
        if (res is Future) {
          unawaited(res.then((_) {}, onError: (_, _) {}));
        }
        throw const _LocalizeToChildSignal();
      }
      if (res is Future) {
        ref._asyncSuspended = true;
        if (effectiveProbe != null) {
          effectiveProbe.isAsyncInFlight = true;
        }
        if (!node._disposed &&
            !node._controller.isClosed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          _setDependencies(key, buildDeps.snapshot());
        }
        return res.then<T>(
          (value) {
            effectiveProbe?.isActive = false;
            if (identical(node._activeProbe, effectiveProbe)) {
              node._activeProbe = null;
            }
            if (effectiveProbe != null && effectiveProbe.localizedToChild) {
              if (!_isDisposed &&
                  !node._disposed &&
                  !node._controller.isClosed &&
                  node._buildId == buildId &&
                  identical(_nodes[key], node)) {
                ref._closeBuildKeepLinks();
                _rollbackProbeCache(effectiveProbe);
                _preserveProbeDependencies(key, buildDeps);
                if (inheritedProbe) {
                  _notifyChildMigrationCheck(key);
                  effectiveProbe.localizeLiveDescendants(this);
                  return _refreshValueLocal<T>(
                    provider,
                    keepPrevious: keepPrevious,
                  );
                }
                if (ref._hasNoExternalProbeRetainers(node)) {
                  _disposeUnretainedReverseDependentsOf(key);
                  _disposeNode(key, preserveRecordedOverrides: true);
                } else {
                  _invalidateTyped(
                    provider,
                    canonicalKey: key,
                    keepPrevious: keepPrevious,
                  );
                }
              }
              if (inheritedProbe) {
                return read<Future<T>>(provider.future);
              }
              if (!effectiveProbe.descendant._isDisposed) {
                return effectiveProbe.descendant.read<Future<T>>(
                  provider.future,
                );
              }
              return Future<T>.error(CancelledMutation('container disposed'));
            }
            if (!_isDisposed &&
                !node._disposed &&
                !node._controller.isClosed &&
                node._buildId == buildId &&
                identical(_nodes[key], node)) {
              _finalizeAsyncDependencies(key, buildDeps);
              node.state = ap.makeData(value);
              node.scheduleDisposeIfNeeded(this);
            }
            return value as T;
          },
          onError: (Object e, StackTrace st) {
            effectiveProbe?.isActive = false;
            if (identical(node._activeProbe, effectiveProbe)) {
              node._activeProbe = null;
            }
            if (effectiveProbe != null &&
                (e is _LocalizeToChildSignal ||
                    effectiveProbe.localizedToChild)) {
              ref._closeBuildKeepLinks();
              _rollbackProbeCache(effectiveProbe);
              _preserveProbeDependencies(key, buildDeps);
              if (inheritedProbe) {
                _notifyChildMigrationCheck(key);
                effectiveProbe.localizeLiveDescendants(this);
                return _refreshValueLocal<T>(
                  provider,
                  keepPrevious: keepPrevious,
                );
              }
              if (_hasNoExternalRetainers(key)) {
                _disposeUnretainedReverseDependentsOf(key);
                _disposeNode(key, preserveRecordedOverrides: true);
              } else {
                _invalidateTyped(
                  provider,
                  canonicalKey: key,
                  keepPrevious: keepPrevious,
                );
              }
              if (!effectiveProbe.descendant._isDisposed) {
                return effectiveProbe.descendant.read<Future<T>>(
                  provider.future,
                );
              }
              return Future<T>.error(
                CancelledMutation('container disposed'),
                st,
              );
            }
            if (!_isDisposed &&
                !node._disposed &&
                !node._controller.isClosed &&
                node._buildId == buildId &&
                identical(_nodes[key], node)) {
              _finalizeAsyncDependencies(key, buildDeps);
              node.state = hasPrev
                  ? ap.makeError(e, st, prev)
                  : ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
              node.scheduleDisposeIfNeeded(this);
            }
            return Future<T>.error(e, st);
          },
        );
      } else {
        effectiveProbe?.isActive = false;
        if (identical(node._activeProbe, effectiveProbe)) {
          node._activeProbe = null;
        }
        if (!_isDisposed &&
            !node._disposed &&
            !node._controller.isClosed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          _setDependencies(key, buildDeps);
          node.state = ap.makeData(res);
          node.scheduleDisposeIfNeeded(this);
        }
        return Future<T>.value(res as T);
      }
    } on _LocalizeToChildSignal {
      effectiveProbe?.isActive = false;
      if (identical(node._activeProbe, effectiveProbe)) {
        node._activeProbe = null;
      }
      for (final entry in buildDeps.crossWatchSubs) {
        entry.close();
      }
      ref._closeBuildKeepLinks();
      _rollbackProbeCache(effectiveProbe);
      _preserveProbeDependencies(key, buildDeps);
      node._closeCrossWatchSubs();
      node.runDisposers();
      node._sub?.cancel();
      node._sub = null;
      for (final depKey in buildDeps.deps) {
        _nodes[depKey]?.scheduleDisposeIfNeeded(this);
      }
      if (inheritedProbe) {
        _notifyChildMigrationCheck(key);
        effectiveProbe?.localizeLiveDescendants(this);
        return _refreshValueLocal<T>(provider, keepPrevious: keepPrevious);
      }
      if (_hasNoExternalRetainers(key)) {
        _disposeUnretainedReverseDependentsOf(key);
        _disposeNode(key, preserveRecordedOverrides: true);
      } else {
        _invalidateTyped(
          provider,
          canonicalKey: key,
          keepPrevious: keepPrevious,
        );
      }
      rethrow;
    } catch (e, st) {
      if (effectiveProbe != null && effectiveProbe.localizedToChild) {
        effectiveProbe.isActive = false;
        if (identical(node._activeProbe, effectiveProbe)) {
          node._activeProbe = null;
        }
        for (final entry in buildDeps.crossWatchSubs) {
          entry.close();
        }
        ref._closeBuildKeepLinks();
        _rollbackProbeCache(effectiveProbe);
        _preserveProbeDependencies(key, buildDeps);
        node._closeCrossWatchSubs();
        node.runDisposers();
        node._sub?.cancel();
        node._sub = null;
        for (final depKey in buildDeps.deps) {
          _nodes[depKey]?.scheduleDisposeIfNeeded(this);
        }
        if (inheritedProbe) {
          _notifyChildMigrationCheck(key);
          effectiveProbe.localizeLiveDescendants(this);
          return _refreshValueLocal<T>(provider, keepPrevious: keepPrevious);
        }
        if (_hasNoExternalRetainers(key)) {
          _disposeUnretainedReverseDependentsOf(key);
          _disposeNode(key, preserveRecordedOverrides: true);
        } else {
          _invalidateTyped(
            provider,
            canonicalKey: key,
            keepPrevious: keepPrevious,
          );
        }
        throw const _LocalizeToChildSignal();
      }
      effectiveProbe?.isActive = false;
      if (identical(node._activeProbe, effectiveProbe)) {
        node._activeProbe = null;
      }
      if (!_isDisposed &&
          !node._disposed &&
          !node._controller.isClosed &&
          node._buildId == buildId &&
          identical(_nodes[key], node)) {
        _setDependencies(key, buildDeps);
        node.state = hasPrev
            ? ap.makeError(e, st, prev)
            : ap.makeError(e, st);
        _notifyDidFail(actualProvider, e, st);
        node.scheduleDisposeIfNeeded(this);
      }
      return Future<T>.error(e, st);
    }
  }

  /// Executes a [Call] with its configured concurrency policy.
  Future<R> invoke<R, State>(Call<R, State> call) =>
      _invokeWithInvoker<R, State>(call, this);

  ProviderContainer _resolveCallOwner(Call<dynamic, dynamic> call) {
    var target = _ownerContainerFor(call.owner);
    final tok = call.token;
    if (tok != null) {
      if (!identical(tok.owner, call.owner)) {
        final tokOwner = _ownerContainerFor(tok.owner);
        if (_isStrictDescendantOf(target, tokOwner)) {
          target = tokOwner;
        }
      }
      ProviderContainer? cur = this;
      while (cur != null && !identical(cur, target)) {
        final mk = cur._mutationKey(tok);
        if (cur._mutations.containsKey(mk) ||
            cur._concStates.containsKey(mk) ||
            (cur._activeMutationRuns[mk] ?? 0) > 0) {
          target = cur;
          break;
        }
        cur = cur.parent;
      }
    }
    return target;
  }

  static Map<ProviderContainer, int> _captureLineageEpochs(
    ProviderContainer start,
  ) {
    final map = Map<ProviderContainer, int>.identity();
    ProviderContainer? cur = start;
    while (cur != null) {
      map[cur] = cur._epoch;
      cur = cur.parent;
    }
    return map;
  }

  static bool _hasDisposedContainerBetween(
    ProviderContainer ancestor,
    ProviderContainer descendant,
  ) {
    ProviderContainer? cur = descendant;
    while (cur != null) {
      if (cur._isDisposed) return true;
      if (identical(cur, ancestor)) return false;
      cur = cur.parent;
    }
    return ancestor._isDisposed;
  }

  static bool _isTargetSessionValid(
    ProviderContainer target,
    ProviderContainer invoker,
    Map<ProviderContainer, int>? lineageEpochs,
  ) {
    if (_hasDisposedContainerBetween(target, invoker)) return false;
    if (lineageEpochs == null) return true;
    final invExpected = lineageEpochs[invoker];
    if (invExpected != null && invoker._epoch != invExpected) {
      return false;
    }
    final targetExpected = lineageEpochs[target];
    if (targetExpected != null && target._epoch != targetExpected) {
      return false;
    }
    return true;
  }

  bool _hasScopeInHierarchy(Scope<dynamic> s) {
    ProviderContainer? cur = this;
    while (cur != null) {
      if (cur._scopes.containsKey(s)) return true;
      cur = cur.parent;
    }
    return false;
  }

  Future<R> _invokeWithInvoker<R, State>(
    Call<R, State> call,
    ProviderContainer invoker, {
    Map<ProviderContainer, int>? lineageEpochs,
  }) async {
    _checkNotDisposed();
    final capturedEpochs =
        lineageEpochs ??
        (!identical(invoker, this) ? _captureLineageEpochs(invoker) : null);
    final owner = _resolveCallOwner(call);
    if (!identical(owner, this)) {
      if (!_isTargetSessionValid(owner, invoker, capturedEpochs)) {
        throw CancelledMutation(
          _hasDisposedContainerBetween(owner, invoker)
              ? 'container disposed'
              : 'container reset',
        );
      }
      return owner._invokeWithInvoker<R, State>(
        call,
        invoker,
        lineageEpochs: capturedEpochs,
      );
    }
    final initialStateOwner = invoker._ownerContainerFor(call.owner);
    final crossInvoker =
        (!identical(invoker, this) || !identical(invoker, initialStateOwner))
        ? invoker
        : null;
    final activeLineage =
        crossInvoker != null
            ? (capturedEpochs ?? _captureLineageEpochs(crossInvoker))
            : null;
    final tok = call.token;
    // token を持たない run() は従来通り
    if (tok == null) {
      return _executeSimple<R, State>(
        call,
        invokingContainer: crossInvoker,
        lineageEpochs: activeLineage,
      );
    }

    final key = _mutationKey(tok);
    switch (call.concurrency) {
      case Concurrency.concurrent:
        return _executeSimple<R, State>(
          call,
          invokingContainer: crossInvoker,
          lineageEpochs: activeLineage,
        );
      case Concurrency.queue:
        return _enqueue<R, State>(
          key,
          call,
          invokingContainer: crossInvoker,
          lineageEpochs: activeLineage,
        );
      case Concurrency.restart:
        return _restart<R, State>(
          key,
          call,
          invokingContainer: crossInvoker,
          lineageEpochs: activeLineage,
        );
      case Concurrency.dropLatest:
        return _dropLatest<R, State>(
          key,
          call,
          invokingContainer: crossInvoker,
          lineageEpochs: activeLineage,
        );
    }
  }

  void _resetLiveMutationTokens(_MutationKey mutKey) {
    for (final entry in _providers.entries) {
      final p = entry.value;
      if (p is MutationToken<dynamic> && _mutationKey(p) == mutKey) {
        _nodes[entry.key]?.state = (p as dynamic).initialState();
      }
    }
  }

  void _clearMutationIfIdle(_MutationKey mutKey) {
    if ((_activeMutationRuns[mutKey] ?? 0) == 0) {
      _mutations.remove(mutKey);
      _resetLiveMutationTokens(mutKey);
    }
  }

  void _restoreOrClearMigratedMutation(
    _MutationKey mutKey,
    MutationState<dynamic>? myPending,
    bool hadPrev,
    MutationState<dynamic>? prevState,
  ) {
    if ((_activeMutationRuns[mutKey] ?? 0) != 0) return;
    final current = _mutations[mutKey];
    if (!identical(current, myPending) && current is! PendingMutationState) {
      return;
    }
    if (hadPrev && prevState != null && prevState is! PendingMutationState) {
      _mutations[mutKey] = prevState;
      for (final entry in _providers.entries) {
        final p = entry.value;
        if (p is MutationToken<dynamic> && _mutationKey(p) == mutKey) {
          _nodes[entry.key]?.state = prevState;
        }
      }
    } else {
      _clearMutationIfIdle(mutKey);
    }
  }

  // ---- concurrent: 即実行（破棄/リセット後は MutationState を汚染しない） ----
  Future<R> _executeSimple<R, State>(
    Call<R, State> call, {
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? lineageEpochs,
  }) async {
    var tokenOwner = this;
    final effectiveInvoker = invokingContainer ?? this;
    var stateOwner = effectiveInvoker._ownerContainerFor(call.owner);
    call.ensureOwner(stateOwner);
    final tok = call.token;
    var ownerKey = stateOwner._canonicalKey(call.owner);
    var initialNode = stateOwner._nodes[ownerKey];
    var preWriteSnapshot = initialNode?.state;
    var wroteStateOnCurrentOwner = false;
    var wroteStateAny = false;
    int? lastWrittenVersion;
    dynamic lastWrittenState;

    var keepLink = stateOwner._keepAlive(ownerKey);
    var tokenStartEpoch = tokenOwner._epoch;
    var mutKey = tok != null ? tokenOwner._mutationKey(tok) : null;
    var hadPrevMutationOnOwner =
        mutKey != null && tokenOwner._mutations.containsKey(mutKey);
    var prevMutationOnOwner =
        mutKey != null ? tokenOwner._mutations[mutKey] : null;
    if (mutKey != null) tokenOwner._incActiveMutation(mutKey);
    final pendingInstance = tok != null ? PendingMutationState<R>() : null;
    final core = _RefCore._(
      stateOwner,
      ownerKey,
      tokenContainer: tok != null ? tokenOwner : null,
      invokingContainer: invokingContainer,
      invokerLineageEpochs: lineageEpochs,
      onBeforeCallStateWrite: () {
        if (!wroteStateOnCurrentOwner) {
          preWriteSnapshot = stateOwner._nodes[ownerKey]?.state;
          wroteStateOnCurrentOwner = true;
        }
      },
      onAfterCallStateWrite: (val, ver) {
        wroteStateAny = true;
        lastWrittenState = val;
        lastWrittenVersion = ver;
      },
    );
    final ref = Ref<State>._(core);

    var migrating = false;
    late void Function() migrateCallOwner;
    final registeredPairs = <(ProviderContainer, ProviderKey)>[];
    void registerMigration() {
      if (invokingContainer == null) return;
      if (!identical(stateOwner, invokingContainer) &&
          _hasAnyOverridesBetween(stateOwner, invokingContainer)) {
        final k = stateOwner._canonicalKey(call.owner);
        stateOwner._childCallMigrationCallbacks
            .putIfAbsent(k, () => <void Function()>{})
            .add(migrateCallOwner);
        registeredPairs.add((stateOwner, k));
      }
      if (tok != null &&
          !identical(tokenOwner, invokingContainer) &&
          _hasAnyOverridesBetween(tokenOwner, invokingContainer)) {
        for (final p in <ProviderBase<dynamic>>[call.owner, tok.owner]) {
          final k = tokenOwner._canonicalKey(p);
          tokenOwner._childCallMigrationCallbacks
              .putIfAbsent(k, () => <void Function()>{})
              .add(migrateCallOwner);
          registeredPairs.add((tokenOwner, k));
        }
      }
    }

    void unregisterMigration() {
      for (final (target, k) in registeredPairs) {
        final cbs = target._childCallMigrationCallbacks[k];
        cbs?.remove(migrateCallOwner);
        if (cbs != null && cbs.isEmpty) {
          target._childCallMigrationCallbacks.remove(k);
        }
      }
      registeredPairs.clear();
    }

    void abortCrossMigration(Object cancelError) {
      unregisterMigration();
      if (wroteStateOnCurrentOwner &&
          initialNode != null &&
          !initialNode!._disposed &&
          identical(stateOwner._nodes[ownerKey], initialNode) &&
          initialNode!._version == lastWrittenVersion) {
        initialNode!.state = preWriteSnapshot;
        wroteStateOnCurrentOwner = false;
      }
      core._rollbackCallCacheOn(stateOwner);
      core._abortCrossCallEmitOn(stateOwner, ownerKey);
      core._closeCallKeepLinks();
      core._disposeCallScope();
      keepLink.close();
      if (mutKey != null) {
        tokenOwner._decActiveMutation(mutKey!, tokenStartEpoch);
        if (tok != null) {
          tokenOwner._restoreOrClearMigratedMutation(
            mutKey!,
            pendingInstance,
            hadPrevMutationOnOwner,
            prevMutationOnOwner,
          );
        }
        mutKey = null;
      }
      core._cancelCall(cancelError);
    }

    migrateCallOwner = () {
      if (migrating || core._callCancelled || invokingContainer == null) {
        return;
      }
      if (invokingContainer._isDisposed ||
          stateOwner._isDisposed ||
          _hasDisposedContainerBetween(stateOwner, invokingContainer) ||
          (tok != null &&
              (tokenOwner._isDisposed ||
                  _hasDisposedContainerBetween(tokenOwner, invokingContainer)))) {
        abortCrossMigration(CancelledMutation('container disposed'));
        return;
      }
      final expectedInvEpoch = lineageEpochs?[invokingContainer];
      if ((expectedInvEpoch != null &&
              invokingContainer._epoch != expectedInvEpoch) ||
          stateOwner._epoch != core._containerEpoch ||
          (tok != null && tokenOwner._epoch != core._tokenContainerEpoch)) {
        abortCrossMigration(CancelledMutation('container reset'));
        return;
      }
      if (!core._lifecycle.mounted || core.isCancelled || !core.mounted) {
        unregisterMigration();
        return;
      }
      final nextStateOwner = invokingContainer._ownerContainerFor(call.owner);
      final nextTokenOwner = invokingContainer._resolveCallOwner(call);
      final stateChanged = !identical(nextStateOwner, stateOwner);
      final tokenChanged = !identical(nextTokenOwner, tokenOwner);
      if (!stateChanged && !tokenChanged) return;
      if ((stateChanged &&
              !_isTargetSessionValid(
                nextStateOwner,
                invokingContainer,
                lineageEpochs,
              )) ||
          (tokenChanged &&
              !_isTargetSessionValid(
                nextTokenOwner,
                invokingContainer,
                lineageEpochs,
              ))) {
        abortCrossMigration(CancelledMutation('container reset'));
        return;
      }
      migrating = true;
      try {
        if (stateChanged) {
          call.ensureOwner(nextStateOwner);
        }
        unregisterMigration();

        if (stateChanged) {
          final oldStateOwner = stateOwner;
          final oldKey = ownerKey;
          final inheritedCallScopes = oldStateOwner._callScopeDependencies[oldKey];
          final inheritedCallDeps =
              oldStateOwner._callRecordedDependencies[oldKey];

          if (wroteStateOnCurrentOwner &&
              initialNode != null &&
              !initialNode!._disposed &&
              identical(oldStateOwner._nodes[oldKey], initialNode) &&
              initialNode!._version == lastWrittenVersion) {
            initialNode!.state = preWriteSnapshot;
          }
          keepLink.close();

          stateOwner = nextStateOwner;
          ownerKey = stateOwner._canonicalKey(call.owner);
          if (inheritedCallScopes != null && inheritedCallScopes.isNotEmpty) {
            stateOwner._callScopeDependencies
                .putIfAbsent(ownerKey, () => <Scope<dynamic>>{})
                .addAll(inheritedCallScopes);
          }
          if (inheritedCallDeps != null && inheritedCallDeps.isNotEmpty) {
            stateOwner._callRecordedDependencies
                .putIfAbsent(ownerKey, () => <ProviderKey>{})
                .addAll(inheritedCallDeps);
          }
          initialNode = stateOwner._nodes[ownerKey];
          preWriteSnapshot = initialNode?.state;
          wroteStateOnCurrentOwner = false;
          lastWrittenVersion = null;
          keepLink = stateOwner._keepAlive(ownerKey);
        }

        if (tokenChanged) {
          final oldTokenOwner = tokenOwner;
          if (mutKey != null) {
            oldTokenOwner._decActiveMutation(mutKey!, tokenStartEpoch);
            if (tok != null) {
              oldTokenOwner._restoreOrClearMigratedMutation(
                mutKey!,
                pendingInstance,
                hadPrevMutationOnOwner,
                prevMutationOnOwner,
              );
            }
          }
          tokenOwner = nextTokenOwner;
          tokenStartEpoch = tokenOwner._epoch;
          mutKey = tok != null ? tokenOwner._mutationKey(tok) : null;
          hadPrevMutationOnOwner =
              mutKey != null && tokenOwner._mutations.containsKey(mutKey!);
          prevMutationOnOwner =
              mutKey != null ? tokenOwner._mutations[mutKey!] : null;
          if (mutKey != null) tokenOwner._incActiveMutation(mutKey!);
        }

        if (stateChanged) {
          core._migrateToContainer(
            stateOwner,
            ownerKey,
            nextTokenContainer: tok != null ? tokenOwner : null,
          );
          if (wroteStateAny && initialNode != null && !initialNode!._disposed) {
            wroteStateOnCurrentOwner = true;
            initialNode!.state = lastWrittenState;
            lastWrittenVersion = initialNode!._version;
          }
        } else if (tokenChanged) {
          core._updateTokenContainer(tok != null ? tokenOwner : null);
        }

        if (tokenChanged && tok != null && pendingInstance != null) {
          tokenOwner._setMutation<R>(tok, pendingInstance);
        }
        registerMigration();
      } finally {
        migrating = false;
      }
    };

    core._onCallContainerNeedsMigration = migrateCallOwner;
    registerMigration();
    final invokerCleanups = <(ProviderContainer, void Function())>[];
    if (invokingContainer != null && !invokingContainer._isDisposed) {
      ProviderContainer? anc = invokingContainer;
      while (anc != null) {
        final capturedAnc = anc;
        late void Function() cb;
        cb = () {
          if (identical(capturedAnc, invokingContainer)) {
            final expectedInvEpoch = lineageEpochs?[invokingContainer];
            final invInvalid =
                invokingContainer._isDisposed ||
                (expectedInvEpoch != null &&
                    invokingContainer._epoch != expectedInvEpoch);
            if (!invInvalid) {
              if (!core._callCancelled) {
                invokingContainer._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (identical(capturedAnc, stateOwner)) {
            final stateInvalid =
                stateOwner._isDisposed ||
                stateOwner._epoch != core._containerEpoch;
            if (!stateInvalid) {
              if (!core._callCancelled) {
                stateOwner._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (tok != null && identical(capturedAnc, tokenOwner)) {
            final tokInvalid =
                tokenOwner._isDisposed ||
                tokenOwner._epoch != core._tokenContainerEpoch;
            if (!tokInvalid) {
              if (!core._callCancelled) {
                tokenOwner._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (!capturedAnc._isDisposed) {
            if (!core._callCancelled) {
              capturedAnc._resetCleanups.add(cb);
            }
            return;
          }
          if (_hasDisposedContainerBetween(stateOwner, invokingContainer) ||
              (tok != null &&
                  _hasDisposedContainerBetween(tokenOwner, invokingContainer))) {
            migrateCallOwner();
          }
        };
        invokerCleanups.add((capturedAnc, cb));
        capturedAnc._resetCleanups.add(cb);
        final stillBelowState = _isStrictDescendantOf(stateOwner, anc);
        final stillBelowToken =
            tok != null && _isStrictDescendantOf(tokenOwner, anc);
        if (!stillBelowState && !stillBelowToken) {
          break;
        }
        anc = anc.parent;
      }
    }

    if (tok != null && pendingInstance != null) {
      tokenOwner._setMutation<R>(tok, pendingInstance);
    }

    try {
      final result = await call.body(ref);
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (core._callCancelled) {
        throw core._callCancelError ??
            CancelledMutation('mutation cancelled');
      }
      if (tok != null &&
          !tokenOwner._isDisposed &&
          tokenOwner._epoch == core._tokenContainerEpoch) {
        tokenOwner._setMutation<R>(tok, SuccessMutationState<R>(result));
      }
      return result;
    } catch (e, st) {
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (e is CancelledMutation || e is DroppedMutation) {
        return Future<R>.error(e, st);
      }
      if (core._callCancelled) {
        final cancelErr =
            core._callCancelError ??
            CancelledMutation('mutation cancelled');
        return Future<R>.error(cancelErr, st);
      }
      if (tok != null &&
          !tokenOwner._isDisposed &&
          tokenOwner._epoch == core._tokenContainerEpoch) {
        tokenOwner._setMutation<R>(tok, ErrorMutationState<R>(e, st));
      }
      rethrow;
    } finally {
      for (final (ancContainer, cb) in invokerCleanups) {
        ancContainer._resetCleanups.remove(cb);
      }
      unregisterMigration();
      if (core._callCancelled) {
        core._closeCallKeepLinks();
      }
      core._disposeCallScope();
      keepLink.close();
      if (mutKey != null) {
        tokenOwner._decActiveMutation(mutKey!, tokenStartEpoch);
      }
    }
  }

  // ---- queue: FIFOで直列実行 ----
  Future<R> _enqueue<R, State>(
    _MutationKey key,
    Call<R, State> call, {
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? lineageEpochs,
  }) {
    if (invokingContainer != null && invokingContainer._isDisposed) {
      return Future<R>.error(CancelledMutation('container disposed'));
    }
    final state = _stateFor(key);
    final completer = Completer<R>();
    final startEpoch = _epoch;
    _incActiveMutation(key);
    final queued = _QueuedCall<R, State>(
      this,
      key,
      call,
      completer,
      startEpoch,
      invokingContainer: invokingContainer,
      lineageEpochs: lineageEpochs,
    );
    state.queue.add(queued);
    queued.attachInvokerCleanup();
    _startNextIfIdle(key);
    return completer.future;
  }

  void _startNextIfIdle(_MutationKey key) {
    if (_isDisposed) return;
    final state = _stateFor(key);
    if (state.active != null) return;
    while (state.queue.isNotEmpty) {
      final _QueuedOp item = state.queue.removeAt(0);
      final targetOwner = item.resolveTargetOwner(this);
      if (!identical(targetOwner, this)) {
        item.forwardTo(this, key, targetOwner);
        _clearMutationIfIdle(key);
        continue;
      }

      final runId = ++_nextMutationRunId;
      state.active = _Active(runId);

      item.run(this, key, runId).whenComplete(() {
        if (identical(_concStates[key], state) &&
            state.active?.runId == runId) {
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
      return;
    }
    if (identical(_concStates[key], state) &&
        state.active == null &&
        (_activeMutationRuns[key] ?? 0) == 0) {
      _concStates.remove(key);
    }
  }

  // ---- restart: 既存実行をキャンセル扱い、新しいものだけ実行 ----
  Future<R> _restart<R, State>(
    _MutationKey key,
    Call<R, State> call, {
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? lineageEpochs,
  }) {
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
    var migratedOut = false;

    return _executeTracked<R, State>(
      key,
      runId,
      call,
      invokingContainer: invokingContainer,
      lineageEpochs: lineageEpochs,
      onMigratedFromInitial: () {
        if (!migratedOut) {
          migratedOut = true;
          if (identical(_concStates[key], state) &&
              state.active?.runId == runId) {
            state.active = null;
          }
          _decActiveMutation(key, startEpoch);
        }
      },
    ).whenComplete(() {
      if (!migratedOut) {
        if (identical(_concStates[key], state) &&
            state.active?.runId == runId) {
          state.active = null;
        }
        _decActiveMutation(key, startEpoch);
      }
    });
  }

  // ---- dropLatest: 実行中なら捨てる ----
  Future<R> _dropLatest<R, State>(
    _MutationKey key,
    Call<R, State> call, {
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? lineageEpochs,
  }) {
    final state = _stateFor(key);
    if (state.active != null) {
      return Future<R>.error(DroppedMutation('dropLatest: busy'));
    }
    final runId = ++_nextMutationRunId;
    state.active = _Active(runId);
    final startEpoch = _epoch;
    _incActiveMutation(key);
    var migratedOut = false;

    return _executeTracked<R, State>(
      key,
      runId,
      call,
      invokingContainer: invokingContainer,
      lineageEpochs: lineageEpochs,
      onMigratedFromInitial: () {
        if (!migratedOut) {
          migratedOut = true;
          if (identical(_concStates[key], state) &&
              state.active?.runId == runId) {
            state.active = null;
          }
          _decActiveMutation(key, startEpoch);
        }
      },
    ).whenComplete(() {
      if (!migratedOut) {
        if (identical(_concStates[key], state) &&
            state.active?.runId == runId) {
          state.active = null;
        }
        _decActiveMutation(key, startEpoch);
      }
    });
  }

  /// Executes a tracked call and updates state only for the current run id.
  Future<R> _executeTracked<R, State>(
    _MutationKey key,
    int runId,
    Call<R, State> call, {
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? lineageEpochs,
    void Function()? onMigratedFromInitial,
  }) async {
    var tokenOwner = this;
    final effectiveInvoker = invokingContainer ?? this;
    var stateOwner = effectiveInvoker._ownerContainerFor(call.owner);
    var activeMutKey = key;
    var activeRunId = runId;
    var activeStartEpoch = tokenOwner._epoch;
    var migratedFromInitial = false;
    var migratedHasSlot = false;

    call.ensureOwner(stateOwner);
    final tok = call.token!;
    var ownerKey = stateOwner._canonicalKey(call.owner);
    var initialNode = stateOwner._nodes[ownerKey];
    var preWriteSnapshot = initialNode?.state;
    var wroteStateOnCurrentOwner = false;
    var wroteStateAny = false;
    int? lastWrittenVersion;
    dynamic lastWrittenState;
    _MigrationTurnOp? pendingTurnOp;
    _MigrationTurnOp? activeTurnOp;
    Future<void>? pendingTurnFuture;
    Completer<void>? activeTurnFinished;
    final pendingInstance = PendingMutationState<R>();
    var hadPrevMutationOnOwner = tokenOwner._mutations.containsKey(
      activeMutKey,
    );
    var prevMutationOnOwner = tokenOwner._mutations[activeMutKey];

    var keepLink = stateOwner._keepAlive(ownerKey);
    final core = _RefCore._(
      stateOwner,
      ownerKey,
      tokenContainer: tokenOwner,
      mutationKey: activeMutKey,
      runId: activeRunId,
      invokingContainer: invokingContainer,
      invokerLineageEpochs: lineageEpochs,
      onBeforeCallStateWrite: () {
        if (!wroteStateOnCurrentOwner) {
          preWriteSnapshot = stateOwner._nodes[ownerKey]?.state;
          wroteStateOnCurrentOwner = true;
        }
      },
      onAfterCallStateWrite: (val, ver) {
        wroteStateAny = true;
        lastWrittenState = val;
        lastWrittenVersion = ver;
      },
    );
    final ref = Ref<State>._(core);

    var migrating = false;
    late void Function() migrateCallOwner;
    final registeredPairs = <(ProviderContainer, ProviderKey)>[];
    void registerMigration() {
      if (invokingContainer == null) return;
      if (!identical(stateOwner, invokingContainer) &&
          _hasAnyOverridesBetween(stateOwner, invokingContainer)) {
        final k = stateOwner._canonicalKey(call.owner);
        stateOwner._childCallMigrationCallbacks
            .putIfAbsent(k, () => <void Function()>{})
            .add(migrateCallOwner);
        registeredPairs.add((stateOwner, k));
      }
      if (!identical(tokenOwner, invokingContainer) &&
          _hasAnyOverridesBetween(tokenOwner, invokingContainer)) {
        for (final p in <ProviderBase<dynamic>>[call.owner, tok.owner]) {
          final k = tokenOwner._canonicalKey(p);
          tokenOwner._childCallMigrationCallbacks
              .putIfAbsent(k, () => <void Function()>{})
              .add(migrateCallOwner);
          registeredPairs.add((tokenOwner, k));
        }
      }
    }

    void unregisterMigration() {
      for (final (target, k) in registeredPairs) {
        final cbs = target._childCallMigrationCallbacks[k];
        cbs?.remove(migrateCallOwner);
        if (cbs != null && cbs.isEmpty) {
          target._childCallMigrationCallbacks.remove(k);
        }
      }
      registeredPairs.clear();
    }

    void releaseCurrentSlotOn(
      ProviderContainer oldOwner,
      _MutationKey oldMutKey,
      int oldRunId,
      int oldEpoch,
    ) {
      final oldState = oldOwner._concStates[oldMutKey];
      pendingTurnFuture = null;
      if (pendingTurnOp != null) {
        oldState?.queue.remove(pendingTurnOp);
        pendingTurnOp!.release(oldOwner, oldMutKey);
        pendingTurnOp = null;
      }
      if (activeTurnOp != null) {
        if (oldState != null && oldState.active?.runId == oldRunId) {
          oldState.active = null;
        }
        activeTurnOp!.release(oldOwner, oldMutKey);
        activeTurnOp = null;
      }
      if (activeTurnFinished != null) {
        if (!activeTurnFinished!.isCompleted) {
          activeTurnFinished!.complete();
        }
        activeTurnFinished = null;
      }
      if (!migratedFromInitial) {
        migratedFromInitial = true;
        onMigratedFromInitial?.call();
      } else if (migratedHasSlot) {
        migratedHasSlot = false;
        if (oldState != null && oldState.active?.runId == oldRunId) {
          oldState.active = null;
        }
        oldOwner._decActiveMutation(oldMutKey, oldEpoch);
      }
      oldOwner._restoreOrClearMigratedMutation(
        oldMutKey,
        pendingInstance,
        hadPrevMutationOnOwner,
        prevMutationOnOwner,
      );
    }

    void abortTrackedCrossMigration(
      Object cancelError, {
      bool forwardOldQueue = false,
    }) {
      unregisterMigration();
      if (wroteStateOnCurrentOwner &&
          initialNode != null &&
          !initialNode!._disposed &&
          identical(stateOwner._nodes[ownerKey], initialNode) &&
          initialNode!._version == lastWrittenVersion) {
        initialNode!.state = preWriteSnapshot;
        wroteStateOnCurrentOwner = false;
      }
      core._rollbackCallCacheOn(stateOwner);
      core._abortCrossCallEmitOn(stateOwner, ownerKey);
      core._closeCallKeepLinks();
      core._disposeCallScope();
      keepLink.close();
      final oldTokenOwner = tokenOwner;
      final oldMutKey = activeMutKey;
      final oldHadPrev = hadPrevMutationOnOwner;
      final oldPrev = prevMutationOnOwner;
      final oldState = oldTokenOwner._concStates[oldMutKey];
      releaseCurrentSlotOn(
        oldTokenOwner,
        oldMutKey,
        activeRunId,
        activeStartEpoch,
      );
      if (forwardOldQueue && oldState != null && oldState.queue.isNotEmpty) {
        final remaining = <_QueuedOp>[];
        for (final q in oldState.queue) {
          final qTarget = q.resolveTargetOwner(oldTokenOwner);
          if (!identical(qTarget, oldTokenOwner)) {
            q.forwardTo(oldTokenOwner, oldMutKey, qTarget);
          } else {
            remaining.add(q);
          }
        }
        oldState.queue
          ..clear()
          ..addAll(remaining);
        oldTokenOwner._restoreOrClearMigratedMutation(
          oldMutKey,
          pendingInstance,
          oldHadPrev,
          oldPrev,
        );
      }
      final remState = oldTokenOwner._concStates[oldMutKey];
      if (!oldTokenOwner._isDisposed && remState != null) {
        if (remState.queue.isNotEmpty) {
          oldTokenOwner._startNextIfIdle(oldMutKey);
        } else if (remState.active == null &&
            (oldTokenOwner._activeMutationRuns[oldMutKey] ?? 0) == 0) {
          oldTokenOwner._concStates.remove(oldMutKey);
        }
      }
      if (!oldTokenOwner._isDisposed) {
        oldTokenOwner._restoreOrClearMigratedMutation(
          oldMutKey,
          pendingInstance,
          oldHadPrev,
          oldPrev,
        );
      }
      core._cancelCall(cancelError);
    }

    migrateCallOwner = () {
      if (migrating || core._callCancelled || invokingContainer == null) {
        return;
      }
      if (invokingContainer._isDisposed ||
          stateOwner._isDisposed ||
          tokenOwner._isDisposed ||
          _hasDisposedContainerBetween(stateOwner, invokingContainer) ||
          _hasDisposedContainerBetween(tokenOwner, invokingContainer)) {
        abortTrackedCrossMigration(CancelledMutation('container disposed'));
        return;
      }
      final expectedInvEpoch = lineageEpochs?[invokingContainer];
      if ((expectedInvEpoch != null &&
              invokingContainer._epoch != expectedInvEpoch) ||
          stateOwner._epoch != core._containerEpoch ||
          tokenOwner._epoch != core._tokenContainerEpoch) {
        abortTrackedCrossMigration(CancelledMutation('container reset'));
        return;
      }
      if (!core._lifecycle.mounted || core.isCancelled || !core.mounted) {
        unregisterMigration();
        return;
      }
      final nextStateOwner = invokingContainer._ownerContainerFor(call.owner);
      final nextTokenOwner = invokingContainer._resolveCallOwner(call);
      final stateChanged = !identical(nextStateOwner, stateOwner);
      final tokenChanged = !identical(nextTokenOwner, tokenOwner);
      if (!stateChanged && !tokenChanged) return;
      if ((stateChanged &&
              !_isTargetSessionValid(
                nextStateOwner,
                invokingContainer,
                lineageEpochs,
              )) ||
          (tokenChanged &&
              !_isTargetSessionValid(
                nextTokenOwner,
                invokingContainer,
                lineageEpochs,
              ))) {
        abortTrackedCrossMigration(CancelledMutation('container reset'));
        return;
      }
      if (tokenChanged && call.concurrency == Concurrency.dropLatest) {
        final nextMutKey = nextTokenOwner._mutationKey(tok);
        final nextConcState = nextTokenOwner._concStates[nextMutKey];
        if (nextConcState != null && nextConcState.active != null) {
          abortTrackedCrossMigration(
            DroppedMutation('dropLatest: busy'),
            forwardOldQueue: true,
          );
          return;
        }
      }
      migrating = true;
      try {
        if (stateChanged) {
          call.ensureOwner(nextStateOwner);
        }
        unregisterMigration();

        if (stateChanged) {
          final oldStateOwner = stateOwner;
          final oldKey = ownerKey;
          final inheritedCallScopes = oldStateOwner._callScopeDependencies[oldKey];
          final inheritedCallDeps =
              oldStateOwner._callRecordedDependencies[oldKey];

          if (wroteStateOnCurrentOwner &&
              initialNode != null &&
              !initialNode!._disposed &&
              identical(oldStateOwner._nodes[oldKey], initialNode) &&
              initialNode!._version == lastWrittenVersion) {
            initialNode!.state = preWriteSnapshot;
          }
          keepLink.close();

          stateOwner = nextStateOwner;
          ownerKey = stateOwner._canonicalKey(call.owner);
          if (inheritedCallScopes != null && inheritedCallScopes.isNotEmpty) {
            stateOwner._callScopeDependencies
                .putIfAbsent(ownerKey, () => <Scope<dynamic>>{})
                .addAll(inheritedCallScopes);
          }
          if (inheritedCallDeps != null && inheritedCallDeps.isNotEmpty) {
            stateOwner._callRecordedDependencies
                .putIfAbsent(ownerKey, () => <ProviderKey>{})
                .addAll(inheritedCallDeps);
          }
          initialNode = stateOwner._nodes[ownerKey];
          preWriteSnapshot = initialNode?.state;
          wroteStateOnCurrentOwner = false;
          lastWrittenVersion = null;
          keepLink = stateOwner._keepAlive(ownerKey);
        }

        ProviderContainer? oldTokenOwner;
        _MutationKey? oldMutKey;
        bool oldHadPrevMutation = false;
        MutationState<dynamic>? oldPrevMutation;
        _TokenConcurrencyState? oldState;
        var acquiredImmediateSlot = false;

        if (tokenChanged) {
          oldTokenOwner = tokenOwner;
          oldMutKey = activeMutKey;
          final oldRunId = activeRunId;
          final oldEpoch = activeStartEpoch;
          oldHadPrevMutation = hadPrevMutationOnOwner;
          oldPrevMutation = prevMutationOnOwner;
          oldState = oldTokenOwner._concStates[oldMutKey];

          releaseCurrentSlotOn(oldTokenOwner, oldMutKey, oldRunId, oldEpoch);

          tokenOwner = nextTokenOwner;
          activeMutKey = tokenOwner._mutationKey(tok);
          activeStartEpoch = tokenOwner._epoch;
          hadPrevMutationOnOwner = tokenOwner._mutations.containsKey(
            activeMutKey,
          );
          prevMutationOnOwner = tokenOwner._mutations[activeMutKey];

          final nextState = tokenOwner._stateFor(activeMutKey);
          if (call.concurrency == Concurrency.restart) {
            nextState.active = null;
            if (nextState.queue.isNotEmpty) {
              for (final q in nextState.queue) {
                q.drop(
                  tokenOwner,
                  activeMutKey,
                  DroppedMutation('restart: queue cleared'),
                );
              }
              nextState.queue.clear();
            }
            activeRunId = ++tokenOwner._nextMutationRunId;
            nextState.active = _Active(activeRunId);
            tokenOwner._incActiveMutation(activeMutKey);
            migratedHasSlot = true;
            acquiredImmediateSlot = true;
          } else if (call.concurrency == Concurrency.dropLatest &&
              nextState.active != null) {
            migratedHasSlot = false;
            core._cancelCall(DroppedMutation('dropLatest: busy'));
          } else if (call.concurrency == Concurrency.queue &&
              nextState.active != null) {
            migratedHasSlot = false;
            final turnGranted = Completer<void>();
            final turnDone = Completer<void>();
            activeTurnFinished = turnDone;
            tokenOwner._incActiveMutation(activeMutKey);
            late final _MigrationTurnOp op;
            op = _MigrationTurnOp(
              startEpoch: activeStartEpoch,
              turnFinished: turnDone,
              onGranted: (assignedRunId) {
                pendingTurnOp = null;
                activeTurnOp = op;
                activeRunId = assignedRunId;
                core._runId = assignedRunId;
                core._awaitingQueueTurn = false;
                hadPrevMutationOnOwner = tokenOwner._mutations.containsKey(
                  activeMutKey,
                );
                prevMutationOnOwner = tokenOwner._mutations[activeMutKey];
                tokenOwner._setMutation<R>(tok, pendingInstance);
                if (!turnGranted.isCompleted) turnGranted.complete();
              },
              onDropped: (err) {
                pendingTurnOp = null;
                activeTurnOp = null;
                core._cancelCall(err);
                if (!turnGranted.isCompleted) turnGranted.complete();
              },
            );
            pendingTurnOp = op;
            pendingTurnFuture = turnGranted.future;
            nextState.queue.add(op);
            activeRunId = ++tokenOwner._nextMutationRunId;
          } else {
            activeRunId = ++tokenOwner._nextMutationRunId;
            nextState.active = _Active(activeRunId);
            tokenOwner._incActiveMutation(activeMutKey);
            migratedHasSlot = true;
            acquiredImmediateSlot = true;
          }
        }

        if (stateChanged) {
          core._migrateToContainer(
            stateOwner,
            ownerKey,
            nextTokenContainer: tokenOwner,
            nextMutationKey: activeMutKey,
            nextRunId: activeRunId,
            awaitingQueueTurn: pendingTurnFuture != null,
          );
        } else if (tokenChanged) {
          core._updateTokenContainer(
            tokenOwner,
            nextMutationKey: activeMutKey,
            nextRunId: activeRunId,
            awaitingQueueTurn: pendingTurnFuture != null,
          );
        }

        if (!core._callCancelled) {
          if (stateChanged &&
              wroteStateAny &&
              initialNode != null &&
              !initialNode!._disposed) {
            wroteStateOnCurrentOwner = true;
            initialNode!.state = lastWrittenState;
            lastWrittenVersion = initialNode!._version;
          }
          if (tokenChanged && acquiredImmediateSlot) {
            tokenOwner._setMutation<R>(tok, pendingInstance);
          }
          registerMigration();
        }

        if (tokenChanged &&
            oldTokenOwner != null &&
            oldMutKey != null &&
            oldState != null &&
            oldState.queue.isNotEmpty) {
          final remaining = <_QueuedOp>[];
          for (final q in oldState.queue) {
            final qTarget = q.resolveTargetOwner(oldTokenOwner);
            if (!identical(qTarget, oldTokenOwner)) {
              q.forwardTo(oldTokenOwner, oldMutKey, qTarget);
            } else {
              remaining.add(q);
            }
          }
          oldState.queue
            ..clear()
            ..addAll(remaining);
          oldTokenOwner._restoreOrClearMigratedMutation(
            oldMutKey,
            pendingInstance,
            oldHadPrevMutation,
            oldPrevMutation,
          );
        }
        if (tokenChanged &&
            oldTokenOwner != null &&
            oldMutKey != null &&
            oldState != null &&
            !oldTokenOwner._isDisposed) {
          if (oldState.queue.isNotEmpty) {
            oldTokenOwner._startNextIfIdle(oldMutKey);
          } else if (identical(oldTokenOwner._concStates[oldMutKey], oldState) &&
              oldState.active == null &&
              (oldTokenOwner._activeMutationRuns[oldMutKey] ?? 0) == 0) {
            oldTokenOwner._concStates.remove(oldMutKey);
          }
        }
      } finally {
        migrating = false;
      }
    };

    core._onCallContainerNeedsMigration = migrateCallOwner;
    registerMigration();
    final invokerCleanups = <(ProviderContainer, void Function())>[];
    if (invokingContainer != null && !invokingContainer._isDisposed) {
      ProviderContainer? anc = invokingContainer;
      while (anc != null) {
        final capturedAnc = anc;
        late void Function() cb;
        cb = () {
          if (identical(capturedAnc, invokingContainer)) {
            final expectedInvEpoch = lineageEpochs?[invokingContainer];
            final invInvalid =
                invokingContainer._isDisposed ||
                (expectedInvEpoch != null &&
                    invokingContainer._epoch != expectedInvEpoch);
            if (!invInvalid) {
              if (!core._callCancelled) {
                invokingContainer._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (identical(capturedAnc, stateOwner)) {
            final stateInvalid =
                stateOwner._isDisposed ||
                stateOwner._epoch != core._containerEpoch;
            if (!stateInvalid) {
              if (!core._callCancelled) {
                stateOwner._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (identical(capturedAnc, tokenOwner)) {
            final tokInvalid =
                tokenOwner._isDisposed ||
                tokenOwner._epoch != core._tokenContainerEpoch;
            if (!tokInvalid) {
              if (!core._callCancelled) {
                tokenOwner._resetCleanups.add(cb);
              }
              return;
            }
            migrateCallOwner();
            return;
          }
          if (!capturedAnc._isDisposed) {
            if (!core._callCancelled) {
              capturedAnc._resetCleanups.add(cb);
            }
            return;
          }
          if (_hasDisposedContainerBetween(stateOwner, invokingContainer) ||
              _hasDisposedContainerBetween(tokenOwner, invokingContainer)) {
            migrateCallOwner();
          }
        };
        invokerCleanups.add((capturedAnc, cb));
        capturedAnc._resetCleanups.add(cb);
        final stillBelowState = _isStrictDescendantOf(stateOwner, anc);
        final stillBelowToken = _isStrictDescendantOf(tokenOwner, anc);
        if (!stillBelowState && !stillBelowToken) {
          break;
        }
        anc = anc.parent;
      }
    }

    // 開始 -> Pending
    tokenOwner._setMutation<R>(tok, pendingInstance);

    try {
      final result = await call.body(ref);
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (pendingTurnFuture != null) {
        await pendingTurnFuture;
        pendingTurnFuture = null;
        core._awaitingQueueTurn = false;
      }
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (core._callCancelled) {
        throw core._callCancelError ??
            CancelledMutation('runId changed during execution');
      }

      if (!tokenOwner._isDisposed &&
          tokenOwner._epoch == core._tokenContainerEpoch &&
          tokenOwner._isRunCurrent(activeMutKey, activeRunId)) {
        tokenOwner._setMutation<R>(tok, SuccessMutationState<R>(result));
      } else {
        throw CancelledMutation('runId changed during execution');
      }
      return result;
    } catch (e, st) {
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (pendingTurnFuture != null) {
        await pendingTurnFuture;
        pendingTurnFuture = null;
        core._awaitingQueueTurn = false;
      }
      if (core._isCrossCallInvalidated) {
        migrateCallOwner();
      }
      if (e is CancelledMutation || e is DroppedMutation) {
        return Future<R>.error(e, st);
      }
      if (core._callCancelled) {
        final cancelErr =
            core._callCancelError ??
            CancelledMutation('runId changed during execution');
        return Future<R>.error(cancelErr, st);
      }
      if (!tokenOwner._isDisposed &&
          tokenOwner._epoch == core._tokenContainerEpoch &&
          tokenOwner._isRunCurrent(activeMutKey, activeRunId)) {
        tokenOwner._setMutation<R>(tok, ErrorMutationState<R>(e, st));
      }
      return Future<R>.error(e, st);
    } finally {
      for (final (ancContainer, cb) in invokerCleanups) {
        ancContainer._resetCleanups.remove(cb);
      }
      unregisterMigration();
      if (core._callCancelled) {
        core._closeCallKeepLinks();
      }
      core._disposeCallScope();
      keepLink.close();
      if (pendingTurnOp != null) {
        tokenOwner._concStates[activeMutKey]?.queue.remove(pendingTurnOp);
        pendingTurnOp!.release(tokenOwner, activeMutKey);
        pendingTurnOp = null;
      }
      if (activeTurnOp != null) {
        final st = tokenOwner._concStates[activeMutKey];
        if (st != null && st.active?.runId == activeRunId) {
          st.active = null;
        }
        activeTurnOp!.release(tokenOwner, activeMutKey);
        activeTurnOp = null;
        if (!tokenOwner._isDisposed && st != null && st.queue.isNotEmpty) {
          tokenOwner._startNextIfIdle(activeMutKey);
        }
      }
      if (activeTurnFinished != null) {
        if (!activeTurnFinished!.isCompleted) {
          activeTurnFinished!.complete();
        }
        activeTurnFinished = null;
      }
      if (migratedHasSlot) {
        migratedHasSlot = false;
        final st = tokenOwner._concStates[activeMutKey];
        if (st != null && st.active?.runId == activeRunId) {
          st.active = null;
        }
        tokenOwner._decActiveMutation(activeMutKey, activeStartEpoch);
        if (!tokenOwner._isDisposed && st != null && st.queue.isNotEmpty) {
          tokenOwner._startNextIfIdle(activeMutKey);
        }
      }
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
    _callRecordedDependencies.clear();
    _callScopeDependencies.clear();

    // Release keepAlive pins and any pending build buffers from the previous session.
    _pendingKeepAlives.clear();
    _pendingDisposers.clear();
    _futureReadPinCallbacks.clear();
    _futureOriginStamps.clear();
    for (final lifecycles in _pendingRefLifecycles.values) {
      for (final lc in lifecycles) {
        lc.mounted = false;
      }
    }
    _pendingRefLifecycles.clear();
    for (final node in _nodes.values) {
      node._keeps = 0;
      node._buildKeeps = 0;
      node._committedBuildKeepLinks.clear();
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

    Object? firstError;
    StackTrace? firstStack;
    final reportedErrors = Set<Object>.identity();
    final failedErrors = <ProviderKey, (Object, StackTrace)>{};
    final resetPending = Set<ProviderKey>.of(orderedExternal);
    _activeResetPending = resetPending;
    _failedResetErrors = failedErrors;
    _onResetError = (e, st) {
      if (!reportedErrors.add(e)) return;
      if (firstError == null) {
        firstError = e;
        firstStack = st;
      } else {
        Zone.current.handleUncaughtError(e, st);
      }
    };
    try {
      for (final key in orderedExternal) {
        if (!resetPending.remove(key)) continue;
        _resetSingleExternalKey(key, rethrowOnError: false);
      }
    } finally {
      _activeResetPending = null;
      _failedResetErrors = null;
      _onResetError = null;
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
  }

  void _resetSingleExternalKey(
    ProviderKey key, {
    required bool rethrowOnError,
  }) {
    final provider = _providers[key];
    final node = _nodes[key];
    if (provider == null || node == null) return;
    if (provider is MutationToken<dynamic>) {
      final idle = (provider as dynamic).initialState();
      node.state = idle;
    } else {
      try {
        _invalidateByKey(
          key,
          keepPrevious: false,
          discardPrevious: true,
        );
      } catch (e, st) {
        node._needsPostResetRecovery = true;
        _failedResetErrors?[key] = (e, st);
        final handler = _onResetError;
        if (handler != null) {
          handler(e, st);
        }
        if (rethrowOnError || handler == null) rethrow;
      }
    }
  }

  /// Disposes the container and all owned provider nodes.
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _epoch++;

    final cleanups = List<void Function()>.of(_resetCleanups);
    _resetCleanups.clear();
    for (final cb in cleanups) {
      try {
        cb();
      } catch (_) {}
    }

    for (final sub in _delegatedSubscriptions.toList()) {
      sub.close();
    }
    _delegatedSubscriptions.clear();
    _childMigrationCallbacks.clear();
    _childCallMigrationCallbacks.clear();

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
    _providerOverrides.clear();
    _overrideToOriginKey.clear();
    _dependencies.clear();
    _wholeDependencies.clear();
    _dependents.clear();
    _extraInternalWatchEdges.clear();
    _futureReadPinCallbacks.clear();
    _futureOriginStamps.clear();
    _evictingLocalizationKeys.clear();
    _depVersions.clear();
    _depSelectChecks.clear();
    _recordedDependencies.clear();
    _scopeDependencies.clear();
    _callRecordedDependencies.clear();
    _callScopeDependencies.clear();
    _buildingSyncKeys.clear();
    _activeCascadePending = null;
    _activeCascadeInProgress.clear();
    _flushingCascadeKeys.clear();
    _activeResetPending = null;
    _failedResetErrors = null;
    _onResetError = null;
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
      final delegatedOwner = _ownerContainerFor(delegated);
      if ((provider is _FutureProvider || provider is _NotifierProvider) &&
          !identical(delegatedOwner, this) &&
          _hasAnyOverridesBetween(delegatedOwner, this)) {
        return this;
      }
      if (provider is MutationToken<dynamic>) {
        ProviderContainer? cur = this;
        while (cur != null && !identical(cur, delegatedOwner)) {
          final mk = cur._mutationKey(provider);
          if (cur._mutations.containsKey(mk) ||
              cur._concStates.containsKey(mk) ||
              (cur._activeMutationRuns[mk] ?? 0) > 0) {
            return cur;
          }
          cur = cur.parent;
        }
      }
      return delegatedOwner;
    }
    if (parent == null) {
      return this;
    }

    // Collect ancestor candidate chain up to the nearest ancestor already
    // holding or overriding [key] (or the root container), then test top-down
    // with `descendant: this` so 3+ level hierarchies preserve leaf overrides.
    final ancestors = <ProviderContainer>[];
    ProviderContainer? cur = parent;
    while (cur != null) {
      ancestors.add(cur);
      final candKey = cur._canonicalKey(provider);
      if (cur._nodes.containsKey(candKey) ||
          cur._providerOverrides.containsKey(candKey) ||
          cur.parent == null) {
        break;
      }
      cur = cur.parent;
    }

    for (var i = ancestors.length - 1; i >= 0; i--) {
      final candidate = ancestors[i];
      if (!_hasAnyOverridesBetween(candidate, this)) {
        return candidate;
      }
      final candKey = candidate._canonicalKey(provider);
      if (_dependsOnOverridesBetween(
        candidate,
        this,
        candKey,
        <ProviderKey>{},
      )) {
        continue;
      }
      if (candidate._nodes.containsKey(candKey)) {
        candidate._absorbDescendantIntoActiveProbes(
          candKey,
          this,
          <ProviderKey>{},
        );
        return candidate;
      }
      final probe = _ProbeContext(
        ancestor: candidate,
        descendant: this,
        originProvider: provider,
      );
      if (candidate._probeEnsureNode(provider, probe)) {
        return candidate;
      }
    }
    return this;
  }

  void _absorbDescendantIntoActiveProbes(
    ProviderKey key,
    ProviderContainer descendant,
    Set<ProviderKey> visited,
  ) {
    if (!visited.add(key)) return;
    final node = _nodes[key];
    if (node is _AsyncNode) {
      final activeProbe = node._activeProbe;
      if (activeProbe != null && activeProbe.isActive) {
        activeProbe.absorbDescendant(descendant);
      }
    }
    final holder = _findHolderAtOrAbove(this, key);
    if (holder == null) return;
    final deps = holder._recordedDependencies[key] ?? holder._dependencies[key];
    if (deps != null) {
      for (final dep in deps) {
        _absorbDescendantIntoActiveProbes(dep, descendant, visited);
      }
    }
    final callDeps = holder._callRecordedDependencies[key];
    if (callDeps != null) {
      for (final dep in callDeps) {
        _absorbDescendantIntoActiveProbes(dep, descendant, visited);
      }
    }
  }

  void _incExtraInternalWatch(ProviderKey watcherKey, ProviderKey targetKey) {
    if (watcherKey == targetKey) return;
    final targets = _extraInternalWatchEdges.putIfAbsent(
      watcherKey,
      () => <ProviderKey, int>{},
    );
    targets[targetKey] = (targets[targetKey] ?? 0) + 1;
  }

  void _decExtraInternalWatch(ProviderKey watcherKey, ProviderKey targetKey) {
    final targets = _extraInternalWatchEdges[watcherKey];
    if (targets == null) return;
    final next = (targets[targetKey] ?? 0) - 1;
    if (next <= 0) {
      targets.remove(targetKey);
      if (targets.isEmpty) {
        _extraInternalWatchEdges.remove(watcherKey);
      }
    } else {
      targets[targetKey] = next;
    }
  }

  Set<ProviderKey> _collectReverseLiveSubgraph(ProviderKey rootKey) {
    final sub = <ProviderKey>{rootKey};
    final queue = <ProviderKey>[rootKey];
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final deps = _dependents[cur];
      if (deps != null) {
        for (final d in deps) {
          if (_nodes.containsKey(d) && sub.add(d)) {
            queue.add(d);
          }
        }
      }
      for (final entry in _extraInternalWatchEdges.entries) {
        if ((entry.value[cur] ?? 0) > 0 &&
            _nodes.containsKey(entry.key) &&
            sub.add(entry.key)) {
          queue.add(entry.key);
        }
      }
    }
    return sub;
  }

  bool _hasNoExternalRetainers(
    ProviderKey rootKey, {
    int ignoreRootBuildKeeps = 0,
  }) {
    final rootNode = _nodes[rootKey];
    if (rootNode == null) return true;
    final sub = _collectReverseLiveSubgraph(rootKey);
    for (final u in sub) {
      final nodeU = _nodes[u];
      if (nodeU == null) continue;
      if (u != rootKey && _buildingSyncKeys.contains(u)) {
        return false;
      }
      final externalKeeps = nodeU._keeps - nodeU._buildKeeps;
      if (externalKeeps > 0) {
        return false;
      }
      if (nodeU._externalWatchers > 0) {
        return false;
      }
      var ownedBySub = 0;
      for (final v in sub) {
        if (v == u) continue;
        if (_dependencies[v]?.contains(u) ?? false) {
          ownedBySub++;
        }
        ownedBySub += _extraInternalWatchEdges[v]?[u] ?? 0;
      }
      if (nodeU._watchers > ownedBySub) {
        return false;
      }
    }
    return true;
  }

  void _disposeUnretainedReverseDependentsOf(ProviderKey rootKey) {
    final sub = _collectReverseLiveSubgraph(rootKey)..remove(rootKey);
    if (sub.isEmpty) return;
    final visited = <ProviderKey>{};
    final sinksFirst = <ProviderKey>[];
    void visitRev(ProviderKey k) {
      if (!visited.add(k)) return;
      final deps = _dependents[k];
      if (deps != null) {
        for (final d in deps) {
          if (sub.contains(d)) visitRev(d);
        }
      }
      for (final entry in _extraInternalWatchEdges.entries) {
        if ((entry.value[k] ?? 0) > 0 && sub.contains(entry.key)) {
          visitRev(entry.key);
        }
      }
      sinksFirst.add(k);
    }

    for (final k in sub) {
      visitRev(k);
    }
    for (final k in sinksFirst) {
      if (_nodes.containsKey(k)) {
        _evictingLocalizationKeys.add(k);
        try {
          _disposeNode(k, preserveRecordedOverrides: true);
        } finally {
          _evictingLocalizationKeys.remove(k);
        }
      }
    }
  }

  void _attachExistingDependentWatchers(
    ProviderKey key,
    _Node<dynamic> node,
  ) {
    final existingDeps = _dependents[key];
    if (existingDeps == null || existingDeps.isEmpty) return;
    for (final depKey in existingDeps) {
      if (_nodes.containsKey(depKey)) {
        node.addWatcher(this);
      }
    }
  }

  bool _hasPendingFailedResetDependents(ProviderKey key) {
    final upNode = _nodes[key];
    if (upNode != null && upNode._needsPostResetRecovery) return false;
    final deps = _dependents[key];
    if (deps == null || deps.isEmpty) return false;
    for (final d in deps) {
      final ver = _depVersions[d]?[key];
      if (ver != null && ver < 0) return true;
    }
    return false;
  }

  void _schedulePendingDependentRecoveryIfNeeded(
    ProviderKey key,
    _Node<dynamic> node,
  ) {
    if (_activeResetPending != null || node._pendingRecoveryNotify) return;
    if (!_hasPendingFailedResetDependents(key)) return;
    node._pendingRecoveryNotify = true;
    final capturedZone = Zone.current;
    scheduleMicrotask(() {
      node._pendingRecoveryNotify = false;
      if (_isDisposed || node._disposed || !identical(_nodes[key], node)) {
        return;
      }
      if (_hasPendingFailedResetDependents(key)) {
        _notifyDependents(key, errorZone: capturedZone);
      }
    });
  }

  static bool _isStrictDescendantOf(
    ProviderContainer ancestor,
    ProviderContainer candidate,
  ) {
    ProviderContainer? cur = candidate.parent;
    while (cur != null) {
      if (identical(cur, ancestor)) return true;
      cur = cur.parent;
    }
    return false;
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
          cur._scopeDependencies.containsKey(key) ||
          cur._callRecordedDependencies.containsKey(key) ||
          cur._callScopeDependencies.containsKey(key)) {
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
    final callScopes = holder._callScopeDependencies[key];
    if ((scopes != null && scopes.isNotEmpty) ||
        (callScopes != null && callScopes.isNotEmpty)) {
      ProviderContainer? c = descendant;
      while (c != null && !identical(c, ancestor)) {
        if (scopes != null) {
          for (final s in scopes) {
            if (c._scopes.containsKey(s)) return true;
          }
        }
        if (callScopes != null) {
          for (final s in callScopes) {
            if (c._scopes.containsKey(s)) return true;
          }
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
    final callDeps = holder._callRecordedDependencies[key];
    if (callDeps != null) {
      for (final dep in callDeps) {
        if (_dependsOnOverridesBetween(ancestor, descendant, dep, visited)) {
          return true;
        }
      }
    }
    return false;
  }

  void _notifyChildMigrationCheck(ProviderKey key) {
    final visited = <ProviderKey>{key};
    final queue = <ProviderKey>[key];
    final callToInvoke = <void Function()>{};
    final listenerToInvoke = <void Function()>{};
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final callCbs = _childCallMigrationCallbacks[cur];
      if (callCbs != null && callCbs.isEmpty) {
        _childCallMigrationCallbacks.remove(cur);
      } else if (callCbs != null) {
        callToInvoke.addAll(callCbs);
      }
      final cbs = _childMigrationCallbacks[cur];
      if (cbs != null && cbs.isEmpty) {
        _childMigrationCallbacks.remove(cur);
      } else if (cbs != null) {
        listenerToInvoke.addAll(cbs);
      }
      final directDeps = _dependents[cur];
      if (directDeps != null) {
        for (final dep in directDeps) {
          if (visited.add(dep)) queue.add(dep);
        }
      }
      for (final entry in _recordedDependencies.entries) {
        if (entry.value.contains(cur) && visited.add(entry.key)) {
          queue.add(entry.key);
        }
      }
      for (final entry in _callRecordedDependencies.entries) {
        if (entry.value.contains(cur) && visited.add(entry.key)) {
          queue.add(entry.key);
        }
      }
      for (final entry in _origins.entries) {
        ProviderBase<dynamic>? origin = entry.value._delegatedOrigin;
        while (origin != null) {
          if (_canonicalKey(origin) == cur) {
            if (visited.add(entry.key)) queue.add(entry.key);
            break;
          }
          origin = origin._delegatedOrigin;
        }
      }
    }
    if (callToInvoke.isNotEmpty) {
      for (final cb in callToInvoke.toList()) {
        cb();
      }
    }
    if (listenerToInvoke.isNotEmpty) {
      for (final cb in listenerToInvoke.toList()) {
        cb();
      }
    }
  }

  bool _probeEnsureNode(ProviderBase<dynamic> provider, _ProbeContext probe) {
    try {
      final node = _ensureNode(provider, probe: probe);
      if (probe.localizedToChild) {
        probe.isActive = false;
        return false;
      }
      if (!probe.isAsyncInFlight) {
        probe.isActive = false;
      }
      node.scheduleDisposeIfNeeded(this);
      return true;
    } on _LocalizeToChildSignal {
      probe.isActive = false;
      return false;
    } catch (_) {
      if (probe.localizedToChild) {
        probe.isActive = false;
        return false;
      }
      rethrow;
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

  void _preserveProbeDependencies(ProviderKey key, _BuildDeps buildDeps) {
    if (buildDeps.recordedDeps.isNotEmpty) {
      _recordedDependencies
          .putIfAbsent(key, () => <ProviderKey>{})
          .addAll(buildDeps.recordedDeps);
    }
    if (buildDeps.scopeDeps.isNotEmpty) {
      _scopeDependencies
          .putIfAbsent(key, () => <Scope<dynamic>>{})
          .addAll(buildDeps.scopeDeps);
    }
  }

  void _abortPendingBuild(
    ProviderKey key,
    Set<ProviderKey> deps, [
    _ProbeContext? probe,
    List<_CrossWatchEntry>? crossWatchSubs,
  ]) {
    if (crossWatchSubs != null) {
      for (final entry in crossWatchSubs) {
        entry.close();
      }
    }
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

  void _finalizeAsyncDependencies(ProviderKey key, _BuildDeps buildDeps) {
    _setDependencies(key, buildDeps);
    var anyDirty = false;
    for (final entry in buildDeps.depVersions.entries) {
      final upKey = entry.key;
      final depNode = _nodes[upKey];
      if (depNode != null &&
          !(entry.value < 0 && depNode._needsPostResetRecovery) &&
          _isUpstreamDirtyFor(key, upKey, depNode, entry.value)) {
        anyDirty = true;
      }
    }
    if (anyDirty) {
      _invalidators[key]?.call(true);
    }
  }

  void _recoverPostResetNodeIfNeeded(
    ProviderKey key, {
    _ProbeContext? probe,
  }) {
    final existing = _nodes[key];
    if (existing is! _SyncNode ||
        existing._disposed ||
        !existing._needsPostResetRecovery) {
      return;
    }
    if (_buildingSyncKeys.contains(key)) {
      return;
    }
    final failedReset = _failedResetErrors?[key];
    if (failedReset != null) {
      Error.throwWithStackTrace(failedReset.$1, failedReset.$2);
    }
    final actualProvider = _providers[key];
    if (actualProvider is Provider) {
      _rebuildSync(
        key,
        actualProvider,
        existing,
        probe: probe,
        preservePartialDepsOnFail: true,
      );
    }
  }

  // ------ internal: ノード確保/再構築/helpers ------

  (_Node<dynamic>?, int, int) _currentOriginStampFor(
    ProviderBase<dynamic> origin,
  ) {
    final originOwner = _ownerContainerFor(origin);
    final originKey = originOwner._canonicalKey(origin);
    final originNode = originOwner._nodes[originKey];
    if (originNode == null) return (null, -1, -1);
    final buildId = originNode is _AsyncNode ? originNode._buildId : -1;
    return (originNode, buildId, originNode._version);
  }

  bool _isFutureProviderNodeStale(
    ProviderKey selfKey,
    _FutureProvider<dynamic> fp,
  ) {
    final recorded = _futureOriginStamps[selfKey];
    if (recorded == null) return false;
    final current = _currentOriginStampFor(fp._origin);
    return !identical(recorded.$1, current.$1) ||
        recorded.$2 != current.$2 ||
        recorded.$3 != current.$3;
  }

  _Node<dynamic> _ensureNode(
    ProviderBase<dynamic> provider, {
    _ProbeContext? probe,
  }) {
    _checkNotDisposed();
    final key = _canonicalKey(provider);
    if (_buildingSyncKeys.contains(key)) {
      throw StateError('Circular dependency detected while building $key.');
    }
    final existing = _nodes[key];
    if (existing != null) {
      if (existing._needsPostResetRecovery) {
        _recoverPostResetNodeIfNeeded(key, probe: probe);
        return _nodes[key] ?? _ensureNode(provider, probe: probe);
      }
      if (provider is _FutureProvider &&
          _isFutureProviderNodeStale(key, provider)) {
        _invalidateByKey(key);
        return _nodes[key] ?? existing;
      }
      return existing;
    }
    final override = _lookupProviderOverride(key);
    final actualProvider = override ?? provider;

    // --- Provider（同期） ---
    if (actualProvider is Provider) {
      _buildingSyncKeys.add(key);
      final buildDeps = _BuildDeps();
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        buildDeps: buildDeps,
        probe: probe,
      );
      final dynamic value;
      try {
        value = actualProvider._buildWithCore(ref);
        if (probe != null && probe.localizedToChild) {
          throw const _LocalizeToChildSignal();
        }
      } catch (_) {
        ref._closeBuildKeepLinks();
        if (probe != null && probe.localizedToChild) {
          _preserveProbeDependencies(key, buildDeps);
        }
        _abortPendingBuild(
          key,
          buildDeps.deps,
          probe,
          buildDeps.crossWatchSubs,
        );
        if (probe != null && probe.localizedToChild) {
          throw const _LocalizeToChildSignal();
        }
        rethrow;
      } finally {
        _buildingSyncKeys.remove(key);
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
      _attachExistingDependentWatchers(key, node);
      _attachPendingKeepAlives(key, node);
      node._replaceCommittedBuildKeepLinks(ref._buildKeepLinks);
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
      _setDependencies(key, buildDeps);
      _notifyDidAdd(actualProvider, node.state);
      _schedulePendingDependentRecoveryIfNeeded(key, node);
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
      _attachExistingDependentWatchers(key, node);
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
      final buildDeps = _BuildDeps();
      final ref = _RefCore._(
        this,
        key,
        isBuild: true,
        buildDeps: buildDeps,
        probe: probe,
      );
      final buildId = ++node._buildId;
      node._activeProbe = probe;
      var notifiedDidAdd = false;
      void evictProbedNode() {
        node._activeProbe = null;
        for (final entry in buildDeps.crossWatchSubs) {
          entry.close();
        }
        ref._closeBuildKeepLinks();
        _rollbackProbeCache(probe);
        _preserveProbeDependencies(key, buildDeps);
        _nodes.remove(key);
        _providers.remove(key);
        if (!hadOrigin) {
          _origins.remove(key);
        }
        _invalidators.remove(key);
        node.dispose();
        _clearDependencies(key, preserveRecordedOverrides: true);
        for (final depKey in buildDeps.deps) {
          _nodes[depKey]?.scheduleDisposeIfNeeded(this);
        }
        if (notifiedDidAdd) {
          notifiedDidAdd = false;
          _notifyDidDispose(actualProvider);
        }
      }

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
          if (probe != null) {
            probe.isAsyncInFlight = true;
          }
          notifiedDidAdd = true;
          _notifyDidAdd(actualProvider, node.state);
          if (!node._disposed &&
              !node._controller.isClosed &&
              node._buildId == buildId &&
              identical(_nodes[key], node)) {
            _setDependencies(key, buildDeps.snapshot());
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
              if (probe != null && probe.localizedToChild) {
                probe.isActive = false;
                if (identical(node._activeProbe, probe)) {
                  node._activeProbe = null;
                }
                ref._closeBuildKeepLinks();
                if (_hasNoExternalRetainers(key)) {
                  _disposeUnretainedReverseDependentsOf(key);
                  evictProbedNode();
                } else {
                  _rollbackProbeCache(probe);
                  _preserveProbeDependencies(key, buildDeps);
                  _invalidateTyped(
                    provider,
                    canonicalKey: key,
                    keepPrevious: false,
                  );
                }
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
              if (e is _LocalizeToChildSignal ||
                  (probe != null && probe.localizedToChild)) {
                probe?.isActive = false;
                if (identical(node._activeProbe, probe)) {
                  node._activeProbe = null;
                }
                ref._closeBuildKeepLinks();
                if (_hasNoExternalRetainers(key)) {
                  _disposeUnretainedReverseDependentsOf(key);
                  evictProbedNode();
                } else {
                  _rollbackProbeCache(probe);
                  _preserveProbeDependencies(key, buildDeps);
                  _invalidateTyped(
                    provider,
                    canonicalKey: key,
                    keepPrevious: false,
                  );
                }
                return;
              }
              node.state = ap.makeError(e, st);
              _notifyDidFail(actualProvider, e, st);
            },
          ).whenComplete(() {
            probe?.isActive = false;
            if (identical(node._activeProbe, probe)) {
              node._activeProbe = null;
            }
            if (_isDisposed ||
                node._disposed ||
                node._controller.isClosed ||
                node._buildId != buildId ||
                !identical(_nodes[key], node)) {
              return;
            }
            _finalizeAsyncDependencies(key, buildDeps);
          });
        } else {
          node._activeProbe = null;
          if (!node._disposed &&
              node._buildId == buildId &&
              identical(_nodes[key], node)) {
            _setDependencies(key, buildDeps);
            node.state = ap.makeData(res);
          }
          _notifyDidAdd(actualProvider, node.state);
        }
      } on _LocalizeToChildSignal {
        evictProbedNode();
        rethrow;
      } catch (e, st) {
        if (probe != null && probe.localizedToChild) {
          evictProbedNode();
          throw const _LocalizeToChildSignal();
        }
        node._activeProbe = null;
        if (!node._disposed &&
            node._buildId == buildId &&
            identical(_nodes[key], node)) {
          _setDependencies(key, buildDeps);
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

      _origins[key] ??= provider;
      _providers[key] = provider;
      _registerInvalidator(key);
      _nodes[key] = node;
      _attachExistingDependentWatchers(key, node);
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
    _SyncNode<dynamic> node, {
    _ProbeContext? probe,
    bool preservePartialDepsOnFail = false,
  }) {
    if (!_buildingSyncKeys.add(key)) {
      throw StateError('Circular dependency detected while building $key.');
    }
    node.runDisposers();
    final buildDeps = _BuildDeps();
    final ref = _RefCore._(
      this,
      key,
      isBuild: true,
      buildDeps: buildDeps,
      probe: probe,
    );
    void handleLocalizedAbort() {
      probe?.isActive = false;
      for (final entry in buildDeps.crossWatchSubs) {
        entry.close();
      }
      _rollbackProbeCache(probe);
      _preserveProbeDependencies(key, buildDeps);
      ref._closeBuildKeepLinks();
      node._closeCommittedBuildKeepLinks();
      node.runDisposers();
      for (final depKey in buildDeps.deps) {
        _nodes[depKey]?.scheduleDisposeIfNeeded(this);
      }
      if (_hasNoExternalRetainers(key)) {
        _disposeUnretainedReverseDependentsOf(key);
        _disposeNode(key, preserveRecordedOverrides: true);
      } else {
        _buildingSyncKeys.remove(key);
        try {
          _rebuildSync(key, actualProvider, node);
        } catch (e, st) {
          Zone.current.handleUncaughtError(e, st);
        }
      }
    }

    final dynamic value;
    try {
      value = actualProvider._buildWithCore(ref);
      if (probe != null && probe.localizedToChild) {
        throw const _LocalizeToChildSignal();
      }
    } on _LocalizeToChildSignal {
      handleLocalizedAbort();
      rethrow;
    } catch (_) {
      if (probe != null && probe.localizedToChild) {
        handleLocalizedAbort();
        throw const _LocalizeToChildSignal();
      }
      node._needsFailedRebuildRecovery = true;
      probe?.isActive = false;
      ref._closeBuildKeepLinks();
      node.runDisposers();
      if (preservePartialDepsOnFail &&
          (buildDeps.deps.isNotEmpty || buildDeps.crossWatchSubs.isNotEmpty)) {
        _setDependencies(key, buildDeps);
      } else {
        for (final entry in buildDeps.crossWatchSubs) {
          entry.close();
        }
        for (final depKey in buildDeps.deps) {
          _nodes[depKey]?.scheduleDisposeIfNeeded(this);
        }
      }
      rethrow;
    } finally {
      _buildingSyncKeys.remove(key);
    }
    probe?.isActive = false;
    node._lastFailedCrossOriginNode = null;
    node._lastFailedCrossOriginVer = -1;
    node._replaceCommittedBuildKeepLinks(ref._buildKeepLinks);
    _setDependencies(key, buildDeps);
    node._setRecoveredState(value);
    _schedulePendingDependentRecoveryIfNeeded(key, node);
    return value;
  }

  void _setMutation<T>(MutationToken<T> token, MutationState<T> state) {
    if (_isDisposed) return;
    final key = _mutationKey(token);
    final isNewOnThis = !_mutations.containsKey(key);
    _mutations[key] = state;
    for (final entry in _providers.entries) {
      final p = entry.value;
      if (p is MutationToken<dynamic> && _mutationKey(p) == key) {
        _nodes[entry.key]?.state = state;
      }
    }
    if (isNewOnThis && parent != null) {
      ProviderContainer? anc = parent;
      while (anc != null) {
        if (!anc._isDisposed) {
          anc._notifyChildMigrationCheck(anc._canonicalKey(token));
        }
        anc = anc.parent;
      }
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
      pending.attach(node.keepAlive(this, isBuild: pending.isBuild));
    }
  }

  void _disposeNode(ProviderKey key, {bool preserveRecordedOverrides = false}) {
    _futureOriginStamps.remove(key);
    _futureReadPinCallbacks.remove(key);
    final node = _nodes.remove(key);
    node?.dispose();
    _clearDependencies(
      key,
      preserveRecordedOverrides: preserveRecordedOverrides,
    );
    _invalidators.remove(key);
    if (!_providerOverrides.containsKey(key)) {
      _origins.remove(key);
    }
    final provider = _providers.remove(key);
    if (provider is MutationToken) {
      final mutKey = _mutationKey(provider);
      if ((_activeMutationRuns[mutKey] ?? 0) == 0) {
        final hasOtherTokenNode = _providers.values.any(
          (p) => p is MutationToken<dynamic> && _mutationKey(p) == mutKey,
        );
        if (!hasOtherTokenNode) {
          _mutations.remove(mutKey);
        }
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
    }
    if (provider != null) {
      _notifyDidDispose(provider);
    }
  }

  void _setDependencies(ProviderKey key, _BuildDeps buildDeps) {
    final deps = <ProviderKey>{
      for (final d in buildDeps.deps)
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
    _wholeDependencies[key] = <ProviderKey>{
      for (final d in buildDeps.wholeDeps)
        if (d != key) d,
    };
    _depVersions[key] = buildDeps.depVersions;
    if (buildDeps.selectChecks.isNotEmpty) {
      _depSelectChecks[key] = buildDeps.selectChecks;
    } else {
      _depSelectChecks.remove(key);
    }
    _recordedDependencies[key] = buildDeps.recordedDeps;
    _scopeDependencies[key] = buildDeps.scopeDeps;
    final ownerNode = _nodes[key];
    if (ownerNode != null) {
      final keepSet = Set<_CrossWatchEntry>.identity()
        ..addAll(buildDeps.crossWatchSubs);
      for (final oldEntry in ownerNode._crossWatchSubs) {
        if (!keepSet.contains(oldEntry)) {
          oldEntry.close();
        }
      }
      ownerNode._crossWatchSubs
        ..clear()
        ..addAll(buildDeps.crossWatchSubs);
    }
    _notifyChildMigrationCheck(key);
  }

  void _clearDependencies(
    ProviderKey key, {
    bool preserveRecordedOverrides = false,
  }) {
    _nodes[key]?._closeCrossWatchSubs();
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
    _wholeDependencies.remove(key);
    _depVersions.remove(key);
    _depSelectChecks.remove(key);
    if (!preserveRecordedOverrides) {
      _recordedDependencies.remove(key);
      _scopeDependencies.remove(key);
    }
  }

  bool _isUpstreamDirtyFor(
    ProviderKey depKey,
    ProviderKey upKey,
    _Node<dynamic> upNode,
    int seenVer, {
    bool commitIfClean = true,
  }) {
    if (upNode._version == seenVer) return false;
    final whole = _wholeDependencies[depKey];
    if (whole != null && whole.contains(upKey)) {
      return true;
    }
    final checks = _depSelectChecks[depKey]?[upKey];
    if (checks == null || checks.isEmpty) {
      return true;
    }
    var anyDirty = false;
    var canAdvance = true;
    for (final check in checks) {
      if (check.isDirty()) {
        anyDirty = true;
      } else if (!check.canAdvanceVersionWhenClean) {
        canAdvance = false;
      }
    }
    if (anyDirty) {
      return true;
    }
    final depNode = _nodes[depKey];
    final allowCommit =
        commitIfClean &&
        !(depNode is _SyncNode && depNode._needsFailedRebuildRecovery);
    if (allowCommit) {
      for (final check in checks) {
        check.commitClean();
      }
      if (canAdvance) {
        _depVersions[depKey]?[upKey] = upNode._version;
      }
    }
    return false;
  }

  void _processCascadeNode(ProviderKey depKey) {
    if (!_nodes.containsKey(depKey)) return;
    final activeDeps = _dependencies[depKey];
    if (activeDeps == null || activeDeps.isEmpty) return;
    final recordedVersions = _depVersions[depKey];
    var hasStaleDep = false;
    final cleanUpstreams = <ProviderKey>[];
    for (final upKey in activeDeps) {
      final upNode = _nodes[upKey];
      final seenVer = recordedVersions?[upKey];
      if (upNode == null || seenVer == null) {
        hasStaleDep = true;
      } else if (_isUpstreamDirtyFor(
        depKey,
        upKey,
        upNode,
        seenVer,
        commitIfClean: false,
      )) {
        hasStaleDep = true;
      } else if (upNode._version != seenVer) {
        cleanUpstreams.add(upKey);
      }
    }
    if (!hasStaleDep) {
      final depNode = _nodes[depKey];
      if (!(depNode is _SyncNode && depNode._needsFailedRebuildRecovery)) {
        for (final upKey in cleanUpstreams) {
          final upNode = _nodes[upKey];
          final checks = _depSelectChecks[depKey]?[upKey];
          if (upNode == null || checks == null) continue;
          var canAdvance = true;
          for (final check in checks) {
            check.commitClean();
            if (!check.canAdvanceVersionWhenClean) {
              canAdvance = false;
            }
          }
          if (canAdvance) {
            _depVersions[depKey]?[upKey] = upNode._version;
          }
        }
      }
      return;
    }
    _activeCascadeInProgress.add(depKey);
    try {
      _invalidators[depKey]?.call(true);
    } finally {
      _activeCascadeInProgress.remove(depKey);
    }
  }

  void _flushPendingCascadeNodeIfNeeded(ProviderKey depKey) {
    final resetPending = _activeResetPending;
    if (resetPending != null &&
        !_buildingSyncKeys.contains(depKey) &&
        resetPending.remove(depKey)) {
      _resetSingleExternalKey(depKey, rethrowOnError: true);
    }
    final failedReset = _failedResetErrors?[depKey];
    if (failedReset != null) {
      Error.throwWithStackTrace(failedReset.$1, failedReset.$2);
    }
    if (!_activeCascadeInProgress.contains(depKey)) {
      _recoverPostResetNodeIfNeeded(depKey);
    }
    final activeDeps = _dependencies[depKey];
    if (activeDeps != null &&
        _activeResetPending == null &&
        !_buildingSyncKeys.contains(depKey) &&
        !_activeCascadeInProgress.contains(depKey)) {
      final vers = _depVersions[depKey];
      if (vers != null) {
        for (final up in activeDeps) {
          final upNode = _nodes[up];
          if ((vers[up] ?? 0) < 0 &&
              upNode != null &&
              !upNode._needsPostResetRecovery) {
            _processCascadeNode(depKey);
            break;
          }
        }
      }
    }
    final pending = _activeCascadePending;
    if (pending == null || !pending.contains(depKey)) return;
    if (_activeCascadeInProgress.contains(depKey)) return;
    if (!_flushingCascadeKeys.add(depKey)) return;
    try {
      final upstreams = _recordedDependencies[depKey] ?? _dependencies[depKey];
      if (upstreams != null) {
        for (final up in upstreams) {
          if (pending.contains(up)) {
            _flushPendingCascadeNodeIfNeeded(up);
          }
        }
      }
      if (!pending.remove(depKey)) return;
      _processCascadeNode(depKey);
    } finally {
      _flushingCascadeKeys.remove(depKey);
    }
  }

  void _notifyDependents(ProviderKey key, {Zone? errorZone}) {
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
      try {
        _processCascadeNode(reachable.first);
      } catch (e, st) {
        (errorZone ?? Zone.current).handleUncaughtError(e, st);
      }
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

    final prevPending = _activeCascadePending;
    final pending = Set<ProviderKey>.of(ordered);
    _activeCascadePending = prevPending != null
        ? <ProviderKey>{...prevPending, ...pending}
        : pending;
    try {
      for (final depKey in ordered) {
        if (!_activeCascadePending!.remove(depKey)) continue;
        prevPending?.remove(depKey);
        try {
          _processCascadeNode(depKey);
        } catch (e, st) {
          (errorZone ?? Zone.current).handleUncaughtError(e, st);
        }
      }
    } finally {
      _activeCascadePending = prevPending;
    }
  }

  void _attachDependencyListener(ProviderKey key, _Node<dynamic> node) {
    if (node._depSub != null) return;
    if (node is _SyncNode) {
      node._depSub = node._controller.stream.listen((event) {
        _notifyDependents(key, errorZone: event.zone);
      });
    } else if (node is _AsyncNode) {
      node._depSub = node._controller.stream.listen((event) {
        _notifyDependents(key, errorZone: event.zone);
      });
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

  KeepAliveLink _keepAlive(ProviderKey key, {bool isBuild = false}) {
    final node = _nodes[key];
    if (node == null) {
      final pending = _PendingKeepAlive(isBuild: isBuild);
      _pendingKeepAlives
          .putIfAbsent(key, () => <_PendingKeepAlive>[])
          .add(pending);
      return KeepAliveLink._(pending.close);
    }
    return node.keepAlive(this, isBuild: isBuild);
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

  /// Resolves which container should now own this queued operation.
  ProviderContainer resolveTargetOwner(ProviderContainer currentOwner);

  /// Forwards this queued operation from [oldOwner] to [newOwner].
  void forwardTo(
    ProviderContainer oldOwner,
    _MutationKey oldKey,
    ProviderContainer newOwner,
  );
}

/// Queue entry that preserves the original result type.
final class _QueuedCall<R, State> implements _QueuedOp {
  _QueuedCall(
    this.hostOwner,
    this.hostKey,
    this.call,
    this.completer,
    this.startEpoch, {
    this.invokingContainer,
    this.lineageEpochs,
  });
  final ProviderContainer hostOwner;
  final _MutationKey hostKey;
  final Call<R, State> call;
  final Completer<R> completer;
  final int startEpoch;
  final ProviderContainer? invokingContainer;
  final Map<ProviderContainer, int>? lineageEpochs;
  bool _released = false;
  List<(ProviderContainer, void Function())>? _invokerCleanups;

  void attachInvokerCleanup() {
    final inv = invokingContainer;
    if (inv == null || inv._isDisposed || _released || completer.isCompleted) {
      return;
    }
    final initialStateTarget = inv._ownerContainerFor(call.owner);
    if (identical(inv, hostOwner) && identical(inv, initialStateTarget)) {
      return;
    }
    void dropFromCleanup(String reason) {
      _detachInvokerCleanup();
      final st = hostOwner._concStates[hostKey];
      st?.queue.remove(this);
      drop(hostOwner, hostKey, CancelledMutation(reason));
      if (!hostOwner._isDisposed &&
          st != null &&
          identical(hostOwner._concStates[hostKey], st) &&
          st.active == null &&
          st.queue.isEmpty &&
          (hostOwner._activeMutationRuns[hostKey] ?? 0) == 0) {
        hostOwner._concStates.remove(hostKey);
      }
    }

    final cleanups = <(ProviderContainer, void Function())>[];
    ProviderContainer? anc = inv;
    while (anc != null) {
      if (!identical(anc, hostOwner)) {
        final capturedAnc = anc;
        late void Function() cb;
        cb = () {
          if (identical(capturedAnc, inv)) {
            final expectedInvEpoch = lineageEpochs?[inv];
            final invInvalid =
                inv._isDisposed ||
                (expectedInvEpoch != null && inv._epoch != expectedInvEpoch);
            if (!invInvalid) {
              if (!_released && !completer.isCompleted) {
                inv._resetCleanups.add(cb);
              }
              return;
            }
            dropFromCleanup(
              inv._isDisposed ? 'container disposed' : 'container reset',
            );
            return;
          }
          final curStateTarget = inv._isDisposed
              ? initialStateTarget
              : inv._ownerContainerFor(call.owner);
          if (identical(capturedAnc, curStateTarget)) {
            final expectedStateEpoch = lineageEpochs?[capturedAnc];
            final stateInvalid =
                capturedAnc._isDisposed ||
                (expectedStateEpoch != null &&
                    capturedAnc._epoch != expectedStateEpoch);
            if (!stateInvalid) {
              if (!_released && !completer.isCompleted) {
                capturedAnc._resetCleanups.add(cb);
              }
              return;
            }
            dropFromCleanup(
              capturedAnc._isDisposed ? 'container disposed' : 'container reset',
            );
            return;
          }
          if (!capturedAnc._isDisposed) {
            if (!_released && !completer.isCompleted) {
              capturedAnc._resetCleanups.add(cb);
            }
            return;
          }
          if (ProviderContainer._hasDisposedContainerBetween(hostOwner, inv) ||
              ProviderContainer._hasDisposedContainerBetween(
                curStateTarget,
                inv,
              )) {
            dropFromCleanup('container disposed');
          }
        };
        cleanups.add((capturedAnc, cb));
        capturedAnc._resetCleanups.add(cb);
      }
      final stillBelowHost = ProviderContainer._isStrictDescendantOf(
        hostOwner,
        anc,
      );
      final stillBelowState = ProviderContainer._isStrictDescendantOf(
        initialStateTarget,
        anc,
      );
      if (!stillBelowHost && !stillBelowState) {
        break;
      }
      anc = anc.parent;
    }
    _invokerCleanups = cleanups;
  }

  void _detachInvokerCleanup() {
    final cleanups = _invokerCleanups;
    if (cleanups != null) {
      _invokerCleanups = null;
      for (final (ancContainer, cb) in cleanups) {
        ancContainer._resetCleanups.remove(cb);
      }
    }
  }

  void _release(ProviderContainer c, _MutationKey key) {
    _detachInvokerCleanup();
    if (_released) return;
    _released = true;
    c._decActiveMutation(key, startEpoch);
  }

  @override
  ProviderContainer resolveTargetOwner(ProviderContainer currentOwner) {
    final inv = invokingContainer;
    if (inv == null ||
        inv._isDisposed ||
        identical(inv, currentOwner) ||
        !ProviderContainer._isTargetSessionValid(
          currentOwner,
          inv,
          lineageEpochs,
        )) {
      return currentOwner;
    }
    return inv._resolveCallOwner(call);
  }

  @override
  void forwardTo(
    ProviderContainer oldOwner,
    _MutationKey oldKey,
    ProviderContainer newOwner,
  ) {
    _release(oldOwner, oldKey);
    final inv = invokingContainer;
    if (inv != null &&
        ProviderContainer._hasDisposedContainerBetween(newOwner, inv)) {
      if (!completer.isCompleted) {
        completer.completeError(CancelledMutation('container disposed'));
      }
      return;
    }
    if (inv != null &&
        !ProviderContainer._isTargetSessionValid(
          newOwner,
          inv,
          lineageEpochs,
        )) {
      if (!completer.isCompleted) {
        completer.completeError(CancelledMutation('container reset'));
      }
      return;
    }
    newOwner
        ._invokeWithInvoker<R, State>(
          call,
          inv ?? newOwner,
          lineageEpochs: lineageEpochs,
        )
        .then(
          (v) {
            if (!completer.isCompleted) completer.complete(v);
          },
          onError: (Object e, StackTrace st) {
            if (!completer.isCompleted) completer.completeError(e, st);
          },
        );
  }

  @override
  Future<void> run(ProviderContainer c, _MutationKey key, int runId) async {
    _detachInvokerCleanup();
    final inv = invokingContainer;
    if (inv != null) {
      final stateTarget = inv._isDisposed
          ? c
          : inv._ownerContainerFor(call.owner);
      if (!ProviderContainer._isTargetSessionValid(c, inv, lineageEpochs) ||
          !ProviderContainer._isTargetSessionValid(
            stateTarget,
            inv,
            lineageEpochs,
          )) {
        drop(
          c,
          key,
          CancelledMutation(
            (ProviderContainer._hasDisposedContainerBetween(c, inv) ||
                    ProviderContainer._hasDisposedContainerBetween(
                      stateTarget,
                      inv,
                    ))
                ? 'container disposed'
                : 'container reset',
          ),
        );
        return;
      }
    }
    try {
      final v = await c._executeTracked<R, State>(
        key,
        runId,
        call,
        invokingContainer: invokingContainer,
        lineageEpochs: lineageEpochs,
        onMigratedFromInitial: () {
          final st = c._concStates[key];
          if (st != null && st.active?.runId == runId) {
            st.active = null;
          }
          _release(c, key);
        },
      );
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

final class _MigrationTurnOp implements _QueuedOp {
  _MigrationTurnOp({
    required this.onGranted,
    required this.onDropped,
    required this.turnFinished,
    required this.startEpoch,
  });

  final void Function(int assignedRunId) onGranted;
  final void Function(Object error) onDropped;
  final Completer<void> turnFinished;
  final int startEpoch;
  bool _released = false;

  void release(ProviderContainer c, _MutationKey key) {
    if (_released) return;
    _released = true;
    c._decActiveMutation(key, startEpoch);
  }

  @override
  ProviderContainer resolveTargetOwner(ProviderContainer currentOwner) =>
      currentOwner;

  @override
  void forwardTo(
    ProviderContainer oldOwner,
    _MutationKey oldKey,
    ProviderContainer newOwner,
  ) {}

  @override
  Future<void> run(ProviderContainer c, _MutationKey key, int runId) async {
    try {
      onGranted(runId);
      await turnFinished.future;
    } finally {
      release(c, key);
    }
  }

  @override
  void drop(ProviderContainer c, _MutationKey key, Object error) {
    release(c, key);
    onDropped(error);
    if (!turnFinished.isCompleted) {
      turnFinished.complete();
    }
  }
}

final class _MigratableKeepAliveLink {
  _MigratableKeepAliveLink(this._inner);

  KeepAliveLink _inner;
  bool _closed = false;

  void migrateTo(ProviderContainer nextContainer, ProviderKey nextKey) {
    if (_closed) return;
    final prev = _inner;
    _inner = nextContainer._keepAlive(nextKey);
    prev.close();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _inner.close();
  }
}

/// Internal ref context used during provider and mutation execution.
final class _RefCore {
  _RefCore._(
    ProviderContainer container,
    this._ownerKey, {
    bool isBuild = false,
    ProviderContainer? tokenContainer,
    _MutationKey? mutationKey,
    int? runId,
    _BuildDeps? buildDeps,
    _ProbeContext? probe,
    ProviderContainer? invokingContainer,
    Map<ProviderContainer, int>? invokerLineageEpochs,
    void Function()? onBeforeCallStateWrite,
    void Function(dynamic value, int version)? onAfterCallStateWrite,
  }) : _container = container,
       _isBuild = isBuild,
       _tokenContainer = tokenContainer,
       _tokenContainerEpoch = tokenContainer?._epoch,
       _mutationKey = mutationKey,
       _runId = runId,
       _buildDeps = buildDeps,
       _probe = probe,
       _invokingContainer = invokingContainer,
       _invokerLineageEpochs = invokerLineageEpochs,
       _onBeforeCallStateWrite = onBeforeCallStateWrite,
       _onAfterCallStateWrite = onAfterCallStateWrite,
       _containerEpoch = container._epoch,
       _lifecycle = _RefLifecycle() {
    if (_isBuild) {
      container._registerRefLifecycle(_ownerKey, _lifecycle);
    }
  }

  ProviderContainer _container;
  ProviderContainer get container => _container;
  ProviderKey _ownerKey;
  final bool _isBuild;
  int _containerEpoch;
  ProviderContainer? _tokenContainer;
  int? _tokenContainerEpoch;

  // Concurrency tracking (set only for mutate calls).
  _MutationKey? _mutationKey;
  int? _runId;
  final _BuildDeps? _buildDeps;
  final _ProbeContext? _probe;
  final ProviderContainer? _invokingContainer;
  final Map<ProviderContainer, int>? _invokerLineageEpochs;
  final void Function()? _onBeforeCallStateWrite;
  final void Function(dynamic value, int version)? _onAfterCallStateWrite;
  void Function()? _onCallContainerNeedsMigration;
  bool _callCancelled = false;
  Object? _callCancelError;
  bool _awaitingQueueTurn = false;
  final _RefLifecycle _lifecycle;
  bool _asyncSuspended = false;
  List<void Function()>? _callDisposers;
  List<KeepAliveLink>? _buildKeepLinks;
  List<_MigratableKeepAliveLink>? _callKeepLinks;
  List<void Function(ProviderContainer)>? _callListens;
  Map<Object, (bool existed, Object? previousValue)>? _callCacheUndoLog;
  Map<Object, Object?>? _callCacheWrites;
  StreamSubscription<dynamic>? _callEmitSub;
  bool _registeredResetCleanup = false;
  bool _registeredTokenResetCleanup = false;

  int get _activeBuildKeepCount {
    final links = _buildKeepLinks;
    if (links == null || links.isEmpty) return 0;
    var count = 0;
    for (final link in links) {
      if (!link._closed) count++;
    }
    return count;
  }

  bool _hasNoExternalProbeRetainers(_Node<dynamic>? node) {
    if (node == null) return true;
    return container._hasNoExternalRetainers(
      _ownerKey,
      ignoreRootBuildKeeps: _activeBuildKeepCount,
    );
  }

  void _cancelCall(Object error) {
    _callCancelled = true;
    _callCancelError = error;
  }

  void _updateTokenContainer(
    ProviderContainer? nextTokenContainer, {
    _MutationKey? nextMutationKey,
    int? nextRunId,
    bool awaitingQueueTurn = false,
  }) {
    final oldToken = _tokenContainer;
    if (_registeredTokenResetCleanup && oldToken != null) {
      oldToken._resetCleanups.remove(_disposeCallScope);
      _registeredTokenResetCleanup = false;
    }
    _tokenContainer = nextTokenContainer;
    _tokenContainerEpoch = nextTokenContainer?._epoch;
    _awaitingQueueTurn = awaitingQueueTurn;
    if (nextMutationKey != null) {
      _mutationKey = nextMutationKey;
    }
    if (nextRunId != null) {
      _runId = nextRunId;
    }
    if (_registeredResetCleanup &&
        nextTokenContainer != null &&
        !identical(nextTokenContainer, _container) &&
        !nextTokenContainer._isDisposed) {
      _registeredTokenResetCleanup = true;
      nextTokenContainer._resetCleanups.add(_disposeCallScope);
    }
  }

  void _migrateToContainer(
    ProviderContainer nextContainer,
    ProviderKey nextOwnerKey, {
    ProviderContainer? nextTokenContainer,
    _MutationKey? nextMutationKey,
    int? nextRunId,
    bool awaitingQueueTurn = false,
  }) {
    final oldContainer = _container;
    final oldOwnerKey = _ownerKey;
    final oldToken = _tokenContainer;
    if (_registeredTokenResetCleanup && oldToken != null) {
      oldToken._resetCleanups.remove(_disposeCallScope);
      _registeredTokenResetCleanup = false;
    }
    if (_registeredResetCleanup) {
      oldContainer._resetCleanups.remove(_disposeCallScope);
      if (!nextContainer._isDisposed) {
        nextContainer._resetCleanups.add(_disposeCallScope);
      } else {
        _registeredResetCleanup = false;
      }
    }
    _rollbackCallCacheOn(oldContainer);
    final emitSub = _callEmitSub;
    if (emitSub != null) {
      final oldNode = oldContainer._nodes[oldOwnerKey];
      if (oldNode is _AsyncNode && identical(oldNode._sub, emitSub)) {
        oldNode._sub = null;
      }
    }

    _container = nextContainer;
    _ownerKey = nextOwnerKey;
    _containerEpoch = nextContainer._epoch;
    if (nextTokenContainer != null) {
      _tokenContainer = nextTokenContainer;
      _tokenContainerEpoch = nextTokenContainer._epoch;
    }
    _awaitingQueueTurn = awaitingQueueTurn;
    if (nextMutationKey != null) {
      _mutationKey = nextMutationKey;
    }
    if (nextRunId != null) {
      _runId = nextRunId;
    }
    if (_registeredResetCleanup &&
        _tokenContainer != null &&
        !identical(_tokenContainer, _container) &&
        !_tokenContainer!._isDisposed) {
      _registeredTokenResetCleanup = true;
      _tokenContainer!._resetCleanups.add(_disposeCallScope);
    }

    if (!nextContainer._isDisposed) {
      if (_callCacheWrites != null && _callCacheWrites!.isNotEmpty) {
        final needsFurtherUndo =
            _invokingContainer != null &&
            !identical(_invokingContainer, nextContainer);
        for (final entry in _callCacheWrites!.entries) {
          if (needsFurtherUndo) {
            (_callCacheUndoLog ??=
                <Object, (bool existed, Object? previousValue)>{})[entry.key] = (
              nextContainer._cache.containsKey(entry.key),
              nextContainer._cache[entry.key],
            );
          }
          nextContainer._cache[entry.key] = entry.value;
        }
      }
      if (_callKeepLinks != null && _callKeepLinks!.isNotEmpty) {
        for (final link in _callKeepLinks!.toList()) {
          link.migrateTo(nextContainer, nextOwnerKey);
        }
      }
      if (emitSub != null) {
        final nextNode = nextContainer._nodes[nextOwnerKey];
        if (nextNode is _AsyncNode && !nextNode._disposed) {
          nextNode._sub?.cancel();
          nextNode._sub = emitSub;
        }
      }
      if (_callListens != null && _callListens!.isNotEmpty) {
        for (final migrateListen in _callListens!.toList()) {
          migrateListen(nextContainer);
        }
      }
    }
  }

  void _rollbackCallCacheOn(ProviderContainer target) {
    if (_callCacheUndoLog != null && _callCacheUndoLog!.isNotEmpty) {
      for (final entry in _callCacheUndoLog!.entries) {
        final (existed, prevVal) = entry.value;
        if (existed) {
          target._cache[entry.key] = prevVal;
        } else {
          target._cache.remove(entry.key);
        }
      }
      _callCacheUndoLog!.clear();
    }
  }

  void _abortCrossCallEmitOn(ProviderContainer target, ProviderKey key) {
    final emitSub = _callEmitSub;
    if (emitSub == null) return;
    _callEmitSub = null;
    final oldNode = target._nodes[key];
    if (oldNode is _AsyncNode && identical(oldNode._sub, emitSub)) {
      oldNode._sub = null;
    }
    emitSub.cancel();
  }

  void _closeCallKeepLinks() {
    if (_callKeepLinks != null && _callKeepLinks!.isNotEmpty) {
      for (final link in _callKeepLinks!.toList()) {
        link.close();
      }
      _callKeepLinks!.clear();
    }
  }

  bool get _isInvokerChainDisposed {
    if (_isBuild) return false;
    final inv = _invokingContainer;
    if (inv == null) return false;
    if (inv._isDisposed) return true;
    if (ProviderContainer._hasDisposedContainerBetween(_container, inv)) {
      return true;
    }
    if (_tokenContainer != null &&
        ProviderContainer._hasDisposedContainerBetween(_tokenContainer!, inv)) {
      return true;
    }
    return false;
  }

  bool get _isInvokerInvalidated {
    if (_isBuild) return false;
    final inv = _invokingContainer;
    if (inv == null) return false;
    if (_isInvokerChainDisposed) return true;
    final expected = _invokerLineageEpochs?[inv];
    return expected != null && inv._epoch != expected;
  }

  bool get _isCrossCallInvalidated {
    if (_isBuild || _invokingContainer == null) return false;
    if (_isInvokerInvalidated) return true;
    if (_container._isDisposed || _container._epoch != _containerEpoch) {
      return true;
    }
    if (_tokenContainer != null &&
        (_tokenContainer!._isDisposed ||
            _tokenContainer!._epoch != _tokenContainerEpoch)) {
      return true;
    }
    return false;
  }

  ProviderContainer get _effectiveActionContainer {
    final inv = _invokingContainer;
    if (!_isBuild && inv != null) {
      if (_isInvokerChainDisposed ||
          _container._isDisposed ||
          (_tokenContainer != null && _tokenContainer!._isDisposed)) {
        _onCallContainerNeedsMigration?.call();
        _cancelCall(CancelledMutation('container disposed'));
        throw CancelledMutation('container disposed');
      }
      if (_isCrossCallInvalidated) {
        _onCallContainerNeedsMigration?.call();
        _cancelCall(CancelledMutation('container reset'));
        throw CancelledMutation('container reset');
      }
      return inv;
    }
    if (!_isBuild && _container._isDisposed) {
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      throw CancelledMutation('container disposed');
    }
    return _container;
  }

  void _closeBuildKeepLinks() {
    final links = _buildKeepLinks;
    if (links == null) return;
    _buildKeepLinks = null;
    for (final link in links) {
      link.close();
    }
  }

  void _disposeCallScope() {
    _lifecycle.mounted = false;
    if (_registeredResetCleanup) {
      _registeredResetCleanup = false;
      container._resetCleanups.remove(_disposeCallScope);
    }
    if (_registeredTokenResetCleanup) {
      _registeredTokenResetCleanup = false;
      _tokenContainer?._resetCleanups.remove(_disposeCallScope);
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

  void _recordDependency(ProviderBase<dynamic> provider) {
    final buildDeps = _buildDeps;
    if (buildDeps == null) {
      if (!_isBuild && mounted && !_callCancelled && !container._isDisposed) {
        Set<ProviderKey>? callDeps;
        ProviderBase<dynamic>? cur = provider;
        while (cur != null) {
          final k = container._canonicalKey(cur);
          if (k != _ownerKey) {
            (callDeps ??= container._callRecordedDependencies.putIfAbsent(
              _ownerKey,
              () => <ProviderKey>{},
            )).add(k);
          }
          cur = cur._delegatedOrigin;
        }
      }
      return;
    }
    ProviderBase<dynamic>? cur = provider;
    while (cur != null) {
      buildDeps.recordedDeps.add(container._canonicalKey(cur));
      cur = cur._delegatedOrigin;
    }
  }

  void _checkCallMigrationForProvider(ProviderBase<dynamic> target) {
    if (_isBuild) return;
    final invoker = _invokingContainer;
    if (_callCancelled || _isCrossCallInvalidated) {
      if (_isCrossCallInvalidated) {
        final disposed =
            _isInvokerChainDisposed ||
            _container._isDisposed ||
            (_tokenContainer != null && _tokenContainer!._isDisposed);
        _onCallContainerNeedsMigration?.call();
        if (!_callCancelled) {
          _cancelCall(
            CancelledMutation(
              disposed ? 'container disposed' : 'container reset',
            ),
          );
        }
      }
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      if (err != null) throw err;
      throw CancelledMutation('container disposed');
    }
    if (isCancelled || !mounted) {
      if (container._isDisposed) {
        throw CancelledMutation('container disposed');
      }
      return;
    }
    _recordDependency(target);
    if (invoker == null || identical(invoker, _container)) return;
    final targetOwner = invoker._ownerContainerFor(target);
    if (!ProviderContainer._isStrictDescendantOf(_container, targetOwner)) {
      return;
    }
    final prevContainer = _container;
    final prevOwnerKey = _ownerKey;
    _onCallContainerNeedsMigration?.call();
    prevContainer._notifyChildMigrationCheck(prevOwnerKey);
    if (_callCancelled) {
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      if (err != null) throw err;
      throw CancelledMutation('mutation cancelled');
    }
  }

  void _checkCallMigrationForScope(Scope<dynamic> s) {
    if (_isBuild) return;
    final invoker = _invokingContainer;
    if (_callCancelled || _isCrossCallInvalidated) {
      if (_isCrossCallInvalidated) {
        final disposed =
            _isInvokerChainDisposed ||
            _container._isDisposed ||
            (_tokenContainer != null && _tokenContainer!._isDisposed);
        _onCallContainerNeedsMigration?.call();
        if (!_callCancelled) {
          _cancelCall(
            CancelledMutation(
              disposed ? 'container disposed' : 'container reset',
            ),
          );
        }
      }
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      if (err != null) throw err;
      throw CancelledMutation('container disposed');
    }
    if (isCancelled || !mounted) {
      if (container._isDisposed) {
        throw CancelledMutation('container disposed');
      }
      return;
    }
    if (mounted && !container._isDisposed) {
      container._callScopeDependencies
          .putIfAbsent(_ownerKey, () => <Scope<dynamic>>{})
          .add(s);
    }
    if (invoker == null || identical(invoker, _container)) return;
    var overriddenBelow = false;
    ProviderContainer? cur = invoker;
    while (cur != null && !identical(cur, _container)) {
      if (cur._scopes.containsKey(s)) {
        overriddenBelow = true;
        break;
      }
      cur = cur.parent;
    }
    if (!overriddenBelow) return;
    final prevContainer = _container;
    final prevOwnerKey = _ownerKey;
    _onCallContainerNeedsMigration?.call();
    prevContainer._notifyChildMigrationCheck(prevOwnerKey);
    if (_callCancelled) {
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      if (err != null) throw err;
      throw CancelledMutation('mutation cancelled');
    }
  }

  void _syncPostAwaitDependenciesIfNeeded() {
    final buildDeps = _buildDeps;
    if (!_asyncSuspended || !_lifecycle.mounted || buildDeps == null) return;
    final ownerNode = container._nodes[_ownerKey];
    if (ownerNode != null &&
        !ownerNode._disposed &&
        identical(container._nodes[_ownerKey], ownerNode)) {
      container._setDependencies(_ownerKey, buildDeps.snapshot());
    }
  }

  void _checkProbeForProvider(ProviderBase<dynamic> target) {
    final p = _probe;
    if (p == null || !p.isActive) return;
    if (p.isAsyncInFlight &&
        p.allDescendantsDisposed &&
        _hasNoExternalProbeRetainers(container._nodes[_ownerKey])) {
      p.localizedToChild = true;
      throw const _LocalizeToChildSignal();
    }
    if (!p.isProviderLocalizedBelowAncestor(target)) return;
    _recordDependency(target);
    if (!p.isAsyncInFlight) {
      final buildDeps = _buildDeps;
      if (buildDeps != null) {
        container._recordedDependencies
            .putIfAbsent(_ownerKey, () => <ProviderKey>{})
            .addAll(buildDeps.recordedDeps);
      }
      if (container._nodes.containsKey(_ownerKey)) {
        container._notifyChildMigrationCheck(_ownerKey);
      }
      p.localizedToChild = true;
      throw const _LocalizeToChildSignal();
    }
    p.localizedToChild = true;
    final buildDeps = _buildDeps;
    if (buildDeps != null) {
      container._recordedDependencies[_ownerKey] =
          Set<ProviderKey>.of(buildDeps.recordedDeps);
    }
    container._notifyChildMigrationCheck(_ownerKey);
    for (final desc in p._descendants) {
      if (!desc._isDisposed) {
        final targetOwner = desc._ownerContainerFor(p.originProvider);
        if (!identical(targetOwner, container)) {
          final childNode = targetOwner._ensureNode(p.originProvider);
          childNode.scheduleDisposeIfNeeded(targetOwner);
        }
      }
    }
    if (_hasNoExternalProbeRetainers(container._nodes[_ownerKey])) {
      throw const _LocalizeToChildSignal();
    }
  }

  /// Whether the mutation run (or owning container session) for this ref has been cancelled.
  bool get isCancelled =>
      _callCancelled ||
      _isInvokerInvalidated ||
      container._isDisposed ||
      container._epoch != _containerEpoch ||
      (_tokenContainer != null &&
          (_tokenContainer!._isDisposed ||
              _tokenContainer!._epoch != _tokenContainerEpoch)) ||
      (!_awaitingQueueTurn &&
          _mutationKey != null &&
          _runId != null &&
          !(_tokenContainer ?? container)._isRunCurrent(
            _mutationKey!,
            _runId!,
          ));

  /// Whether this ref is still mounted.
  bool get mounted =>
      _lifecycle.mounted &&
      !_callCancelled &&
      !_isInvokerInvalidated &&
      !container._isDisposed &&
      container._epoch == _containerEpoch &&
      (_tokenContainer == null ||
          (!_tokenContainer!._isDisposed &&
              _tokenContainer!._epoch == _tokenContainerEpoch)) &&
      (_isBuild || !(container._nodes[_ownerKey]?._disposed ?? false));

  /// Throws if this ref is cancelled.
  void checkCancelled() {
    if (isCancelled) {
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      throw CancelledMutation('ref.checkCancelled()');
    }
  }

  // ---- read/watch ----
  S watch<S>(ProviderListenable<S> provider) {
    if (_isBuild) {
      container._internalBuildAccessDepth++;
      try {
        return provider._watchInRef(this);
      } finally {
        container._internalBuildAccessDepth--;
      }
    }
    return provider._watchInRef(this);
  }

  S _watchProvider<S>(ProviderBase<S> provider) {
    _checkProbeForProvider(provider);
    _checkCallMigrationForProvider(provider);
    if (!_isBuild && container._isDisposed) {
      final err = _callCancelError;
      if (err is CancelledMutation) throw err;
      throw CancelledMutation('container disposed');
    }
    if (!mounted) {
      return container._readProvider<S>(provider);
    }
    _recordDependency(provider);
    final targetOwner = container._ownerContainerFor(provider);
    final depKey = targetOwner._canonicalKey(provider);
    final buildDeps = _buildDeps;
    if (identical(targetOwner, container)) {
      if (buildDeps != null) {
        final _Node<dynamic> depNode;
        try {
          container._flushPendingCascadeNodeIfNeeded(depKey);
          depNode = targetOwner._ensureNode(provider);
        } catch (_) {
          if (depKey != _ownerKey) {
            buildDeps.deps.add(depKey);
            buildDeps.wholeDeps.add(depKey);
            final existingDep = targetOwner._nodes[depKey];
            buildDeps.depVersions[depKey] =
                (existingDep == null || existingDep._needsPostResetRecovery)
                ? -1
                : existingDep._version;
          }
          rethrow;
        }
        if (depKey != _ownerKey) {
          buildDeps.deps.add(depKey);
          buildDeps.wholeDeps.add(depKey);
          buildDeps.depVersions.putIfAbsent(depKey, () => depNode._version);
          _syncPostAwaitDependenciesIfNeeded();
        }
        return depNode.state as S;
      }
      return targetOwner._readLocal<S>(
        provider,
        isExternalAccess:
            container._internalBuildAccessDepth == 0 &&
            targetOwner._internalBuildAccessDepth == 0,
      );
    }
    // Cross-container dependency (ancestor provider watched by localized child provider)
    if (buildDeps != null) {
      return _watchCrossContainerListenable<S>(provider, provider);
    }
    return targetOwner._readLocal<S>(
      provider,
      isExternalAccess:
          container._internalBuildAccessDepth == 0 &&
          targetOwner._internalBuildAccessDepth == 0,
    );
  }

  S _watchCrossContainerListenable<S>(
    ProviderListenable<S> listenable,
    ProviderBase<dynamic> originProvider,
  ) {
    final buildDeps = _buildDeps!;
    final hostContainer = container;
    final ownerKey = _ownerKey;
    final currentOwnerNode = hostContainer._nodes[ownerKey];
    final expectedAsyncBuildId = currentOwnerNode is _AsyncNode
        ? currentOwnerNode._buildId
        : null;
    late final _CrossWatchEntry entry;
    bool commitChange() {
      if (!entry.active || hostContainer._isDisposed) {
        return false;
      }
      final curNode = hostContainer._nodes[ownerKey];
      if (curNode != null && curNode._disposed) {
        return false;
      }
      if (expectedAsyncBuildId != null) {
        if (curNode is! _AsyncNode ||
            curNode._buildId != expectedAsyncBuildId) {
          return false;
        }
      }
      final curOriginOwner = hostContainer._ownerContainerFor(originProvider);
      final curOriginNode =
          curOriginOwner._nodes[curOriginOwner._canonicalKey(originProvider)];
      if (curNode is _SyncNode &&
          curOriginNode != null &&
          identical(curNode._lastFailedCrossOriginNode, curOriginNode) &&
          curNode._lastFailedCrossOriginVer == curOriginNode._version) {
        for (final sibling in curNode._crossWatchSubs) {
          sibling.rollbackAnyCleanAdvance();
        }
        return false;
      }
      try {
        hostContainer._invalidators[ownerKey]?.call(true);
        return true;
      } catch (e, st) {
        if (curNode is _SyncNode && curOriginNode != null) {
          curNode._lastFailedCrossOriginNode = curOriginNode;
          curNode._lastFailedCrossOriginVer = curOriginNode._version;
          for (final sibling in curNode._crossWatchSubs) {
            sibling.rollbackAnyCleanAdvance();
          }
        }
        (curOriginOwner._activeEventZone ?? Zone.current).handleUncaughtError(
          e,
          st,
        );
        return false;
      }
    }

    final ProviderSubscription<S> sub;
    try {
      sub = listenable._listenIn(
        hostContainer,
        (_, _) {},
        fireImmediately: false,
        notifyObservers: false,
        isExternal: false,
        commitOnChange: commitChange,
        canCommitClean: () {
          final curNode = hostContainer._nodes[ownerKey];
          return !(curNode is _SyncNode &&
              curNode._needsFailedRebuildRecovery);
        },
        onCleanAdvance: (origNode, origVer, rollback) {
          entry.recordCleanAdvance(origNode, origVer, rollback);
        },
      );
    } catch (_) {
      if (!identical(listenable, originProvider)) {
        try {
          final fallbackSub = originProvider._listenIn(
            hostContainer,
            (_, _) {
              commitChange();
            },
            fireImmediately: false,
            notifyObservers: false,
            isExternal: false,
          );
          entry = _CrossWatchEntry(fallbackSub);
          buildDeps.crossWatchSubs.add(entry);
          _syncPostAwaitDependenciesIfNeeded();
        } catch (_) {}
      }
      rethrow;
    }
    entry = _CrossWatchEntry(sub);
    buildDeps.crossWatchSubs.add(entry);
    _syncPostAwaitDependenciesIfNeeded();
    return sub.read();
  }

  S read<S>(ProviderListenable<S> provider) {
    if (provider is ProviderBase<S>) {
      _checkProbeForProvider(provider);
      _checkCallMigrationForProvider(provider);
      if (!_isBuild && container._isDisposed) {
        final err = _callCancelError;
        if (err is CancelledMutation) throw err;
        throw CancelledMutation('container disposed');
      }
      _recordDependency(provider);
      _syncPostAwaitDependenciesIfNeeded();
    } else if (provider is ProviderSelect<dynamic, S>) {
      // Note: avoid accessing contravariant fields; origin is covariant in Source.
      _checkProbeForProvider(provider.origin);
      _checkCallMigrationForProvider(provider.origin);
      if (!_isBuild && container._isDisposed) {
        final err = _callCancelError;
        if (err is CancelledMutation) throw err;
        throw CancelledMutation('container disposed');
      }
      _recordDependency(provider.origin);
      _syncPostAwaitDependenciesIfNeeded();
    }
    if (_isBuild) {
      container._internalBuildAccessDepth++;
      try {
        return container.read<S>(provider);
      } finally {
        container._internalBuildAccessDepth--;
      }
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
      _checkCallMigrationForProvider(provider);
      _recordDependency(provider);
      _syncPostAwaitDependenciesIfNeeded();
    } else if (provider is ProviderSelect<dynamic, S>) {
      _checkProbeForProvider(provider.origin);
      _checkCallMigrationForProvider(provider.origin);
      _recordDependency(provider.origin);
      _syncPostAwaitDependenciesIfNeeded();
    }
    if (!mounted || (!_isBuild && isCancelled)) return;
    if (!_isBuild) {
      var currentSub = provider._listenIn(
        container,
        (prev, next) {
          if (!mounted || isCancelled) return;
          onData(prev, next);
        },
        fireImmediately: fireImmediately,
        notifyObservers: true,
        isExternal: false,
      );
      void migrateListen(ProviderContainer nextContainer) {
        if (!mounted || isCancelled || nextContainer._isDisposed) return;
        currentSub.close();
        currentSub = provider._listenIn(
          nextContainer,
          (prev, next) {
            if (!mounted || isCancelled) return;
            onData(prev, next);
          },
          fireImmediately: false,
          notifyObservers: true,
          isExternal: false,
        );
      }

      if (_invokingContainer != null &&
          !identical(_invokingContainer, container)) {
        (_callListens ??= <void Function(ProviderContainer)>[]).add(
          migrateListen,
        );
      }
      onDispose(() {
        _callListens?.remove(migrateListen);
        currentSub.close();
      });
      return;
    }
    final p = _probe;
    bool shouldSuppressProbe() =>
        p != null &&
        p.localizedToChild &&
        _hasNoExternalProbeRetainers(container._nodes[_ownerKey]);
    container._internalBuildAccessDepth++;
    final ProviderSubscription<S> sub;
    try {
      sub = provider._listenIn(
        container,
        (prev, next) {
          if (!mounted) return;
          if (shouldSuppressProbe()) return;
          onData(prev, next);
        },
        fireImmediately: fireImmediately && !shouldSuppressProbe(),
        notifyObservers: true,
        isExternal: false,
        ownerBuildWatcherKey: _ownerKey,
      );
    } finally {
      container._internalBuildAccessDepth--;
    }
    onDispose(sub.close);
  }

  // ---- state writes (owner only) ----
  dynamic get state {
    if (isCancelled) {
      throw CancelledMutation('state read after cancelled');
    }
    final node = container._nodes[_ownerKey];
    if (node == null) throw StateError('State read on unknown provider.');
    return node.state;
  }

  set state(dynamic value) {
    // restartやcontainer破棄・reset等でキャンセル済みなら反映しない
    if (isCancelled) {
      throw CancelledMutation('state write after cancelled');
    }
    if (!_lifecycle.mounted) {
      throw StateError('Cannot set state on an unmounted Ref.');
    }
    final node = container._nodes[_ownerKey];
    if (node == null) throw StateError('State set on unknown provider.');
    _onBeforeCallStateWrite?.call();
    if (node is _SyncNode) {
      node.state = value;
    } else if (node is _AsyncNode) {
      node.state = value;
    } else {
      throw StateError('Invalid node type');
    }
    _onAfterCallStateWrite?.call(value, node._version);
  }

  // ---- Stream emit (AsyncProvider only) ----
  void emit<T>(Stream<T> stream) {
    if (isCancelled) {
      throw CancelledMutation('emit after cancelled');
    }
    if (!_lifecycle.mounted) {
      throw StateError('Cannot emit stream on an unmounted Ref.');
    }
    final initialNode = container._nodes[_ownerKey];
    if (initialNode is _AsyncNode) {
      final initialProv = container._providers[_ownerKey];
      if (initialProv is! AsyncProvider) {
        throw StateError('ref.emit can only be used inside AsyncProvider.');
      }
      if (!_isBuild) {
        initialNode._sub?.cancel();
        late final StreamSubscription<T> sub;
        sub = stream.listen(
          (data) {
            final curContainer = container;
            final curNode = curContainer._nodes[_ownerKey];
            final curProv = curContainer._providers[_ownerKey];
            if (_callCancelled ||
                curContainer._isDisposed ||
                curContainer._epoch != _containerEpoch ||
                curNode is! _AsyncNode ||
                curNode._disposed ||
                curNode._controller.isClosed ||
                curProv is! AsyncProvider ||
                !identical(curNode._sub, sub)) {
              return;
            }
            curNode.state = curProv.makeData(data);
          },
          onError: (Object e, StackTrace st) {
            final curContainer = container;
            final curNode = curContainer._nodes[_ownerKey];
            final curProv = curContainer._providers[_ownerKey];
            if (_callCancelled ||
                curContainer._isDisposed ||
                curContainer._epoch != _containerEpoch ||
                curNode is! _AsyncNode ||
                curNode._disposed ||
                curNode._controller.isClosed ||
                curProv is! AsyncProvider ||
                !identical(curNode._sub, sub)) {
              return;
            }
            final curState = curNode.state;
            final hasPrev = curState is AsyncValue && curState.hasValue;
            final prev = hasPrev ? curState.valueOrNull : null;
            final dyn = hasPrev
                ? (curProv as dynamic).makeError(e, st, prev)
                : curProv.makeError(e, st);
            curNode.state = dyn;
            curContainer._notifyDidFail(curProv, e, st);
          },
          cancelOnError: false,
        );
        initialNode._sub = sub;
        _callEmitSub = sub;
        return;
      }
      final expectedBuildId = initialNode._buildId;
      final expectedEpoch = _containerEpoch;
      // 既存の購読をキャンセルして差し替え
      initialNode._sub?.cancel();
      late final StreamSubscription<T> sub;
      sub = stream.listen(
        (data) {
          if (container._isDisposed ||
              container._epoch != expectedEpoch ||
              initialNode._disposed ||
              initialNode._controller.isClosed ||
              !identical(initialNode._sub, sub) ||
              initialNode._buildId != expectedBuildId ||
              (_isBuild && !_lifecycle.mounted)) {
            return;
          }
          final dyn = initialProv.makeData(data);
          initialNode.state = dyn;
        },
        onError: (Object e, StackTrace st) {
          if (container._isDisposed ||
              container._epoch != expectedEpoch ||
              initialNode._disposed ||
              initialNode._controller.isClosed ||
              !identical(initialNode._sub, sub) ||
              initialNode._buildId != expectedBuildId ||
              (_isBuild && !_lifecycle.mounted)) {
            return;
          }
          final curState = initialNode.state;
          final hasPrev = curState is AsyncValue && curState.hasValue;
          final prev = hasPrev ? curState.valueOrNull : null;
          final dyn = hasPrev
              ? (initialProv as dynamic).makeError(e, st, prev)
              : initialProv.makeError(e, st);
          initialNode.state = dyn;
          container._notifyDidFail(initialProv, e, st);
        },
        cancelOnError: false,
      );
      initialNode._sub = sub;
    } else {
      throw StateError('ref.emit can only be used inside AsyncProvider.');
    }
  }

  // ---- Mutation execution (sugar) ----
  Future<R> invoke<R, S>(Call<R, S> call) =>
      _effectiveActionContainer.invoke(call);

  // ---- cache helpers ----
  T? cache<T>(Object key) {
    if (container._isDisposed || container._epoch != _containerEpoch) {
      return null;
    }
    return container._cache[key] as T?;
  }

  void cacheSet<T>(Object key, T value) {
    if (!mounted || isCancelled) return;
    final p = _probe;
    if (p != null && p.isActive && !p.cacheUndoLog.containsKey(key)) {
      p.cacheUndoLog[key] = (
        container._cache.containsKey(key),
        container._cache[key],
      );
    } else if (!_isBuild &&
        _invokingContainer != null &&
        !identical(_invokingContainer, container)) {
      final undo = _callCacheUndoLog ??=
          <Object, (bool existed, Object? previousValue)>{};
      if (!undo.containsKey(key)) {
        undo[key] = (
          container._cache.containsKey(key),
          container._cache[key],
        );
      }
      (_callCacheWrites ??= <Object, Object?>{})[key] = value;
    }
    container._cache[key] = value;
  }

  // ---- Scope access ----
  T scope<T>(Scope<T> s) {
    final p = _probe;
    if (p != null && p.isActive) {
      if (p.isAsyncInFlight &&
          p.allDescendantsDisposed &&
          _hasNoExternalProbeRetainers(container._nodes[_ownerKey])) {
        p.localizedToChild = true;
        throw const _LocalizeToChildSignal();
      }
      if (p.isScopeOverriddenBelowAncestor(s)) {
        _buildDeps?.scopeDeps.add(s);
        if (!p.isAsyncInFlight) {
          container._scopeDependencies
              .putIfAbsent(_ownerKey, () => <Scope<dynamic>>{})
              .add(s);
          if (container._nodes.containsKey(_ownerKey)) {
            container._notifyChildMigrationCheck(_ownerKey);
          }
          p.localizedToChild = true;
          throw const _LocalizeToChildSignal();
        }
        p.localizedToChild = true;
        final buildDeps = _buildDeps;
        if (buildDeps != null) {
          container._scopeDependencies[_ownerKey] =
              Set<Scope<dynamic>>.of(buildDeps.scopeDeps);
        } else {
          container._scopeDependencies
              .putIfAbsent(_ownerKey, () => <Scope<dynamic>>{})
              .add(s);
        }
        container._notifyChildMigrationCheck(_ownerKey);
        for (final desc in p._descendants) {
          if (!desc._isDisposed) {
            final targetOwner = desc._ownerContainerFor(p.originProvider);
            if (!identical(targetOwner, container)) {
              final childNode = targetOwner._ensureNode(p.originProvider);
              childNode.scheduleDisposeIfNeeded(targetOwner);
            }
          }
        }
        if (_hasNoExternalProbeRetainers(container._nodes[_ownerKey])) {
          throw const _LocalizeToChildSignal();
        }
      }
    }
    _checkCallMigrationForScope(s);
    if (!_isBuild && (isCancelled || !mounted)) {
      if (container._isDisposed || !container._hasScopeInHierarchy(s)) {
        final err = _callCancelError;
        if (err is CancelledMutation) throw err;
        throw CancelledMutation('scope read after cancelled');
      }
    }
    _buildDeps?.scopeDeps.add(s);
    _syncPostAwaitDependenciesIfNeeded();
    return container.getScope(s);
  }

  // ---- invalidate / refresh (sugar) ----
  void invalidate<S>(ProviderBase<S> provider, {bool keepPrevious = true}) =>
      _effectiveActionContainer.invalidate(
        provider,
        keepPrevious: keepPrevious,
      );

  T refresh<T>(Provider<T> provider) =>
      _effectiveActionContainer.refresh(provider);

  Future<T> refreshValue<T>(
    AsyncProvider<T> provider, {
    bool keepPrevious = true,
  }) => _effectiveActionContainer.refreshValue(
    provider,
    keepPrevious: keepPrevious,
  );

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
        if (_tokenContainer != null &&
            !identical(_tokenContainer, container) &&
            !_tokenContainer!._isDisposed) {
          _registeredTokenResetCleanup = true;
          _tokenContainer!._resetCleanups.add(_disposeCallScope);
        }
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
    if (!_isBuild &&
        _invokingContainer != null &&
        !identical(_invokingContainer, container)) {
      final migratable = _MigratableKeepAliveLink(
        container._keepAlive(_ownerKey),
      );
      (_callKeepLinks ??= <_MigratableKeepAliveLink>[]).add(migratable);
      return KeepAliveLink._(() {
        _callKeepLinks?.remove(migratable);
        migratable.close();
      });
    }
    final link = container._keepAlive(_ownerKey, isBuild: _isBuild);
    if (_isBuild) {
      (_buildKeepLinks ??= <KeepAliveLink>[]).add(link);
      final ownerNode = container._nodes[_ownerKey];
      if (ownerNode is _AsyncNode && !link._closed) {
        ownerNode._committedBuildKeepLinks.add(link);
      }
      final p = _probe;
      if (p != null && p.isActive) {
        p.probeKeepLinks.add(link);
      }
    }
    return link;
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
