part of '../yielder.dart';

/// Callback passed to [YieldWidget.setup] to schedule a rebuild of the element,
/// optionally mutating local state inside [fn] first.
typedef YieldSetState = void Function([VoidCallback? fn]);

/// Base type for all lifecycle, subscription, dependency-injection, and render
/// directives yielded from `setup(...)` generators.
sealed class YieldItem {
  const YieldItem();
}

final class _DisposeItem extends YieldItem {
  const _DisposeItem(this.callback);
  final VoidCallback callback;
}

final class _DisposeAllItem extends YieldItem {
  const _DisposeAllItem(this.callbacks);
  final Iterable<VoidCallback> callbacks;
}

final class _WidgetDisposeItem extends YieldItem {
  const _WidgetDisposeItem(this.callback);
  final void Function(Object widget) callback;
}

final class _ListenItem<R> extends YieldItem {
  const _ListenItem(this.listenable, {this.select, this.equals});
  final Listenable listenable;
  final R Function()? select;
  final bool Function(R previous, R next)? equals;

  VoidCallback _createListener(VoidCallback onChanged) {
    final selector = select;
    if (selector == null) return onChanged;
    final eq = equals;
    var previous = selector();
    return () {
      final next = selector();
      final same = eq != null ? eq(previous, next) : previous == next;
      if (!same) {
        previous = next;
        onChanged();
      }
    };
  }
}

final class _EffectItem<R> extends YieldItem {
  const _EffectItem(
    this.listenable,
    this.callback, {
    this.select,
    this.equals,
  });
  final Listenable listenable;
  final VoidCallback callback;
  final R Function()? select;
  final bool Function(R previous, R next)? equals;

  VoidCallback _createListener() {
    final selector = select;
    if (selector == null) return callback;
    final eq = equals;
    var previous = selector();
    return () {
      final next = selector();
      final same = eq != null ? eq(previous, next) : previous == next;
      if (!same) {
        previous = next;
        callback();
      }
    };
  }
}

final class _WidgetEffectItem<R> extends YieldItem {
  const _WidgetEffectItem(
    this.listenable,
    this.callback, {
    this.select,
    this.equals,
  });
  final Listenable listenable;
  final void Function(Object widget) callback;
  final R Function()? select;
  final bool Function(R previous, R next)? equals;

  VoidCallback _createListener(Object Function() getWidget) {
    final selector = select;
    if (selector == null) return () => callback(getWidget());
    final eq = equals;
    var previous = selector();
    return () {
      final next = selector();
      final same = eq != null ? eq(previous, next) : previous == next;
      if (!same) {
        previous = next;
        callback(getWidget());
      }
    };
  }
}

final class _UpdateItem extends YieldItem {
  const _UpdateItem(this.callback);
  final void Function(Object oldWidget, Object newWidget) callback;
}

final class _ProvideItem extends YieldItem {
  const _ProvideItem(
    this.type,
    this.value, {
    this.tag,
    this.managed = false,
  });
  final Type type;
  final Object value;
  final Object? tag;
  final bool managed;
}

final class _ProvideComputedItem<T extends Object> extends YieldItem {
  const _ProvideComputedItem(
    this.type,
    this.compute, {
    this.tag,
    this.equals,
  });
  final Type type;
  final T Function(YieldWatchScope scope) compute;
  final Object? tag;
  final bool Function(T previous, T next)? equals;

  _ScopedComputed<T> _createCell(_ScopeLookup lookup) =>
      _ScopedComputed<T>(lookup, compute, equals: equals);
}

final class _ProvideAsyncComputedItem<T extends Object> extends YieldItem {
  const _ProvideAsyncComputedItem(
    this.type,
    this.compute, {
    this.tag,
  });
  final Type type;
  final Future<T> Function(YieldWatchScope scope, CancelToken token) compute;
  final Object? tag;

  _ScopedAsyncComputed<T> _createCell(
    _ScopeLookup lookup, {
    YieldObserver? observer,
  }) => _ScopedAsyncComputed<T>(lookup, compute, observer: observer);
}

final class _BuildItem extends YieldItem {
  const _BuildItem(this.builder);
  final Widget Function(BuildContext context, Object widget) builder;
}

/// Registers [callback] to be invoked in reverse (LIFO) order when the owning
/// element unmounts, or if `setup()` throws mid-execution.
YieldItem onDispose(VoidCallback callback) => _DisposeItem(callback);

/// Registers multiple [callbacks] to be invoked in reverse (LIFO) order on
/// unmount or partial-setup failure.
///
/// Equivalent to yielding `onDispose(cb)` for each callback in [callbacks].
YieldItem onDisposeAll(Iterable<VoidCallback> callbacks) =>
    _DisposeAllItem(callbacks);

/// Subscribes the owning element to [listenable] so notifications trigger a
/// rebuild, automatically removing the listener on unmount.
///
/// When [select] is provided, the element only rebuilds when the selected value
/// changes (compared via [equals], or `==` if omitted). Dart 3 records work out
/// of the box for multi-field selection, e.g. `select: () => (s.a, s.b)`.
YieldItem listen<R>(
  Listenable listenable, {
  R Function()? select,
  bool Function(R previous, R next)? equals,
}) => _ListenItem<R>(listenable, select: select, equals: equals);

/// Top-level side-effect directive for [YieldBuilder] (where [YieldWidget.effect]
/// is not in scope). Attaches [callback] to [listenable] without rebuilding and
/// automatically removes it on unmount.
///
/// Inside [YieldWidget] subclasses, use `yield effect(listenable, (widget) => ...)`.
/// Inside [YieldState] subclasses, use `yield effect(listenable, () => ...)`.
YieldItem sideEffect<R>(
  Listenable listenable,
  VoidCallback callback, {
  R Function()? select,
  bool Function(R previous, R next)? equals,
}) => _EffectItem<R>(listenable, callback, select: select, equals: equals);

YieldItem _onUpdateDirective<W>(
  void Function(W oldWidget, W newWidget) callback,
) {
  return _UpdateItem((Object oldWidget, Object newWidget) {
    callback(oldWidget as W, newWidget as W);
  });
}

/// Exposes [value] to descendants keyed by `(T, tag)`.
///
/// If [value] is a [YieldState], its [YieldState.setup] is automatically
/// mounted into the owning element and its [YieldState.dispose] is scheduled
/// on unmount (after its own disposers run in LIFO order).
///
/// Pass [tag] (such as a `String` or `Enum`) to provide multiple distinct
/// instances of the same type [T] within one scope.
YieldItem provide<T extends Object>(T value, {Object? tag}) {
  final key = T == Object ? value.runtimeType : T;
  return _ProvideItem(key, value, tag: tag, managed: true);
}

/// Exposes [value] to descendants keyed by `(T, tag)` without running setup or
/// disposing it on unmount.
YieldItem provideValue<T extends Object>(T value, {Object? tag}) {
  final key = T == Object ? value.runtimeType : T;
  return _ProvideItem(key, value, tag: tag);
}

/// Exposes a derived, glitch-free push-pull computed value keyed by `(T, tag)`.
///
/// Dependencies read via `scope.watch<...>()` inside [compute] are tracked
/// explicitly (with zero ambient globals). Descendants read the latest computed
/// value via `context.watch<T>(tag: tag)` or `context.read<T>(tag: tag)`.
YieldItem provideComputed<T extends Object>(
  T Function(YieldWatchScope scope) compute, {
  Object? tag,
  bool Function(T previous, T next)? equals,
}) => _ProvideComputedItem<T>(T, compute, tag: tag, equals: equals);

/// Exposes an asynchronous derived value keyed by `(AsyncState<T>, tag)`.
///
/// Re-runs [compute] (cancelling the previous [CancelToken]) whenever any
/// synchronously `scope.watch<...>()`-ed dependency changes. Descendants read
/// it via `context.watch<AsyncState<T>>(tag: tag)`.
YieldItem provideAsyncComputed<T extends Object>(
  Future<T> Function(YieldWatchScope scope, CancelToken token) compute, {
  Object? tag,
}) => _ProvideAsyncComputedItem<T>(AsyncState<T>, compute, tag: tag);

/// Exposes [value] to descendants under the compile-time typed [key].
///
/// If [value] is a [YieldState], its [YieldState.setup] is mounted and its
/// [YieldState.dispose] is scheduled on unmount.
YieldItem provideKey<T extends Object>(YieldKey<T> key, T value) =>
    provide<T>(value, tag: key);

/// Exposes [value] to descendants under the compile-time typed [key] without
/// running setup or disposing it on unmount.
YieldItem provideValueKey<T extends Object>(YieldKey<T> key, T value) =>
    provideValue<T>(value, tag: key);

/// Exposes a derived, glitch-free push-pull computed value under [key].
YieldItem provideComputedKey<T extends Object>(
  YieldKey<T> key,
  T Function(YieldWatchScope scope) compute, {
  bool Function(T previous, T next)? equals,
}) => provideComputed<T>(compute, tag: key, equals: equals);

/// Exposes an asynchronous derived value under [key].
YieldItem provideAsyncComputedKey<T extends Object>(
  YieldKey<AsyncState<T>> key,
  Future<T> Function(YieldWatchScope scope, CancelToken token) compute,
) => provideAsyncComputed<T>(compute, tag: key);

/// Registers a repeating render closure that does not depend on widget fields
/// (for example inside [YieldBuilder] or field-less [YieldWidget]s).
Iterable<YieldItem> render(
  Widget Function(BuildContext context) builder,
) sync* {
  yield _BuildItem((BuildContext context, Object _) => builder(context));
}

Iterable<YieldItem> _buildDirective<W>(
  Widget Function(BuildContext context, W widget) builder,
) sync* {
  yield _BuildItem(
    (BuildContext context, Object widget) => builder(context, widget as W),
  );
}
