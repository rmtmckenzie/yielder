part of '../yielder.dart';

/// Scoped observer for lifecycle, state mutation, reactive value, async
/// transition, and error events within a [YieldScope] or [YieldContainer].
///
/// Attach via `YieldScope(observer: ...)` or `YieldContainer(observer: ...)`.
/// Observers are inherited by nested scopes unless `inheritObserver: false` is
/// passed. When no observer is attached, dispatch incurs only a null-check.
abstract class YieldObserver {
  const YieldObserver();

  /// Called when a managed [YieldState] finishes mounting in a scope/container.
  void onMount(YieldState state, {Object? tag}) {}

  /// Called when a managed [YieldState] is disposed on unmount/container
  /// disposal.
  void onDispose(YieldState state, {Object? tag}) {}

  /// Called when [YieldState.setState] runs, with an optional [action] label.
  void onStateChange(YieldState state, {String? action}) {}

  /// Called when [YieldStore.emit] updates its value from [previous] to [next].
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) {}

  /// Called when an observed [YieldValue] changes from [previous] to [next].
  void onValueChange<T>(YieldValue<T> value, T previous, T next) {}

  /// Called when an observed [AsyncSlot] transitions from [previous] to [next].
  void onAsyncChange<T>(
    AsyncSlot<T> slot,
    AsyncState<T> previous,
    AsyncState<T> next,
  ) {}

  /// Called when an observed [AsyncSlot] or [Provide.asyncComputed] catches an
  /// error.
  void onError(Object source, Object error, StackTrace stackTrace) {}
}

final class _CompositeYieldObserver extends YieldObserver {
  const _CompositeYieldObserver(this.parent, this.child);

  final YieldObserver parent;
  final YieldObserver child;

  @override
  void onMount(YieldState state, {Object? tag}) {
    parent.onMount(state, tag: tag);
    child.onMount(state, tag: tag);
  }

  @override
  void onDispose(YieldState state, {Object? tag}) {
    parent.onDispose(state, tag: tag);
    child.onDispose(state, tag: tag);
  }

  @override
  void onStateChange(YieldState state, {String? action}) {
    parent.onStateChange(state, action: action);
    child.onStateChange(state, action: action);
  }

  @override
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) {
    parent.onStoreChange<S>(store, previous, next, action: action);
    child.onStoreChange<S>(store, previous, next, action: action);
  }

  @override
  void onValueChange<T>(YieldValue<T> value, T previous, T next) {
    parent.onValueChange<T>(value, previous, next);
    child.onValueChange<T>(value, previous, next);
  }

  @override
  void onAsyncChange<T>(
    AsyncSlot<T> slot,
    AsyncState<T> previous,
    AsyncState<T> next,
  ) {
    parent.onAsyncChange<T>(slot, previous, next);
    child.onAsyncChange<T>(slot, previous, next);
  }

  @override
  void onError(Object source, Object error, StackTrace stackTrace) {
    parent.onError(source, error, stackTrace);
    child.onError(source, error, stackTrace);
  }
}

/// Built-in [YieldObserver] that formats lifecycle, mutation, and error events
/// via [log] (defaulting to [debugPrint]).
///
/// When [debugOnly] is `true` (the default), logging is guarded by [kDebugMode]
/// so release builds emit no log output.
class LoggingYieldObserver extends YieldObserver {
  const LoggingYieldObserver({
    this.log,
    this.debugOnly = true,
  });

  /// Custom log sink; defaults to [debugPrint] when omitted.
  final void Function(String message)? log;

  /// When `true` (default), suppresses output outside [kDebugMode].
  final bool debugOnly;

  void _emit(String message) {
    if (debugOnly && !kDebugMode) return;
    final sink = log;
    if (sink != null) {
      sink(message);
    } else {
      debugPrint(message);
    }
  }

  @override
  void onMount(YieldState state, {Object? tag}) {
    final tagSuffix = tag == null ? '' : ' (tag: $tag)';
    _emit('[yielder] mount ${state.runtimeType}$tagSuffix');
  }

  @override
  void onDispose(YieldState state, {Object? tag}) {
    final tagSuffix = tag == null ? '' : ' (tag: $tag)';
    _emit('[yielder] dispose ${state.runtimeType}$tagSuffix');
  }

  @override
  void onStateChange(YieldState state, {String? action}) {
    final actionSuffix = action == null ? '' : '.$action';
    _emit('[yielder] state ${state.runtimeType}$actionSuffix');
  }

  @override
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) {
    final actionSuffix = action == null ? '' : '.$action';
    _emit('[yielder] store ${store.runtimeType}$actionSuffix: $previous -> $next');
  }

  @override
  void onValueChange<T>(YieldValue<T> value, T previous, T next) {
    final label = value.debugLabel ?? 'YieldValue<$T>';
    _emit('[yielder] value $label: $previous -> $next');
  }

  @override
  void onAsyncChange<T>(
    AsyncSlot<T> slot,
    AsyncState<T> previous,
    AsyncState<T> next,
  ) {
    final label = slot.debugLabel ?? 'AsyncSlot<$T>';
    _emit('[yielder] async $label: ${_describeAsyncState(previous)} -> ${_describeAsyncState(next)}');
  }

  @override
  void onError(Object source, Object error, StackTrace stackTrace) {
    _emit('[yielder] error in ${source.runtimeType}: $error');
  }
}

String _describeAsyncState<T>(AsyncState<T> state) => switch (state) {
      AsyncLoading(:final previous) =>
        previous == null ? 'loading' : 'loading(previous: $previous)',
      AsyncData(:final value) => 'data($value)',
      AsyncError(:final error) => 'error($error)',
    };

String _formatRegistryKey((Type, Object?) key) {
  final (type, tag) = key;
  if (tag == null) return '$type';
  if (tag is YieldKey) return '$tag';
  return '$type(tag: $tag)';
}

Object? _snapshotEntry(Object raw) {
  if (raw is _ScopedValueCell) {
    final val = raw.currentValue;
    if (val is AsyncState) return _describeAsyncState(val);
    return _snapshotEntry(val);
  }
  if (raw is YieldState) return raw.toSnapshot();
  if (raw is YieldValue) return raw.value;
  if (raw is Computed) return raw.value;
  if (raw is AsyncState) return _describeAsyncState(raw);
  return raw;
}
