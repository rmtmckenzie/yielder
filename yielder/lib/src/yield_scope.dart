part of '../yielder.dart';

/// Compile-time typed key for distinguishing multiple instances of type [T]
/// within a [YieldScope] or [YieldContainer] without untyped `Object? tag`
/// risks or global state.
///
/// ```dart
/// const currentUserKey = YieldKey<User>('currentUser');
/// const apiBaseUrlKey = YieldKey<String>('apiBaseUrl');
/// ```
@immutable
class YieldKey<T extends Object> {
  const YieldKey([this.debugLabel]);

  /// Optional label shown in debug diagnostics, error messages, and snapshots.
  final String? debugLabel;

  /// The reified type [T] captured by this key, preserved even when upcast to
  /// `YieldKey<Object>` (for example inside `List<Provide<Object>>`).
  Type get valueType => T;

  @override
  String toString() {
    if (kDebugMode && debugLabel != null) {
      return 'YieldKey<$T>($debugLabel)';
    }
    return 'YieldKey<$T>';
  }
}

/// Reactive dependency lookup interface passed to [Provide.computed],
/// [Provide.asyncComputed], [provideComputed], and [provideAsyncComputed].
///
/// Dependencies read via [watch] / [maybeWatch] are tracked explicitly on the
/// owning computed node (zero ambient globals).
abstract interface class YieldWatchScope implements YieldReader {
  /// Returns the nearest provided instance of type [T] (and optional [tag])
  /// and registers it as a reactive dependency of the enclosing computed node.
  T watch<T extends Object>({Object? tag});

  /// Like [watch], but returns `null` if no ancestor provides `(T, tag)`.
  T? maybeWatch<T extends Object>({Object? tag});

  /// Returns the nearest provided instance registered under [key] and
  /// registers it as a reactive dependency of the enclosing computed node.
  T watchKey<T extends Object>(YieldKey<T> key);

  /// Like [watchKey], but returns `null` if absent.
  T? maybeWatchKey<T extends Object>(YieldKey<T> key);
}

/// Internal lookup bridge used by [_ScopedComputed] and [_ScopedAsyncComputed]
/// to resolve both raw values and reactive listenables from a [_YieldElement]
/// or [YieldContainer].
abstract interface class _ScopeLookup {
  Object? lookupRaw((Type, Object?) key);
  Listenable? lookupListenable((Type, Object?) key);
}

abstract class _ScopedValueCell<T extends Object> extends ChangeNotifier
    with _ReactiveNode {
  T get currentValue;
}

final class _RecordingWatchScope implements YieldWatchScope {
  _RecordingWatchScope(this._lookup, this._ownerLabel);

  final _ScopeLookup _lookup;
  final String _ownerLabel;
  final Set<Listenable> watched = <Listenable>{};
  bool closed = false;

  void _assertOpen() {
    if (closed) {
      throw StateError(
        'Cannot call scope.watch() asynchronously after the synchronous phase '
        'of $_ownerLabel. Read all watched dependencies before the first await.',
      );
    }
  }

  @override
  T read<T extends Object>({Object? tag}) {
    final value = maybeRead<T>(tag: tag);
    if (value == null) {
      final tagSuffix = tag == null ? '' : ' (tag: $tag)';
      throw StateError('No provider of type $T$tagSuffix found in scope.');
    }
    return value;
  }

  @override
  T? maybeRead<T extends Object>({Object? tag}) {
    final raw = _lookup.lookupRaw((T, tag));
    if (raw == null) return null;
    if (raw is _ScopedValueCell) return raw.currentValue as T;
    return raw as T;
  }

  @override
  T readKey<T extends Object>(YieldKey<T> key) => read<T>(tag: key);

  @override
  T? maybeReadKey<T extends Object>(YieldKey<T> key) =>
      maybeRead<T>(tag: key);

  @override
  T watch<T extends Object>({Object? tag}) {
    final value = maybeWatch<T>(tag: tag);
    if (value == null) {
      final tagSuffix = tag == null ? '' : ' (tag: $tag)';
      throw StateError('No provider of type $T$tagSuffix found in scope.');
    }
    return value;
  }

  @override
  T? maybeWatch<T extends Object>({Object? tag}) {
    _assertOpen();
    final key = (T, tag);
    final raw = _lookup.lookupRaw(key);
    if (raw == null) return null;
    final listenable = _lookup.lookupListenable(key);
    if (listenable != null) {
      watched.add(listenable);
    }
    if (raw is _ScopedValueCell) return raw.currentValue as T;
    return raw as T;
  }

  @override
  T watchKey<T extends Object>(YieldKey<T> key) => watch<T>(tag: key);

  @override
  T? maybeWatchKey<T extends Object>(YieldKey<T> key) =>
      maybeWatch<T>(tag: key);
}

final class _ScopedComputed<T extends Object> extends _ScopedValueCell<T>
    implements _DirtyTarget {
  _ScopedComputed(
    this._lookup,
    this._compute, {
    bool Function(T previous, T next)? equals,
  }) : _equals = equals;

  final _ScopeLookup _lookup;
  final T Function(YieldWatchScope scope) _compute;
  final bool Function(T previous, T next)? _equals;

  _ComputedState _state = _ComputedState.dirty;
  bool _hasValue = false;
  bool _isComputing = false;
  bool _disposed = false;
  int _lastNotifiedVersion = 0;
  late T _value;
  Set<Listenable> _deps = <Listenable>{};
  Map<_ReactiveNode, int> _depVersions = <_ReactiveNode, int>{};

  @override
  T get currentValue {
    _recomputeIfNeeded();
    return _value;
  }

  void _recomputeIfNeeded() {
    if (_disposed) return;
    if (_state == _ComputedState.clean && _hasValue) return;

    if (_state == _ComputedState.check && _hasValue) {
      var anyChanged = false;
      for (final dep in _deps) {
        if (dep is _ScopedComputed<dynamic>) {
          dep._recomputeIfNeeded();
        } else if (dep is Computed<dynamic>) {
          dep._recomputeIfNeeded();
        }
        if (dep is _ReactiveNode) {
          if (_depVersions[dep] != dep._version) {
            anyChanged = true;
          }
        }
      }
      if (!anyChanged) {
        _state = _ComputedState.clean;
        return;
      }
    } else {
      for (final dep in _deps) {
        if (dep is _ScopedComputed<dynamic>) {
          dep._recomputeIfNeeded();
        } else if (dep is Computed<dynamic>) {
          dep._recomputeIfNeeded();
        }
      }
    }

    if (_isComputing) {
      throw StateError('Circular dependency detected in Provide.computed<$T>.');
    }
    _isComputing = true;
    final recorder = _RecordingWatchScope(_lookup, 'Provide.computed<$T>');
    final T next;
    try {
      next = _compute(recorder);
    } finally {
      recorder.closed = true;
      _isComputing = false;
    }

    _syncDeps(recorder.watched);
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

  void _syncDeps(Set<Listenable> nextDeps) {
    for (final oldDep in _deps) {
      if (!nextDeps.contains(oldDep)) {
        if (oldDep is _ReactiveNode) {
          oldDep._removeComputedDependent(this);
        } else {
          oldDep.removeListener(_onExternalDepNotify);
        }
      }
    }
    for (final newDep in nextDeps) {
      if (!_deps.contains(newDep)) {
        if (newDep is _ReactiveNode) {
          newDep._addComputedDependent(this);
        } else {
          newDep.addListener(_onExternalDepNotify);
        }
      }
    }
    _deps = nextDeps;
    _depVersions = <_ReactiveNode, int>{
      for (final dep in _deps)
        if (dep is _ReactiveNode) dep: dep._version,
    };
  }

  void _onExternalDepNotify() {
    if (_disposed) return;
    batch(() {
      _markDirty();
    });
  }

  @override
  void _markDirty() {
    if (_disposed) return;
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
    if (_disposed) return;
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

  @override
  void _flushNotification() {
    if (_disposed || !hasListeners) return;
    _recomputeIfNeeded();
    if (_version != _lastNotifiedVersion) {
      _lastNotifiedVersion = _version;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final dep in _deps) {
      if (dep is _ReactiveNode) {
        dep._removeComputedDependent(this);
      } else {
        dep.removeListener(_onExternalDepNotify);
      }
    }
    _deps = <Listenable>{};
    _depVersions = <_ReactiveNode, int>{};
    super.dispose();
  }
}

final class _ScopedAsyncComputed<T extends Object>
    extends _ScopedValueCell<AsyncState<T>>
    implements _DirtyTarget {
  _ScopedAsyncComputed(
    this._lookup,
    this._compute, {
    YieldObserver? observer,
  }) {
    if (observer != null) {
      _slot._attachObserver(observer);
    }
    _slot.addListener(_onSlotChanged);
    _trigger();
  }

  final _ScopeLookup _lookup;
  final Future<T> Function(YieldWatchScope scope, CancelToken token) _compute;
  final AsyncSlot<T> _slot = AsyncSlot<T>();

  bool _disposed = false;
  bool _dirty = false;
  Set<Listenable> _deps = <Listenable>{};
  Map<_ReactiveNode, int> _depVersions = <_ReactiveNode, int>{};

  @override
  AsyncState<T> get currentValue => _slot.state;

  void _onSlotChanged() {
    if (_disposed) return;
    _bumpAndPropagate();
  }

  void _trigger() {
    if (_disposed) return;
    _dirty = false;
    unawaited(
      _slot.run((token) {
        final recorder = _RecordingWatchScope(
          _lookup,
          'Provide.asyncComputed<$T>',
        );
        try {
          final future = _compute(recorder, token);
          recorder.closed = true;
          _syncDeps(recorder.watched);
          return future;
        } catch (_) {
          recorder.closed = true;
          _syncDeps(recorder.watched);
          rethrow;
        }
      }),
    );
  }

  void _syncDeps(Set<Listenable> nextDeps) {
    for (final oldDep in _deps) {
      if (!nextDeps.contains(oldDep)) {
        if (oldDep is _ReactiveNode) {
          oldDep._removeComputedDependent(this);
        } else {
          oldDep.removeListener(_onExternalDepNotify);
        }
      }
    }
    for (final newDep in nextDeps) {
      if (!_deps.contains(newDep)) {
        if (newDep is _ReactiveNode) {
          newDep._addComputedDependent(this);
        } else {
          newDep.addListener(_onExternalDepNotify);
        }
      }
    }
    _deps = nextDeps;
    _depVersions = <_ReactiveNode, int>{
      for (final dep in _deps)
        if (dep is _ReactiveNode) dep: dep._version,
    };
  }

  void _onExternalDepNotify() {
    if (_disposed) return;
    batch(() {
      _markDirty();
    });
  }

  @override
  void _markDirty() {
    if (_disposed) return;
    _dirty = true;
    _pendingFlush.add(this);
  }

  @override
  void _markCheck() {
    if (_disposed) return;
    _dirty = true;
    _pendingFlush.add(this);
  }

  @override
  void _flushNotification() {
    if (_disposed) return;
    if (_dirty) {
      _dirty = false;
      var anyChanged = _deps.isEmpty;
      for (final dep in _deps) {
        if (dep is _ScopedComputed<dynamic>) {
          dep._recomputeIfNeeded();
        } else if (dep is Computed<dynamic>) {
          dep._recomputeIfNeeded();
        }
        if (dep is _ReactiveNode) {
          if (_depVersions[dep] != dep._version) {
            anyChanged = true;
          }
        } else {
          anyChanged = true;
        }
      }
      if (anyChanged) {
        _trigger();
      }
      return;
    }
    super._flushNotification();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final dep in _deps) {
      if (dep is _ReactiveNode) {
        dep._removeComputedDependent(this);
      } else {
        dep.removeListener(_onExternalDepNotify);
      }
    }
    _deps = <Listenable>{};
    _depVersions = <_ReactiveNode, int>{};
    _slot.removeListener(_onSlotChanged);
    _slot.dispose();
    super.dispose();
  }
}

/// Typed dependency descriptor used by [YieldScope].
@immutable
sealed class Provide<T extends Object> {
  const Provide._({this.tag});

  /// Optional discriminator allowing multiple instances of the same type [T]
  /// within a single scope (for example a `String` or `Enum`).
  final Object? tag;

  /// Creates an instance of [T] during [YieldScope.setup].
  static Provide<T> create<T extends Object>(
    T Function(BuildContext context) create, {
    Object? tag,
  }) => _CreateProvide<T>(create, tag: tag);

  /// Exposes an existing [value] keyed by `(T, tag)` without running setup or
  /// disposing it on unmount.
  static Provide<T> value<T extends Object>(T value, {Object? tag}) =>
      _ValueProvide<T>(value, tag: tag);

  /// Exposes a derived, glitch-free push-pull computed value keyed by
  /// `(T, tag)`.
  static Provide<T> computed<T extends Object>(
    T Function(YieldWatchScope scope) compute, {
    Object? tag,
    bool Function(T previous, T next)? equals,
  }) => _ComputedProvide<T>(compute, tag: tag, equals: equals);

  /// Exposes an asynchronous derived value keyed by `(AsyncState<T>, tag)`
  /// backed by an internal [AsyncSlot] and [CancelToken].
  static Provide<AsyncState<T>> asyncComputed<T extends Object>(
    Future<T> Function(YieldWatchScope scope, CancelToken token) compute, {
    Object? tag,
  }) => _AsyncComputedProvide<T>(compute, tag: tag);

  /// Creates an instance of [T] during [YieldScope.setup] keyed by [key].
  static Provide<T> key<T extends Object>(
    YieldKey<T> key,
    T Function(BuildContext context) create,
  ) => _CreateProvide<T>(create, tag: key, explicitType: key.valueType);

  /// Exposes an existing [value] under [key] without running setup or disposing
  /// it on unmount.
  static Provide<T> valueKey<T extends Object>(YieldKey<T> key, T value) =>
      _ValueProvide<T>(value, tag: key, explicitType: key.valueType);

  /// Exposes a derived, glitch-free push-pull computed value under [key].
  static Provide<T> computedKey<T extends Object>(
    YieldKey<T> key,
    T Function(YieldWatchScope scope) compute, {
    bool Function(T previous, T next)? equals,
  }) => _ComputedProvide<T>(
        compute,
        tag: key,
        equals: equals,
        explicitType: key.valueType,
      );

  /// Exposes an asynchronous derived value under [key].
  static Provide<AsyncState<T>> asyncComputedKey<T extends Object>(
    YieldKey<AsyncState<T>> key,
    Future<T> Function(YieldWatchScope scope, CancelToken token) compute,
  ) => _AsyncComputedProvide<T>(compute, tag: key, explicitType: key.valueType);

  YieldItem _mount(BuildContext context);
}

final class _CreateProvide<T extends Object> extends Provide<T> {
  const _CreateProvide(
    this._create, {
    super.tag,
    Type? explicitType,
  })  : _explicitType = explicitType,
        super._();

  final T Function(BuildContext context) _create;
  final Type? _explicitType;

  @override
  YieldItem _mount(BuildContext context) {
    final instance = _create(context);
    final key = _explicitType ?? (T == Object ? instance.runtimeType : T);
    return _ProvideItem(key, instance, tag: tag, managed: true);
  }
}

final class _ValueProvide<T extends Object> extends Provide<T> {
  const _ValueProvide(
    this._value, {
    super.tag,
    Type? explicitType,
  })  : _explicitType = explicitType,
        super._();

  final T _value;
  final Type? _explicitType;

  (Type, Object?) get _registryKey =>
      (_explicitType ?? (T == Object ? _value.runtimeType : T), tag);

  @override
  YieldItem _mount(BuildContext context) {
    final key = _explicitType ?? (T == Object ? _value.runtimeType : T);
    return _ProvideItem(key, _value, tag: tag);
  }
}

final class _ComputedProvide<T extends Object> extends Provide<T> {
  const _ComputedProvide(
    this._compute, {
    super.tag,
    bool Function(T previous, T next)? equals,
    Type? explicitType,
  })  : _equals = equals,
        _explicitType = explicitType,
        super._();

  final T Function(YieldWatchScope scope) _compute;
  final bool Function(T previous, T next)? _equals;
  final Type? _explicitType;

  @override
  YieldItem _mount(BuildContext context) => _ProvideComputedItem<T>(
        _explicitType ?? T,
        _compute,
        tag: tag,
        equals: _equals,
      );
}

final class _AsyncComputedProvide<T extends Object>
    extends Provide<AsyncState<T>> {
  const _AsyncComputedProvide(this._compute, {super.tag, Type? explicitType})
      : _explicitType = explicitType,
        super._();

  final Future<T> Function(YieldWatchScope scope, CancelToken token) _compute;
  final Type? _explicitType;

  @override
  YieldItem _mount(BuildContext context) => _ProvideAsyncComputedItem<T>(
        _explicitType ?? AsyncState<T>,
        _compute,
        tag: tag,
      );
}

/// Internal [InheritedModel] carrying the local `(Type, tag)` registry, a
/// per-key version snapshot for reactive [Provide.value] updates, and a pointer
/// to the nearest ancestor [_YieldScope] element for parent-chain lookup.
class _YieldScope extends InheritedModel<(Type, Object?)> {
  const _YieldScope({
    required this.registry,
    required this.versions,
    required this.parentElement,
    this.owner,
    this.observer,
    required super.child,
  });

  final Map<(Type, Object?), Object> registry;
  final Map<(Type, Object?), int> versions;
  final InheritedElement? parentElement;
  final _YieldElement<dynamic>? owner;
  final YieldObserver? observer;

  Object? lookup((Type, Object?) key) {
    final local = registry[key];
    if (local != null) return local;
    final parentWidget = parentElement?.widget;
    return parentWidget is _YieldScope ? parentWidget.lookup(key) : null;
  }

  @override
  InheritedModelElement<(Type, Object?)> createElement() =>
      _YieldScopeElement(this);

  @override
  bool updateShouldNotify(_YieldScope oldWidget) =>
      !identical(versions, oldWidget.versions);

  @override
  bool updateShouldNotifyDependent(
    _YieldScope oldWidget,
    Set<(Type, Object?)> dependencies,
  ) {
    for (final key in dependencies) {
      if (versions[key] != oldWidget.versions[key]) return true;
    }
    return false;
  }
}

final class _ScopeListenableSub {
  const _ScopeListenableSub(this.listenable, this.unsubscribe);
  final Listenable listenable;
  final VoidCallback unsubscribe;
}

class _YieldScopeElement extends InheritedModelElement<(Type, Object?)> {
  _YieldScopeElement(_YieldScope super.widget);

  final Map<(Type, Object?), _ScopeListenableSub> _listenableSubs =
      <(Type, Object?), _ScopeListenableSub>{};
  final Set<(Type, Object?)> _dirtyListenableKeys = <(Type, Object?)>{};
  Set<(Type, Object?)>? _activeDirtyListenableKeys;

  void _ensureListening((Type, Object?) key, Listenable listenable) {
    final existing = _listenableSubs[key];
    if (existing != null && identical(existing.listenable, listenable)) {
      return;
    }
    existing?.unsubscribe();
    void onNotify() {
      if (!mounted) return;
      _dirtyListenableKeys.add(key);
      markNeedsBuild();
    }

    listenable.addListener(onNotify);
    _listenableSubs[key] = _ScopeListenableSub(
      listenable,
      () => listenable.removeListener(onNotify),
    );
  }

  @override
  void updateDependencies(Element dependent, Object? aspect) {
    super.updateDependencies(dependent, aspect);
    if (aspect is (Type, Object?)) {
      final value = (widget as _YieldScope).registry[aspect];
      if (value is Listenable) {
        _ensureListening(aspect, value);
      }
    }
  }

  @override
  void updated(covariant _YieldScope oldWidget) {
    final current = widget as _YieldScope;
    if (_listenableSubs.isNotEmpty &&
        !identical(current.versions, oldWidget.versions)) {
      for (final key in _listenableSubs.keys.toList()) {
        if (current.versions[key] != oldWidget.versions[key]) {
          final nextValue = current.registry[key];
          if (nextValue is Listenable) {
            _ensureListening(key, nextValue);
          } else {
            _listenableSubs.remove(key)?.unsubscribe();
          }
        }
      }
    }
    super.updated(oldWidget);
  }

  @override
  void performRebuild() {
    final dirty = _dirtyListenableKeys.isEmpty
        ? null
        : Set<(Type, Object?)>.of(_dirtyListenableKeys);
    _dirtyListenableKeys.clear();
    super.performRebuild();
    if (dirty != null) {
      _activeDirtyListenableKeys = dirty;
      try {
        notifyClients(widget as _YieldScope);
      } finally {
        _activeDirtyListenableKeys = null;
      }
    }
  }

  @override
  void notifyDependent(covariant _YieldScope oldWidget, Element dependent) {
    final dirty = _activeDirtyListenableKeys;
    if (dirty != null) {
      final dependencies = getDependencies(dependent) as Set<(Type, Object?)>?;
      if (dependencies == null || dependencies.any(dirty.contains)) {
        dependent.didChangeDependencies();
      }
      return;
    }
    super.notifyDependent(oldWidget, dependent);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      final scope = widget as _YieldScope;
      for (final entry in scope.registry.entries) {
        final label = _formatRegistryKey(entry.key);
        final raw = entry.value;
        final display = raw is _ScopedValueCell ? raw.currentValue : raw;
        properties.add(DiagnosticsProperty<Object?>(label, display));
      }
      if (_listenableSubs.isNotEmpty) {
        properties.add(
          IntProperty('watchedListenables', _listenableSubs.length),
        );
      }
      if (scope.observer != null) {
        properties.add(
          DiagnosticsProperty<YieldObserver>('observer', scope.observer),
        );
      }
    }
  }

  @override
  void unmount() {
    for (final sub in _listenableSubs.values) {
      sub.unsubscribe();
    }
    _listenableSubs.clear();
    _dirtyListenableKeys.clear();
    super.unmount();
  }
}

/// Mounts a list of [Provide] descriptors in order and exposes them to [child]
/// and its descendants.
///
/// Parent rebuilds update [child] without re-initializing [Provide.create]
/// providers, while [Provide.value] entries are updated in-place.
@immutable
class YieldScope extends YieldWidget<YieldScope> {
  const YieldScope({
    super.key,
    required this.providers,
    required this.child,
    this.observer,
    this.inheritObserver = true,
  });

  /// Dependency providers mounted in order during setup.
  final List<Provide<Object>> providers;

  /// The widget subtree that can read the provided dependencies.
  final Widget child;

  /// Optional [YieldObserver] notified of lifecycle, mutation, value, async,
  /// and error events within this scope and its descendants.
  final YieldObserver? observer;

  /// Whether to also forward events to any ancestor [YieldScope.observer].
  /// Defaults to `true`.
  final bool inheritObserver;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    for (final provider in providers) {
      yield provider._mount(context);
    }
    yield onUpdate((oldWidget, newWidget) {
      final element = context as _YieldElement<YieldScope>;
      for (final provider in newWidget.providers) {
        if (provider is _ValueProvide<Object>) {
          final key = provider._registryKey;
          assert(
            element._provided.containsKey(key),
            'YieldScope.providers cannot dynamically add new provider keys '
            'after mount (${key.$1}${key.$2 == null ? '' : ', tag: ${key.$2}'}). '
            'Use a ValueKey on YieldScope to remount with different providers.',
          );
          if (element._provided.containsKey(key)) {
            element._updateProvidedValue(key, provider._value);
          }
        }
      }
    });
    yield* build((context, widget) => widget.child);
  }
}

/// Dependency lookup extensions on [BuildContext].
extension YieldContextExt on BuildContext {
  /// Returns the nearest provided instance of type [T] (and optional [tag])
  /// without subscribing to updates.
  ///
  /// Throws a descriptive [FlutterError] if no ancestor [YieldScope] or
  /// [YieldWidget] provides `(T, tag)`.
  T read<T extends Object>({Object? tag}) {
    final value = maybeRead<T>(tag: tag);
    if (value == null) {
      _throwMissingProvider<T>(this, method: 'read', tag: tag);
    }
    return value;
  }

  /// Returns the nearest provided instance of type [T] (and optional [tag])
  /// without subscribing to updates, or `null` if absent.
  T? maybeRead<T extends Object>({Object? tag}) {
    final key = (T, tag);
    final self = this;
    if (kDebugMode && self is _YieldElement) {
      (self._debugReads ??= <String>{}).add(_formatRegistryKey(key));
    }
    if (self is _YieldElement) {
      final local = self._provided[key];
      if (local != null) {
        return (local is _ScopedValueCell ? local.currentValue : local) as T;
      }
    }
    final scope = getInheritedWidgetOfExactType<_YieldScope>();
    final found = scope?.lookup(key);
    if (found == null) return null;
    return (found is _ScopedValueCell ? found.currentValue : found) as T;
  }

  /// Returns the nearest provided instance of type [T] (and optional [tag])
  /// and subscribes this widget to rebuild when either:
  /// - a [Provide.value] for `(T, tag)` is updated in an ancestor [YieldScope],
  ///   or
  /// - the provided instance is a [Listenable] (such as a [YieldState] or
  ///   [ChangeNotifier]) and notifies its listeners.
  ///
  /// Must be called inside `build(...)` / `render(...)`, never inside `setup()`.
  /// Throws a descriptive [FlutterError] if no ancestor [YieldScope] or
  /// [YieldWidget] provides `(T, tag)`.
  T watch<T extends Object>({Object? tag}) {
    final value = maybeWatch<T>(tag: tag);
    if (value == null) {
      _throwMissingProvider<T>(this, method: 'watch', tag: tag);
    }
    return value;
  }

  /// Like [watch], but returns `null` if no ancestor [YieldScope] or
  /// [YieldWidget] provides `(T, tag)`.
  T? maybeWatch<T extends Object>({Object? tag}) {
    final key = (T, tag);
    final self = this;
    if (kDebugMode && self is _YieldElement) {
      (self._debugWatches ??= <String>{}).add(_formatRegistryKey(key));
    }
    if (self is _YieldElement) {
      final local = self._provided[key];
      if (local != null) {
        self._watchLocal(key, local);
        return (local is _ScopedValueCell ? local.currentValue : local) as T;
      }
    }

    var element = getElementForInheritedWidgetOfExactType<_YieldScope>();
    while (element != null) {
      final scope = element.widget as _YieldScope;
      final value = scope.registry[key];
      if (value != null) {
        dependOnInheritedElement(element, aspect: key);
        return (value is _ScopedValueCell ? value.currentValue : value) as T;
      }
      element = scope.parentElement;
    }
    return null;
  }

  /// Returns the nearest provided instance registered under [key] without
  /// subscribing to updates.
  T readKey<T extends Object>(YieldKey<T> key) => read<T>(tag: key);

  /// Returns the nearest provided instance registered under [key] without
  /// subscribing to updates, or `null` if absent.
  T? maybeReadKey<T extends Object>(YieldKey<T> key) =>
      maybeRead<T>(tag: key);

  /// Returns the nearest provided instance registered under [key] and
  /// subscribes this widget to updates.
  T watchKey<T extends Object>(YieldKey<T> key) => watch<T>(tag: key);

  /// Like [watchKey], but returns `null` if absent.
  T? maybeWatchKey<T extends Object>(YieldKey<T> key) =>
      maybeWatch<T>(tag: key);

  /// Captures an on-demand snapshot of all provided entries from the root
  /// ancestor [YieldScope] down to this [BuildContext].
  ///
  /// Useful for attaching state context to crash/error reporters (such as
  /// Sentry or Crashlytics) with zero overhead unless explicitly invoked.
  Map<String, Object?> yieldSnapshot() {
    final chain = <Map<(Type, Object?), Object>>[];
    final self = this;
    if (self is _YieldElement && self._provided.isNotEmpty) {
      chain.add(self._provided);
    }
    var element = getElementForInheritedWidgetOfExactType<_YieldScope>();
    while (element != null) {
      final scope = element.widget as _YieldScope;
      if (scope.registry.isNotEmpty) {
        chain.add(scope.registry);
      }
      element = scope.parentElement;
    }
    final result = <String, Object?>{};
    for (var i = chain.length - 1; i >= 0; i--) {
      for (final entry in chain[i].entries) {
        result[_formatRegistryKey(entry.key)] = _snapshotEntry(entry.value);
      }
    }
    return result;
  }

  /// Returns a [YieldReader] backed by this [BuildContext].
  ///
  /// Useful for delegating to reusable widget-free `sync*` setup functions
  /// inside `YieldWidget.setup` / `YieldBuilder.setup` via
  /// `yield* mySetup(context.reader)`.
  YieldReader get reader {
    final self = this;
    if (self is YieldReader) return self as YieldReader;
    return _BuildContextYieldReader(self);
  }

  /// Returns this [BuildContext] as a [TickerProvider], asserting in debug
  /// mode that it belongs to a [YieldWidget] mixing in [YieldTickerMixin] or a
  /// [YieldBuilder.ticker].
  TickerProvider get vsync {
    assert(
      this is TickerProvider,
      'context.vsync requires a BuildContext from a YieldWidget mixing in '
      'YieldTickerMixin or a YieldBuilder.ticker.',
    );
    return this as TickerProvider;
  }
}

final class _BuildContextYieldReader implements YieldReader {
  const _BuildContextYieldReader(this._context);

  final BuildContext _context;

  @override
  T read<T extends Object>({Object? tag}) => _context.read<T>(tag: tag);

  @override
  T? maybeRead<T extends Object>({Object? tag}) =>
      _context.maybeRead<T>(tag: tag);

  @override
  T readKey<T extends Object>(YieldKey<T> key) => _context.readKey<T>(key);

  @override
  T? maybeReadKey<T extends Object>(YieldKey<T> key) =>
      _context.maybeReadKey<T>(key);
}

Never _throwMissingProvider<T extends Object>(
  BuildContext context, {
  required String method,
  Object? tag,
}) {
  final tagSuffix = tag == null ? '' : ' (tag: $tag)';
  throw FlutterError.fromParts(<DiagnosticsNode>[
    ErrorSummary(
      'No provider of type $T$tagSuffix found in the widget tree.',
    ),
    ErrorDescription(
      'context.$method<$T>($tagSuffix) was called from ${context.widget}, but '
      'no ancestor YieldScope or YieldWidget provides an instance of '
      '$T$tagSuffix.',
    ),
    ErrorHint(
      'Ensure a YieldScope with Provide.create<$T>(...) / '
      'Provide.value<$T>(...) or a YieldWidget yielding '
      'provide<$T>(...) / provideValue<$T>(...) is an ancestor '
      'of this widget.',
    ),
  ]);
}
