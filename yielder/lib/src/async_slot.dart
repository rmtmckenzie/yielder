part of '../yielder.dart';

/// Lightweight cancellation token passed to [AsyncSlot.run], [AsyncPool.run],
/// and [Provide.asyncComputed].
///
/// Automatically cancelled when a newer `restartable` invocation starts, when
/// `cancel()` is called, or when the owning slot/scope is disposed.
class CancelToken {
  bool _isCancelled = false;
  Completer<void>? _completer;
  List<VoidCallback>? _callbacks;

  /// Whether cancellation has been requested.
  bool get isCancelled => _isCancelled;

  /// Completes when cancellation is requested (or immediately if already
  /// cancelled).
  Future<void> get whenCancelled {
    if (_isCancelled) return Future<void>.value();
    return (_completer ??= Completer<void>()).future;
  }

  /// Registers [callback] to run when this token is cancelled (or immediately
  /// if already cancelled).
  void onCancel(VoidCallback callback) {
    if (_isCancelled) {
      callback();
      return;
    }
    (_callbacks ??= <VoidCallback>[]).add(callback);
  }

  void _cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final cbs = _callbacks;
    _callbacks = null;
    if (cbs != null) {
      for (final cb in cbs) {
        try {
          cb();
        } catch (_) {}
      }
    }
    final completer = _completer;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }
}

/// Concurrency strategy for [AsyncSlot] and [AsyncPool] when [AsyncSlot.run]
/// is invoked while a previous task is still in-flight.
enum AsyncConcurrency {
  /// Cancels the previous [CancelToken], discards its late result, and starts
  /// the new task immediately (default).
  restartable,

  /// Ignores new [AsyncSlot.run] calls while a task is already in-flight.
  droppable,

  /// Lets the active task finish and runs at most one queued follow-up task
  /// (the latest one) immediately afterward — ideal for sync pulls.
  coalesce,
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

/// A [YieldState] managing an [AsyncState] with built-in cancellation,
/// concurrency control, stream binding, and disposal protection.
///
/// Implements [ValueListenable] so it can be combined directly with [Computed]
/// and Dart 3 Record `.computed(...)` extensions.
class AsyncSlot<T> extends YieldState
    implements ValueListenable<AsyncState<T>> {
  AsyncSlot({
    this.concurrency = AsyncConcurrency.restartable,
    this.debugLabel,
  });

  /// Strategy used when [run] is called while another task is already running.
  final AsyncConcurrency concurrency;

  /// Optional label shown in debug diagnostics and [YieldObserver] logs.
  final String? debugLabel;

  AsyncState<T> _state = AsyncLoading<T>();
  int _callId = 0;
  bool _isRunning = false;
  CancelToken? _activeToken;
  StreamSubscription<T>? _streamSub;
  Future<T> Function(CancelToken token)? _queuedTask;

  /// The current asynchronous state.
  AsyncState<T> get state => _state;

  @override
  AsyncState<T> get value => _state;

  /// Whether a `run(...)` task is currently in-flight.
  bool get isRunning => _isRunning;

  /// Executes [task], passing a [CancelToken] that is cancelled if a newer
  /// `restartable` call starts, if [cancel] is called, or if this slot is
  /// disposed.
  Future<void> run(Future<T> Function(CancelToken token) task) async {
    if (disposed) return;

    if (_isRunning) {
      switch (concurrency) {
        case AsyncConcurrency.droppable:
          return;
        case AsyncConcurrency.coalesce:
          _queuedTask = task;
          return;
        case AsyncConcurrency.restartable:
          _activeToken?._cancel();
          _activeToken = null;
      }
    }

    _cancelStream();
    final id = ++_callId;
    final token = CancelToken();
    _activeToken = token;
    _isRunning = true;

    _transitionToLoading(id);

    try {
      final result = await task(token);
      if (disposed || id != _callId || token.isCancelled) return;
      _isRunning = false;
      if (identical(_activeToken, token)) _activeToken = null;
      _emitAsyncState(AsyncData<T>(result));
    } catch (error, stackTrace) {
      if (disposed || id != _callId || token.isCancelled) return;
      _isRunning = false;
      if (identical(_activeToken, token)) _activeToken = null;
      _emitAsyncState(AsyncError<T>(error, stackTrace));
    } finally {
      if (id == _callId) {
        _isRunning = false;
        if (identical(_activeToken, token)) _activeToken = null;
      }
    }

    if (!disposed && _queuedTask != null && id == _callId) {
      final nextTask = _queuedTask!;
      _queuedTask = null;
      await run(nextTask);
    }
  }

  /// Subscribes this slot to [stream], cancelling any active `run` token or
  /// prior stream subscription and transitioning to [AsyncLoading] (preserving
  /// any prior [AsyncData.value] in [AsyncLoading.previous]).
  void bindStream(Stream<T> stream) {
    if (disposed) return;
    _activeToken?._cancel();
    _activeToken = null;
    _queuedTask = null;
    _isRunning = false;
    _cancelStream();

    final id = ++_callId;
    _transitionToLoading(id);

    _streamSub = stream.listen(
      (data) {
        if (disposed || id != _callId) return;
        _emitAsyncState(AsyncData<T>(data));
      },
      onError: (Object error, StackTrace stackTrace) {
        if (disposed || id != _callId) return;
        _emitAsyncState(AsyncError<T>(error, stackTrace));
      },
    );
  }

  /// Cancels any active [CancelToken], queued coalesce task, or bound stream
  /// subscription without disposing this slot.
  void cancel() {
    _callId++;
    _isRunning = false;
    _queuedTask = null;
    _activeToken?._cancel();
    _activeToken = null;
    _cancelStream();
  }

  void _emitAsyncState(AsyncState<T> next) {
    if (disposed) return;
    final previous = _state;
    _state = next;
    final obs = _observer;
    if (obs != null) {
      obs.onAsyncChange<T>(this, previous, next);
      if (next is AsyncError<T>) {
        obs.onError(this, next.error, next.stackTrace);
      }
    }
    _bumpAndPropagate();
  }

  void _transitionToLoading(int id) {
    final previous = switch (_state) {
      AsyncData(:final value) => value,
      AsyncLoading(:final previous) => previous,
      AsyncError() => null,
    };

    final alreadyMatchingLoading =
        _state is AsyncLoading<T> && previous == null;
    if (!alreadyMatchingLoading) {
      final prevState = _state;
      final nextState = AsyncLoading<T>(previous: previous);
      _state = nextState;
      _observer?.onAsyncChange<T>(this, prevState, nextState);
      Future<void>.microtask(() {
        if (!disposed && id == _callId && _state is AsyncLoading<T>) {
          _bumpAndPropagate();
        }
      });
    }
  }

  void _cancelStream() {
    final sub = _streamSub;
    _streamSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }

  @override
  Object? toSnapshot() => _describeAsyncState(_state);

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      if (debugLabel != null) {
        properties.add(StringProperty('debugLabel', debugLabel));
      }
      properties.add(
        StringProperty('state', _describeAsyncState(_state)),
      );
      properties.add(
        FlagProperty('isRunning', value: _isRunning, ifTrue: 'running'),
      );
    }
  }

  @override
  void _onDispose() {
    cancel();
  }
}

final class _PooledAsyncSlot<T> extends AsyncSlot<T> {
  _PooledAsyncSlot({
    required super.concurrency,
    super.debugLabel,
    required this.onHasListenersChanged,
  });

  final void Function(bool hasListeners) onHasListenersChanged;

  @override
  void addListener(VoidCallback listener) {
    final had = hasListeners;
    super.addListener(listener);
    if (!had && hasListeners) {
      onHasListenersChanged(true);
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    final had = hasListeners;
    super.removeListener(listener);
    if (had && !hasListeners) {
      onHasListenersChanged(false);
    }
  }
}

/// An explicit, keyed pool of [AsyncSlot]s for managing concurrent per-ID
/// async tasks or streams (such as attachment uploads or per-entity queries).
///
/// Widgets can listen to an individual key via `yield listen(pool.slot(id))`
/// or listen to the pool itself to react when keys are added, evicted, or
/// cleared.
///
/// Optional eviction policies:
/// - [autoEvict]: evicts a key's slot after its last listener detaches (either
///   on a microtask or after [keepAlive]).
/// - [maxEntries]: caps the pool size using LRU eviction of inactive slots.
class AsyncPool<K, T> extends YieldState {
  AsyncPool({
    this.concurrency = AsyncConcurrency.restartable,
    this.autoEvict = false,
    this.keepAlive,
    this.maxEntries,
    this.debugLabel,
  }) : assert(maxEntries == null || maxEntries > 0, 'maxEntries must be > 0');

  /// Default concurrency strategy for slots created in this pool.
  final AsyncConcurrency concurrency;

  /// When `true`, evicts a slot after its last listener detaches (following an
  /// optional [keepAlive] grace period).
  final bool autoEvict;

  /// Optional grace period before an unsubscribed slot is evicted when
  /// [autoEvict] is `true`.
  final Duration? keepAlive;

  /// Optional maximum number of cached slots. When exceeded, the least-recently
  /// used inactive slot (with no active listeners) is evicted.
  final int? maxEntries;

  /// Optional label shown in debug diagnostics and [YieldObserver] logs.
  final String? debugLabel;

  final Map<K, _PooledAsyncSlot<T>> _slots = <K, _PooledAsyncSlot<T>>{};
  final Map<K, Timer> _evictionTimers = <K, Timer>{};
  final Set<K> _hadListeners = <K>{};

  /// Currently tracked keys in this pool.
  Iterable<K> get keys => _slots.keys;

  /// Whether a slot currently exists for [key].
  bool containsKey(K key) => _slots.containsKey(key);

  /// Returns the [AsyncSlot] for [key], creating it lazily if absent.
  AsyncSlot<T> slot(K key) {
    final existing = _slots[key];
    if (existing != null) {
      _touch(key, existing);
      return existing;
    }
    late final _PooledAsyncSlot<T> created;
    created = _PooledAsyncSlot<T>(
      concurrency: concurrency,
      debugLabel: debugLabel == null ? '$key' : '$debugLabel[$key]',
      onHasListenersChanged: (hasNow) =>
          _onSlotListenersChanged(key, created, hasNow),
    );
    final obs = _observer;
    if (obs != null) {
      created._attachObserver(obs);
    }
    _slots[key] = created;
    _enforceMaxEntries(keepKey: key);
    if (!disposed) {
      _bumpAndPropagate();
    }
    return created;
  }

  void _touch(K key, _PooledAsyncSlot<T> slot) {
    if (maxEntries == null) return;
    _slots.remove(key);
    _slots[key] = slot;
  }

  void _onSlotListenersChanged(
    K key,
    _PooledAsyncSlot<T> slot,
    bool hasNow,
  ) {
    if (disposed) return;
    if (hasNow) {
      _hadListeners.add(key);
      _evictionTimers.remove(key)?.cancel();
      return;
    }
    if (!autoEvict || !_hadListeners.contains(key)) return;
    if (!identical(_slots[key], slot)) return;

    final delay = keepAlive;
    if (delay == null || delay <= Duration.zero) {
      Future<void>.microtask(() {
        if (!disposed && identical(_slots[key], slot) && !slot.hasListeners) {
          evict(key);
        }
      });
    } else {
      _evictionTimers.remove(key)?.cancel();
      _evictionTimers[key] = Timer(delay, () {
        _evictionTimers.remove(key);
        if (!disposed && identical(_slots[key], slot) && !slot.hasListeners) {
          evict(key);
        }
      });
    }
  }

  void _enforceMaxEntries({K? keepKey}) {
    final limit = maxEntries;
    if (limit == null) return;
    while (_slots.length > limit) {
      K? victim;
      for (final entry in _slots.entries) {
        if (entry.key == keepKey) continue;
        if (!entry.value.hasListeners) {
          victim = entry.key;
          break;
        }
      }
      if (victim == null) break;
      _evictionTimers.remove(victim)?.cancel();
      _hadListeners.remove(victim);
      _slots.remove(victim)?.dispose();
    }
  }

  /// Returns the current [AsyncState] for [key], or `null` if no slot exists.
  AsyncState<T>? stateOf(K key) => _slots[key]?.state;

  /// Runs [task] in the slot for [key], creating the slot if absent.
  Future<void> run(K key, Future<T> Function(CancelToken token) task) {
    if (disposed) return Future<void>.value();
    return slot(key).run(task);
  }

  /// Binds [stream] to the slot for [key], creating the slot if absent.
  void bindStream(K key, Stream<T> stream) {
    if (disposed) return;
    slot(key).bindStream(stream);
  }

  /// Cancels any active task or stream in the slot for [key] without evicting
  /// it.
  void cancel(K key) => _slots[key]?.cancel();

  /// Cancels, disposes, and removes the slot for [key].
  void evict(K key) {
    _evictionTimers.remove(key)?.cancel();
    _hadListeners.remove(key);
    final removed = _slots.remove(key);
    if (removed != null) {
      removed.dispose();
      if (!disposed) {
        _bumpAndPropagate();
      }
    }
  }

  /// Cancels, disposes, and removes all slots in this pool.
  void clear() {
    for (final timer in _evictionTimers.values) {
      timer.cancel();
    }
    _evictionTimers.clear();
    _hadListeners.clear();
    if (_slots.isEmpty) return;
    final all = _slots.values.toList(growable: false);
    _slots.clear();
    for (final s in all) {
      s.dispose();
    }
    if (!disposed) {
      _bumpAndPropagate();
    }
  }

  @override
  void _onObserverAttached(YieldObserver? observer) {
    for (final slot in _slots.values) {
      slot._attachObserver(observer);
    }
  }

  @override
  Object? toSnapshot() => <String, Object?>{
        for (final entry in _slots.entries)
          '${entry.key}': _describeAsyncState(entry.value.state),
      };

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      if (debugLabel != null) {
        properties.add(StringProperty('debugLabel', debugLabel));
      }
      properties.add(IntProperty('slotCount', _slots.length));
      if (autoEvict) {
        properties.add(FlagProperty('autoEvict', value: true, ifTrue: 'autoEvict'));
      }
      if (keepAlive != null) {
        properties.add(DiagnosticsProperty<Duration>('keepAlive', keepAlive));
      }
      if (maxEntries != null) {
        properties.add(IntProperty('maxEntries', maxEntries));
      }
      if (_slots.isNotEmpty) {
        properties.add(IterableProperty<K>('keys', _slots.keys));
      }
    }
  }

  @override
  void _onDispose() {
    for (final timer in _evictionTimers.values) {
      timer.cancel();
    }
    _evictionTimers.clear();
    _hadListeners.clear();
    final all = _slots.values.toList(growable: false);
    _slots.clear();
    for (final s in all) {
      s.dispose();
    }
  }
}
