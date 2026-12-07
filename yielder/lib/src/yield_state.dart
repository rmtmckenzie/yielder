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
}

/// Base class for reactive state objects managed by [provide], [YieldScope],
/// or [YieldContainer].
abstract class YieldState extends ChangeNotifier with _ReactiveNode {
  bool _disposed = false;

  /// Whether [dispose] has been called on this state object.
  bool get disposed => _disposed;

  /// Optional generator invoked once when this state is mounted via [provide],
  /// [Provide.create], or [YieldContainer.provide].
  Iterable<YieldItem> setup(YieldReader scope) sync* {}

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
  @protected
  void setState([VoidCallback? fn]) {
    if (_disposed) return;
    fn?.call();
    _bumpAndPropagate();
  }

  @override
  void _flushNotification() {
    if (_disposed) return;
    super._flushNotification();
  }

  /// Internal cleanup hook for built-in [YieldState] subclasses such as
  /// [AsyncSlot] and [AsyncPool]. External subclasses should register cleanup
  /// via `yield onDispose(...)` in [setup].
  void _onDispose() {}

  @override
  @nonVirtual
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _onDispose();
    super.dispose();
  }
}

/// Standalone, widget-free [YieldReader] container for mounting and testing
/// [YieldState]s (including cross-state `effect` reactions and LIFO `onDispose`
/// cleanup) without pumping a Flutter widget tree.
class YieldContainer implements YieldReader, _ScopeLookup {
  YieldContainer({YieldContainer? parent}) : _parent = parent;

  final YieldContainer? _parent;
  final Map<(Type, Object?), Object> _provided = <(Type, Object?), Object>{};
  final List<VoidCallback> _unsubscribers = <VoidCallback>[];
  final List<VoidCallback> _disposers = <VoidCallback>[];
  bool _disposed = false;

  /// Whether [dispose] has been called on this container.
  bool get disposed => _disposed;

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
    final cell = _ScopedAsyncComputed<T>(this, compute);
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

  /// Unsubscribes all listeners and runs registered disposers in LIFO order.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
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
      _disposers.add(value.dispose);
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
        final cell = item._createCell(this);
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
