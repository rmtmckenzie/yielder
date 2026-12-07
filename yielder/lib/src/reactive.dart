part of '../yielder.dart';

int _batchDepth = 0;
bool _isFlushing = false;
final Set<_ReactiveNode> _pendingFlush = <_ReactiveNode>{};

/// Groups multiple reactive updates ([YieldValue.value] assignments or
/// [YieldState.setState] calls) into a single push-pull flush.
///
/// Downstream [Computed] nodes and listening widgets/effects are notified at
/// most once when the outermost [batch] completes.
T batch<T>(T Function() fn) {
  _batchDepth++;
  try {
    return fn();
  } finally {
    _batchDepth--;
    if (_batchDepth == 0) {
      _flushPending();
    }
  }
}

void _flushPending() {
  if (_isFlushing) return;
  _isFlushing = true;
  try {
    while (_pendingFlush.isNotEmpty) {
      final current = _pendingFlush.toList(growable: false);
      _pendingFlush.clear();
      for (final node in current) {
        node._flushNotification();
      }
    }
  } finally {
    _isFlushing = false;
  }
}

abstract interface class _DirtyTarget {
  void _markDirty();
  void _markCheck();
}

/// Internal 2-phase push-pull reactive node protocol shared by [YieldValue],
/// [Computed], [YieldState], and scoped computed cells.
mixin _ReactiveNode on ChangeNotifier {
  int _version = 0;
  final Set<_DirtyTarget> _computedDependents = <_DirtyTarget>{};

  void _addComputedDependent(_DirtyTarget dependent) {
    _computedDependents.add(dependent);
  }

  void _removeComputedDependent(_DirtyTarget dependent) {
    _computedDependents.remove(dependent);
  }

  /// Phase 1 (push): increments [_version], marks downstream [Computed] nodes
  /// dirty/check without recomputing them yet, and queues leaf notifications.
  void _bumpAndPropagate() {
    _version++;
    if (_computedDependents.isNotEmpty) {
      for (final dep in _computedDependents.toList(growable: false)) {
        dep._markDirty();
      }
    }
    if (hasListeners) {
      _pendingFlush.add(this);
    }
    if (_batchDepth == 0) {
      _flushPending();
    }
  }

  void _flushNotification() {
    if (hasListeners) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _computedDependents.clear();
    _pendingFlush.remove(this);
    super.dispose();
  }
}

/// A fine-grained reactive value cell implementing [ValueListenable] and
/// participating in `yielder`'s glitch-free push-pull [Computed] graph.
class YieldValue<T> extends ChangeNotifier
    with _ReactiveNode, Diagnosticable
    implements ValueListenable<T> {
  YieldValue(
    T initialValue, {
    bool Function(T previous, T next)? equals,
    this.debugLabel,
  })  : _value = initialValue,
        _equals = equals;

  T _value;
  final bool Function(T previous, T next)? _equals;

  /// Optional label shown in debug diagnostics and [YieldObserver] logs.
  final String? debugLabel;

  YieldObserver? _observer;
  bool _disposed = false;

  /// Whether [dispose] has been called on this value cell.
  bool get disposed => _disposed;

  @override
  T get value => _value;

  set value(T next) {
    if (_disposed) return;
    final eq = _equals;
    final same = eq != null ? eq(_value, next) : _value == next;
    if (same) return;
    final previous = _value;
    _value = next;
    _observer?.onValueChange<T>(this, previous, next);
    _bumpAndPropagate();
  }

  /// Replaces [value] with the result of calling [updater] on the current
  /// value.
  void update(T Function(T current) updater) {
    if (_disposed) return;
    value = updater(_value);
  }

  @override
  void _flushNotification() {
    if (_disposed) return;
    super._flushNotification();
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      if (debugLabel != null) {
        properties.add(StringProperty('debugLabel', debugLabel));
      }
      properties.add(DiagnosticsProperty<T>('value', _value));
      properties.add(
        FlagProperty('disposed', value: _disposed, ifTrue: 'DISPOSED'),
      );
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _observer = null;
    super.dispose();
  }
}

enum _ComputedState { clean, check, dirty }

/// A lazy, memoized, glitch-free derived [ValueListenable] backed by explicit
/// [dependencies].
///
/// - **Lazy attachment**: subscribes to its dependencies only while it has at
///   least one listener or attached downstream [Computed], detaching
///   automatically when no longer observed (preventing leaks without needing
///   manual disposal).
/// - **Glitch-free diamond graphs**: uses 2-phase push-pull evaluation so
///   diamond dependencies recompute at most once per update or [batch].
/// - **Early bailout**: if recomputation produces a value equal to the
///   previous one (via [equals] or `==`), downstream dependents and listeners
///   are not notified.
class Computed<T> extends ChangeNotifier
    with _ReactiveNode, Diagnosticable
    implements ValueListenable<T>, _DirtyTarget {
  Computed(
    Iterable<Listenable> dependencies,
    T Function() compute, {
    bool Function(T previous, T next)? equals,
    this.debugLabel,
  })  : _dependencies = List<Listenable>.unmodifiable(dependencies),
        _compute = compute,
        _equals = equals;

  final List<Listenable> _dependencies;
  final T Function() _compute;
  final bool Function(T previous, T next)? _equals;

  /// Optional label shown in debug diagnostics.
  final String? debugLabel;

  _ComputedState _state = _ComputedState.dirty;
  bool _isAttached = false;
  bool _hasValue = false;
  bool _isComputing = false;
  bool _disposed = false;
  int _lastNotifiedVersion = 0;
  late T _value;
  List<int>? _depVersions;

  /// Whether [dispose] has been called on this computed node.
  bool get disposed => _disposed;

  /// Whether this computed node is currently subscribed to its dependencies.
  bool get isAttached => _isAttached;

  @override
  T get value {
    if (!_isAttached) {
      return _runCompute();
    }
    _recomputeIfNeeded();
    return _value;
  }

  T _runCompute() {
    if (_isComputing) {
      throw StateError(
        'Circular dependency detected while evaluating $runtimeType.',
      );
    }
    _isComputing = true;
    try {
      return _compute();
    } finally {
      _isComputing = false;
    }
  }

  void _attach() {
    if (_isAttached || _disposed) return;
    _isAttached = true;
    _state = _ComputedState.dirty;
    for (final dep in _dependencies) {
      if (dep is _ReactiveNode) {
        dep._addComputedDependent(this);
      } else {
        dep.addListener(_onExternalDepNotify);
      }
    }
    // Establish initial baseline value and dependency versions.
    _recomputeIfNeeded();
    _lastNotifiedVersion = _version;
  }

  void _detach() {
    if (!_isAttached) return;
    _isAttached = false;
    for (final dep in _dependencies) {
      if (dep is _ReactiveNode) {
        dep._removeComputedDependent(this);
      } else {
        dep.removeListener(_onExternalDepNotify);
      }
    }
    _state = _ComputedState.dirty;
    _hasValue = false;
    _depVersions = null;
    _pendingFlush.remove(this);
  }

  void _onExternalDepNotify() {
    if (!_isAttached || _disposed) return;
    batch(() {
      _markDirty();
    });
  }

  @override
  void _markDirty() {
    if (!_isAttached || _disposed) return;
    if (_state != _ComputedState.dirty) {
      _state = _ComputedState.dirty;
      for (final dep in _computedDependents.toList(growable: false)) {
        dep._markCheck();
      }
    }
    if (hasListeners) {
      _pendingFlush.add(this);
    }
  }

  @override
  void _markCheck() {
    if (!_isAttached || _disposed) return;
    if (_state == _ComputedState.clean) {
      _state = _ComputedState.check;
      for (final dep in _computedDependents.toList(growable: false)) {
        dep._markCheck();
      }
    }
    if (hasListeners) {
      _pendingFlush.add(this);
    }
  }

  void _recomputeIfNeeded() {
    if (!_isAttached || _disposed) return;
    if (_state == _ComputedState.clean) return;

    if (_state == _ComputedState.check) {
      var anyChanged = false;
      final savedVersions = _depVersions;
      for (var i = 0; i < _dependencies.length; i++) {
        final dep = _dependencies[i];
        if (dep is Computed<dynamic>) {
          dep._recomputeIfNeeded();
        }
        if (dep is _ReactiveNode) {
          if (savedVersions == null || savedVersions[i] != dep._version) {
            anyChanged = true;
          }
        }
      }
      if (!anyChanged) {
        _state = _ComputedState.clean;
        return;
      }
    } else {
      // Ensure upstream Computed nodes are up-to-date before computing.
      for (final dep in _dependencies) {
        if (dep is Computed<dynamic>) {
          dep._recomputeIfNeeded();
        }
      }
    }

    final next = _runCompute();
    final versions = List<int>.filled(_dependencies.length, 0);
    for (var i = 0; i < _dependencies.length; i++) {
      final dep = _dependencies[i];
      if (dep is _ReactiveNode) {
        versions[i] = dep._version;
      }
    }
    _depVersions = versions;
    _state = _ComputedState.clean;

    if (!_hasValue) {
      _value = next;
      _hasValue = true;
      return;
    }

    final eq = _equals;
    final same = eq != null ? eq(_value, next) : _value == next;
    if (!same) {
      _value = next;
      _version++;
    }
  }

  @override
  void _flushNotification() {
    if (!_isAttached || _disposed || !hasListeners) return;
    _recomputeIfNeeded();
    if (_version != _lastNotifiedVersion) {
      _lastNotifiedVersion = _version;
      notifyListeners();
    }
  }

  @override
  void _addComputedDependent(_DirtyTarget dependent) {
    super._addComputedDependent(dependent);
    if (!_isAttached) {
      _attach();
    }
  }

  @override
  void _removeComputedDependent(_DirtyTarget dependent) {
    super._removeComputedDependent(dependent);
    if (!hasListeners && _computedDependents.isEmpty) {
      _detach();
    }
  }

  @override
  void addListener(VoidCallback listener) {
    if (!_isAttached) {
      _attach();
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners && _computedDependents.isEmpty) {
      _detach();
    }
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      if (debugLabel != null) {
        properties.add(StringProperty('debugLabel', debugLabel));
      }
      properties.add(
        FlagProperty(
          'attached',
          value: _isAttached,
          ifTrue: 'attached',
          ifFalse: 'detached',
        ),
      );
      if (_hasValue) {
        properties.add(DiagnosticsProperty<T>('value', _value));
      }
      properties.add(IntProperty('dependencies', _dependencies.length));
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _detach();
    super.dispose();
  }
}

/// Convenience helpers for boolean [YieldValue]s.
extension BoolYieldValueExt on YieldValue<bool> {
  /// Flips [value] between `true` and `false`.
  void toggle() => value = !value;
}

/// Convenience helpers for integer [YieldValue]s.
extension IntYieldValueExt on YieldValue<int> {
  /// Adds [by] (default `1`) to [value].
  void increment([int by = 1]) => value += by;

  /// Subtracts [by] (default `1`) from [value].
  void decrement([int by = 1]) => value -= by;
}

/// Creates a [Computed] from a list of arbitrary [Listenable] dependencies.
extension ComputedListExt on List<Listenable> {
  Computed<R> computed<R>(
    R Function() compute, {
    bool Function(R previous, R next)? equals,
  }) => Computed<R>(this, compute, equals: equals);
}

/// Creates a [Computed] from a single [ValueListenable], unpacking its value.
extension ComputedValueExt<A> on ValueListenable<A> {
  Computed<R> computed<R>(
    R Function(A a) compute, {
    bool Function(R previous, R next)? equals,
  }) => Computed<R>(<Listenable>[this], () => compute(value), equals: equals);
}

/// Creates a [Computed] from a 2-element Record of [ValueListenable]s.
extension ComputedRecord2Ext<A, B>
    on (ValueListenable<A>, ValueListenable<B>) {
  Computed<R> computed<R>(
    R Function(A a, B b) compute, {
    bool Function(R previous, R next)? equals,
  }) => Computed<R>(
    <Listenable>[$1, $2],
    () => compute($1.value, $2.value),
    equals: equals,
  );
}

/// Creates a [Computed] from a 3-element Record of [ValueListenable]s.
extension ComputedRecord3Ext<A, B, C>
    on (ValueListenable<A>, ValueListenable<B>, ValueListenable<C>) {
  Computed<R> computed<R>(
    R Function(A a, B b, C c) compute, {
    bool Function(R previous, R next)? equals,
  }) => Computed<R>(
    <Listenable>[$1, $2, $3],
    () => compute($1.value, $2.value, $3.value),
    equals: equals,
  );
}

/// Creates a [Computed] from a 4-element Record of [ValueListenable]s.
extension ComputedRecord4Ext<A, B, C, D>
    on (
      ValueListenable<A>,
      ValueListenable<B>,
      ValueListenable<C>,
      ValueListenable<D>,
    ) {
  Computed<R> computed<R>(
    R Function(A a, B b, C c, D d) compute, {
    bool Function(R previous, R next)? equals,
  }) => Computed<R>(
    <Listenable>[$1, $2, $3, $4],
    () => compute($1.value, $2.value, $3.value, $4.value),
    equals: equals,
  );
}
