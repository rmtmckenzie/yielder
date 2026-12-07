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
  AsyncSlot({this.concurrency = AsyncConcurrency.restartable});

  /// Strategy used when [run] is called while another task is already running.
  final AsyncConcurrency concurrency;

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
      setState(() => _state = AsyncData<T>(result));
    } catch (error, stackTrace) {
      if (disposed || id != _callId || token.isCancelled) return;
      _isRunning = false;
      if (identical(_activeToken, token)) _activeToken = null;
      setState(() => _state = AsyncError<T>(error, stackTrace));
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
        setState(() => _state = AsyncData<T>(data));
      },
      onError: (Object error, StackTrace stackTrace) {
        if (disposed || id != _callId) return;
        setState(() => _state = AsyncError<T>(error, stackTrace));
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

  void _transitionToLoading(int id) {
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
  }

  void _cancelStream() {
    final sub = _streamSub;
    _streamSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
  }

  @override
  void _onDispose() {
    cancel();
  }
}

/// An explicit, keyed pool of [AsyncSlot]s for managing concurrent per-ID
/// async tasks or streams (such as attachment uploads or per-entity queries).
///
/// Widgets can listen to an individual key via `yield listen(pool.slot(id))`
/// or listen to the pool itself to react when keys are added, evicted, or
/// cleared.
class AsyncPool<K, T> extends YieldState {
  AsyncPool({this.concurrency = AsyncConcurrency.restartable});

  /// Default concurrency strategy for slots created in this pool.
  final AsyncConcurrency concurrency;

  final Map<K, AsyncSlot<T>> _slots = <K, AsyncSlot<T>>{};

  /// Currently tracked keys in this pool.
  Iterable<K> get keys => _slots.keys;

  /// Whether a slot currently exists for [key].
  bool containsKey(K key) => _slots.containsKey(key);

  /// Returns the [AsyncSlot] for [key], creating it lazily if absent.
  AsyncSlot<T> slot(K key) {
    final existing = _slots[key];
    if (existing != null) return existing;
    final created = AsyncSlot<T>(concurrency: concurrency);
    _slots[key] = created;
    if (!disposed) {
      _bumpAndPropagate();
    }
    return created;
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
  void _onDispose() {
    final all = _slots.values.toList(growable: false);
    _slots.clear();
    for (final s in all) {
      s.dispose();
    }
  }
}
