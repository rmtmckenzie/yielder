part of '../yielder.dart';

/// Read-only dependency lookup interface passed to [YieldState.setup].
///
/// Implemented by both Flutter widget scopes ([YieldScope] / [YieldWidget])
/// and standalone [YieldContainer]s for widget-free unit testing.
abstract interface class YieldReader {
  /// Returns the nearest provided instance of type [T] (and optional [tag]).
  T read<T extends Object>({Object? tag});

  /// Returns the nearest provided instance of type [T] (and optional [tag]),
  /// or `null` if absent.
  T? maybeRead<T extends Object>({Object? tag});

  /// Returns the nearest provided instance registered under [key].
  T readKey<T extends Object>(YieldKey<T> key);

  /// Returns the nearest provided instance registered under [key], or `null`
  /// if absent.
  T? maybeReadKey<T extends Object>(YieldKey<T> key);
}

/// Base class for reactive state objects managed by [provide], [YieldScope],
/// or [YieldContainer].
abstract class YieldState extends ChangeNotifier
    with _ReactiveNode, Diagnosticable {
  bool _disposed = false;
  YieldObserver? _observer;
  List<VoidCallback>? _ownedDisposers;
  List<Object>? _ownedObservables;
  List<Object>? _debugOwned;

  /// Whether [dispose] has been called on this state object.
  bool get disposed => _disposed;

  /// Optional generator invoked once when this state is mounted via [provide],
  /// [Provide.create], or [YieldContainer.provide].
  Iterable<YieldItem> setup(YieldReader scope) sync* {}

  /// Registers [resource] to be disposed automatically in LIFO order when this
  /// [YieldState] is disposed (even when constructed standalone without
  /// [YieldScope] or [YieldContainer]).
  ///
  /// If [resource] is a [YieldValue], [AsyncSlot], or [YieldState], it also
  /// inherits this state's [YieldObserver] when mounted.
  @protected
  T own<T extends ChangeNotifier>(T resource) {
    (_ownedDisposers ??= <VoidCallback>[]).add(resource.dispose);
    if (kDebugMode) {
      (_debugOwned ??= <Object>[]).add(resource);
    }
    if (resource is YieldValue || resource is YieldState) {
      (_ownedObservables ??= <Object>[]).add(resource);
      final obs = _observer;
      if (obs != null) {
        _propagateObserverTo(resource, obs);
      }
    }
    return resource;
  }

  /// Registers an arbitrary [resource] with a custom [dispose] callback to run
  /// in LIFO order when this [YieldState] is disposed.
  @protected
  T ownWith<T>(T resource, void Function(T resource) dispose) {
    (_ownedDisposers ??= <VoidCallback>[]).add(() => dispose(resource));
    if (kDebugMode && resource != null) {
      (_debugOwned ??= <Object>[]).add(resource);
    }
    return resource;
  }

  void _attachObserver(YieldObserver? observer) {
    _observer = observer;
    final owned = _ownedObservables;
    if (owned != null) {
      for (final item in owned) {
        _propagateObserverTo(item, observer);
      }
    }
    _onObserverAttached(observer);
  }

  void _onObserverAttached(YieldObserver? observer) {}

  static void _propagateObserverTo(Object item, YieldObserver? observer) {
    if (item is YieldValue) {
      item._observer = observer;
    } else if (item is YieldState) {
      item._attachObserver(observer);
    }
  }

  /// Attaches [callback] to [listenable] without rebuilding the hosting scope,
  /// automatically removing the listener on unmount/dispose.
  ///
  /// When [select] is provided, [callback] only runs when the selected value
  /// changes (compared via [equals], or `==` if omitted).
  @protected
  YieldItem effect<R>(
    Listenable listenable,
    VoidCallback callback, {
    R Function()? select,
    bool Function(R previous, R next)? equals,
  }) => _EffectItem<R>(listenable, callback, select: select, equals: equals);

  /// Runs [fn] (if provided) and notifies listeners, unless [disposed] is true.
  ///
  /// Pass an optional [action] label for [YieldObserver.onStateChange] auditing.
  @protected
  void setState([VoidCallback? fn, String? action]) {
    if (_disposed) return;
    fn?.call();
    _observer?.onStateChange(this, action: action);
    _bumpAndPropagate();
  }

  /// Returns a safe, serializable representation of this state for
  /// [YieldContainer.snapshot] / `context.yieldSnapshot()` error reports.
  ///
  /// Defaults to `runtimeType.toString()` so sensitive fields are never exposed
  /// accidentally. Override to return a redacted summary or map.
  Object? toSnapshot() => runtimeType.toString();

  @override
  void _flushNotification() {
    if (_disposed) return;
    super._flushNotification();
  }

  /// Internal cleanup hook for built-in [YieldState] subclasses such as
  /// [AsyncSlot] and [AsyncPool]. External subclasses should register cleanup
  /// via [own], [ownWith], or `yield onDispose(...)` in [setup].
  void _onDispose() {}

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      properties.add(
        FlagProperty(
          'disposed',
          value: _disposed,
          ifTrue: 'DISPOSED',
        ),
      );
      if (_ownedDisposers != null && _ownedDisposers!.isNotEmpty) {
        properties.add(
          IntProperty('ownedResources', _ownedDisposers!.length),
        );
      }
    }
  }

  @override
  @nonVirtual
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final owned = _ownedDisposers;
    _ownedDisposers = null;
    if (owned != null) {
      for (var i = owned.length - 1; i >= 0; i--) {
        owned[i]();
      }
    }
    _ownedObservables = null;
    _debugOwned = null;
    _onDispose();
    _observer = null;
    super.dispose();
  }
}

/// Thin immutable-state [YieldState] subclass implementing [ValueListenable].
///
/// Updates are emitted via [emit] with `==` (or custom [equals]) bailout and
/// structured `previous -> next` reporting to [YieldObserver.onStoreChange].
abstract class YieldStore<S> extends YieldState
    implements ValueListenable<S> {
  YieldStore(this._value);

  S _value;

  @override
  S get value => _value;

  /// Replaces [value] with [next] and notifies listeners if [equals] returns
  /// `false`.
  @protected
  void emit(S next, {String? action}) {
    if (disposed) return;
    if (equals(_value, next)) return;
    final previous = _value;
    _value = next;
    _observer?.onStoreChange<S>(this, previous, next, action: action);
    _bumpAndPropagate();
  }

  /// Compares [previous] and [next] to determine whether [emit] should notify
  /// listeners. Defaults to `==`.
  @protected
  bool equals(S previous, S next) => previous == next;

  @override
  Object? toSnapshot() => _value;

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      properties.add(DiagnosticsProperty<S>('value', _value));
    }
  }
}

/// Standalone, widget-free [YieldReader] container for mounting and testing
/// [YieldState]s (including cross-state `effect` reactions and LIFO `onDispose`
/// cleanup) without pumping a Flutter widget tree.
class YieldContainer implements YieldReader, _ScopeLookup {
  YieldContainer({
    YieldContainer? parent,
    YieldObserver? observer,
    bool inheritObserver = true,
    this.debugLabel,
  })  : _parent = parent,
        _observer = _resolveObserver(
          inheritObserver ? parent?._observer : null,
          observer,
        ) {
    if (kDebugMode) {
      _DevToolsBridge.registerScope(
        owner: this,
        parentOwner: _parent,
        label: debugLabel ?? 'YieldContainer',
        kind: 'YieldContainer',
        provided: _provided,
      );
    }
  }

  /// Optional label shown in DevTools and debug diagnostics.
  final String? debugLabel;

  final YieldContainer? _parent;
  final YieldObserver? _observer;
  final Map<(Type, Object?), Object> _provided = <(Type, Object?), Object>{};
  final List<VoidCallback> _unsubscribers = <VoidCallback>[];
  final List<VoidCallback> _disposers = <VoidCallback>[];
  bool _disposed = false;

  YieldObserver? get _effectiveObserver => kDebugMode
      ? _resolveObserver(_DevToolsBridge.observer, _observer)
      : _observer;

  static YieldObserver? _resolveObserver(
    YieldObserver? parent,
    YieldObserver? local,
  ) {
    if (parent == null) return local;
    if (local == null) return parent;
    return _CompositeYieldObserver(parent, local);
  }

  /// Whether [dispose] has been called on this container.
  bool get disposed => _disposed;

  /// Mounts a reusable widget-free `sync*` generator [setup] into this
  /// container, running all yielded directives (`provide`, `provideValue`,
  /// `provideComputed`, `provideAsyncComputed`, `onDispose`, `onDisposeAll`,
  /// `sideEffect`) with partial-setup error rollback.
  void mount(Iterable<YieldItem> Function(YieldReader scope) setup) {
    _assertNotDisposed();
    final unsubStart = _unsubscribers.length;
    final disposerStart = _disposers.length;
    final providedBefore = _provided.keys.toSet();
    try {
      for (final item in setup(this)) {
        _processItem(item);
      }
    } catch (_) {
      for (var i = _unsubscribers.length - 1; i >= unsubStart; i--) {
        try {
          _unsubscribers[i]();
        } catch (_) {}
      }
      _unsubscribers.removeRange(unsubStart, _unsubscribers.length);
      for (var i = _disposers.length - 1; i >= disposerStart; i--) {
        try {
          _disposers[i]();
        } catch (_) {}
      }
      _disposers.removeRange(disposerStart, _disposers.length);
      _provided.removeWhere((k, _) => !providedBefore.contains(k));
      rethrow;
    }
  }

  /// Registers [value] under `(T, tag)`. If [value] is a [YieldState], runs
  /// its [YieldState.setup] and schedules [YieldState.dispose] on [dispose].
  T provide<T extends Object>(T value, {Object? tag}) {
    _assertNotDisposed();
    final key = (T == Object ? value.runtimeType : T, tag);
    _mountProvide(key, value, managed: true);
    return value;
  }

  /// Registers [value] under `(T, tag)` without running setup or disposal.
  T provideValue<T extends Object>(T value, {Object? tag}) {
    _assertNotDisposed();
    final key = (T == Object ? value.runtimeType : T, tag);
    _mountProvide(key, value, managed: false);
    return value;
  }

  /// Registers a derived, glitch-free push-pull computed value under `(T, tag)`.
  void provideComputed<T extends Object>(
    T Function(YieldWatchScope scope) compute, {
    Object? tag,
    bool Function(T previous, T next)? equals,
  }) {
    _assertNotDisposed();
    final key = (T, tag);
    assert(
      !_provided.containsKey(key),
      'Duplicate provider for $T${tag == null ? '' : ' (tag: $tag)'} '
      'in YieldContainer.',
    );
    final cell = _ScopedComputed<T>(this, compute, equals: equals);
    _disposers.add(cell.dispose);
    _provided[key] = cell;
  }

  /// Registers [value] under [key]. If [value] is a [YieldState], runs its
  /// [YieldState.setup] and schedules [YieldState.dispose] on [dispose].
  T provideKey<T extends Object>(YieldKey<T> key, T value) =>
      provide<T>(value, tag: key);

  /// Registers [value] under [key] without running setup or disposal.
  T provideValueKey<T extends Object>(YieldKey<T> key, T value) =>
      provideValue<T>(value, tag: key);

  /// Registers a derived, glitch-free push-pull computed value under [key].
  void provideComputedKey<T extends Object>(
    YieldKey<T> key,
    T Function(YieldWatchScope scope) compute, {
    bool Function(T previous, T next)? equals,
  }) =>
      provideComputed<T>(compute, tag: key, equals: equals);

  /// Registers an asynchronous derived value under [key].
  void provideAsyncComputedKey<T extends Object>(
    YieldKey<AsyncState<T>> key,
    Future<T> Function(YieldWatchScope scope, CancelToken token) compute,
  ) =>
      provideAsyncComputed<T>(compute, tag: key);

  /// Registers an asynchronous derived value under `(AsyncState<T>, tag)`.
  void provideAsyncComputed<T extends Object>(
    Future<T> Function(YieldWatchScope scope, CancelToken token) compute, {
    Object? tag,
  }) {
    _assertNotDisposed();
    final key = (AsyncState<T>, tag);
    assert(
      !_provided.containsKey(key),
      'Duplicate provider for AsyncState<$T>${tag == null ? '' : ' (tag: $tag)'} '
      'in YieldContainer.',
    );
    final cell = _ScopedAsyncComputed<T>(
      this,
      compute,
      observer: _effectiveObserver,
    );
    _disposers.add(cell.dispose);
    _provided[key] = cell;
  }

  @override
  Object? lookupRaw((Type, Object?) key) {
    final local = _provided[key];
    if (local != null) return local;
    return _parent?.lookupRaw(key);
  }

  @override
  Listenable? lookupListenable((Type, Object?) key) {
    final raw = lookupRaw(key);
    return raw is Listenable ? raw : null;
  }

  @override
  T read<T extends Object>({Object? tag}) {
    final value = maybeRead<T>(tag: tag);
    if (value == null) {
      final tagSuffix = tag == null ? '' : ' (tag: $tag)';
      throw StateError(
        'No provider of type $T$tagSuffix found in YieldContainer.',
      );
    }
    return value;
  }

  @override
  T? maybeRead<T extends Object>({Object? tag}) {
    final raw = lookupRaw((T, tag));
    if (raw == null) return null;
    return (raw is _ScopedValueCell ? raw.currentValue : raw) as T;
  }

  @override
  T readKey<T extends Object>(YieldKey<T> key) => read<T>(tag: key);

  @override
  T? maybeReadKey<T extends Object>(YieldKey<T> key) =>
      maybeRead<T>(tag: key);

  /// Captures an on-demand, JSON-friendly snapshot of all provided entries
  /// from the root parent container down to this container.
  ///
  /// Useful for attaching state context to crash/error reporters (such as
  /// Sentry or Crashlytics) with zero cost unless explicitly invoked.
  Map<String, Object?> snapshot() {
    final result = <String, Object?>{};
    final parent = _parent;
    if (parent != null) {
      result.addAll(parent.snapshot());
    }
    for (final entry in _provided.entries) {
      result[_formatRegistryKey(entry.key)] = _snapshotEntry(entry.value);
    }
    return result;
  }

  /// Unsubscribes all listeners and runs registered disposers in LIFO order.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (kDebugMode) {
      _DevToolsBridge.unregisterScope(this);
    }
    for (final unsub in _unsubscribers.reversed) {
      unsub();
    }
    _unsubscribers.clear();
    for (final disposer in _disposers.reversed) {
      disposer();
    }
    _disposers.clear();
    _provided.clear();
  }

  void _assertNotDisposed() {
    if (_disposed) {
      throw StateError('Cannot use a YieldContainer after dispose().');
    }
  }

  void _mountProvide((Type, Object?) key, Object value, {required bool managed}) {
    assert(
      !_provided.containsKey(key),
      'Duplicate provider for ${key.$1}${key.$2 == null ? '' : ' (tag: ${key.$2})'} '
      'in YieldContainer.',
    );

    if (managed && value is YieldState) {
      final unsubStart = _unsubscribers.length;
      final disposerStart = _disposers.length;
      final obs = _effectiveObserver;
      if (obs != null) {
        value._attachObserver(obs);
      }
      _disposers.add(() {
        obs?.onDispose(value, tag: key.$2);
        value.dispose();
      });
      try {
        for (final item in value.setup(this)) {
          _processItem(item);
        }
      } catch (_) {
        for (var i = _unsubscribers.length - 1; i >= unsubStart; i--) {
          try {
            _unsubscribers[i]();
          } catch (_) {}
        }
        _unsubscribers.removeRange(unsubStart, _unsubscribers.length);
        for (var i = _disposers.length - 1; i >= disposerStart; i--) {
          try {
            _disposers[i]();
          } catch (_) {}
        }
        _disposers.removeRange(disposerStart, _disposers.length);
        rethrow;
      }
      obs?.onMount(value, tag: key.$2);
    }
    _provided[key] = value;
  }

  void _processItem(YieldItem item) {
    switch (item) {
      case _DisposeItem(:final callback):
        _disposers.add(callback);
      case _DisposeAllItem(:final callbacks):
        _disposers.addAll(callbacks);
      case _EffectItem():
        final listener = item._createListener();
        item.listenable.addListener(listener);
        _unsubscribers.add(() => item.listenable.removeListener(listener));
      case _ProvideItem(:final type, :final value, :final tag, :final managed):
        _mountProvide((type, tag), value, managed: managed);
      case _ProvideComputedItem():
        final key = (item.type, item.tag);
        final cell = item._createCell(this);
        _disposers.add(cell.dispose);
        _provided[key] = cell;
      case _ProvideAsyncComputedItem():
        final key = (item.type, item.tag);
        final cell = item._createCell(this, observer: _effectiveObserver);
        _disposers.add(cell.dispose);
        _provided[key] = cell;
      case _ListenItem():
        throw StateError(
          'Cannot yield listen() inside YieldContainer; use effect() in YieldState.setup().',
        );
      case _WidgetDisposeItem():
      case _WidgetEffectItem():
      case _UpdateItem():
      case _BuildItem():
        throw StateError(
          'Widget-only directive ${item.runtimeType} is not supported in YieldContainer.',
        );
    }
  }
}
