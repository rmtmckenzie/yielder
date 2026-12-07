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

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Standalone, widget-free [YieldReader] container for mounting and testing
/// [YieldState]s (including cross-state `effect` reactions and LIFO `onDispose`
/// cleanup) without pumping a Flutter widget tree.
class YieldContainer implements YieldReader {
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
    final key = (T, tag);
    final local = _provided[key];
    if (local != null) return local as T;
    return _parent?.maybeRead<T>(tag: tag);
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
      case _EffectItem():
        final listener = item._createListener();
        item.listenable.addListener(listener);
        _unsubscribers.add(() => item.listenable.removeListener(listener));
      case _ProvideItem(:final type, :final value, :final tag, :final managed):
        _mountProvide((type, tag), value, managed: managed);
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

/// Sealed representation of an asynchronous operation's state.
sealed class AsyncState<T> {
  const AsyncState();
}

/// Loading state of an [AsyncSlot].
///
/// When refreshing after a prior [AsyncData], [previous] holds the last
/// resolved value so UIs can render stale-while-revalidate views without
/// losing the previous content.
final class AsyncLoading<T> extends AsyncState<T> {
  const AsyncLoading({this.previous});

  /// The last resolved value before this load started, or `null` on the
  /// initial load or after an error.
  final T? previous;
}

/// Resolved data state of an [AsyncSlot].
final class AsyncData<T> extends AsyncState<T> {
  const AsyncData(this.value);

  /// The resolved value.
  final T value;
}

/// Error state of an [AsyncSlot].
final class AsyncError<T> extends AsyncState<T> {
  const AsyncError(this.error, this.stackTrace);

  /// The thrown error object.
  final Object error;

  /// The stack trace associated with [error].
  final StackTrace stackTrace;
}

/// A [YieldState] managing an [AsyncState] with built-in race-condition and
/// disposal protection.
class AsyncSlot<T> extends YieldState {
  AsyncState<T> _state = AsyncLoading<T>();
  int _callId = 0;

  /// The current asynchronous state.
  AsyncState<T> get state => _state;

  /// Executes [task], transitioning [state] to [AsyncLoading] (preserving any
  /// prior [AsyncData.value] in [AsyncLoading.previous]) and then to
  /// [AsyncData] or [AsyncError] upon completion.
  ///
  /// If [run] is called again before an earlier invocation completes, the
  /// stale result is silently discarded. If this slot is disposed mid-flight,
  /// completion is ignored.
  Future<void> run(Future<T> Function() task) async {
    if (disposed) return;
    final id = ++_callId;
    final previous = switch (_state) {
      AsyncData(:final value) => value,
      AsyncLoading(:final previous) => previous,
      AsyncError() => null,
    };

    final alreadyMatchingLoading =
        _state is AsyncLoading<T> && previous == null;
    if (!alreadyMatchingLoading) {
      _state = AsyncLoading<T>(previous: previous);
      Future<void>.microtask(() {
        if (!disposed && id == _callId && _state is AsyncLoading<T>) {
          _bumpAndPropagate();
        }
      });
    }

    try {
      final result = await task();
      if (disposed || id != _callId) return;
      setState(() => _state = AsyncData<T>(result));
    } catch (error, stackTrace) {
      if (disposed || id != _callId) return;
      setState(() => _state = AsyncError<T>(error, stackTrace));
    }
  }
}
