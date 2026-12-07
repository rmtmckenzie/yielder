part of '../yielder.dart';

/// Typed dependency descriptor used by [YieldScope].
@immutable
sealed class Provide<T extends Object> {
  const Provide._({this.tag});

  /// Optional discriminator allowing multiple instances of the same type [T]
  /// within a single scope (for example a `String` or `Enum`).
  final Object? tag;

  /// Creates an instance of [T] during [YieldScope.setup].
  ///
  /// If the created instance is a [YieldState], its [YieldState.setup] is
  /// flattened into the scope and its [YieldState.dispose] is automatically
  /// registered for unmount.
  ///
  /// The instance is exposed keyed by `(T, tag)` (not `instance.runtimeType`,
  /// unless `T == Object`), enabling interface registration such as
  /// `Provide.create<AuthRepo>((_) => ApiAuthRepo())` or dot-shorthand
  /// `.create<AuthRepo>((_) => ApiAuthRepo())`.
  static Provide<T> create<T extends Object>(
    T Function(BuildContext context) create, {
    Object? tag,
  }) => _CreateProvide<T>(create, tag: tag);

  /// Exposes an existing [value] keyed by `(T, tag)` without running setup or
  /// disposing it on unmount.
  ///
  /// If the parent rebuilds [YieldScope] with a new [Provide.value] instance
  /// for the same `(T, tag)`, the scope updates its stored value in-place so
  /// subsequent `context.read<T>()` calls see the latest value. Note that
  /// `context.read<T>()` is non-listening; use `context.watch<T>()` or
  /// `yield listen(...)` for reactive rebuilds.
  static Provide<T> value<T extends Object>(T value, {Object? tag}) =>
      _ValueProvide<T>(value, tag: tag);

  YieldItem _mount(BuildContext context);
}

final class _CreateProvide<T extends Object> extends Provide<T> {
  const _CreateProvide(this._create, {super.tag}) : super._();

  final T Function(BuildContext context) _create;

  @override
  YieldItem _mount(BuildContext context) {
    final instance = _create(context);
    final key = T == Object ? instance.runtimeType : T;
    return _ProvideItem(key, instance, tag: tag, managed: true);
  }
}

final class _ValueProvide<T extends Object> extends Provide<T> {
  const _ValueProvide(this._value, {super.tag}) : super._();

  final T _value;

  (Type, Object?) get _registryKey =>
      (T == Object ? _value.runtimeType : T, tag);

  @override
  YieldItem _mount(BuildContext context) {
    final key = T == Object ? _value.runtimeType : T;
    return _ProvideItem(key, _value, tag: tag);
  }
}

/// Internal [InheritedModel] carrying the local `(Type, tag)` registry, a
/// per-key version snapshot for reactive [Provide.value] updates, and a pointer
/// to the nearest ancestor [_YieldScope] element for parent-chain lookup.
class _YieldScope extends InheritedModel<(Type, Object?)> {
  const _YieldScope({
    required this.registry,
    required this.versions,
    required this.parentElement,
    required super.child,
  });

  final Map<(Type, Object?), Object> registry;
  final Map<(Type, Object?), int> versions;
  final InheritedElement? parentElement;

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
  });

  /// Dependency providers mounted in order during setup.
  final List<Provide<Object>> providers;

  /// The widget subtree that can read the provided dependencies.
  final Widget child;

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
    if (self is _YieldElement) {
      final local = self._provided[key];
      if (local != null) return local as T;
    }
    final scope = getInheritedWidgetOfExactType<_YieldScope>();
    return scope?.lookup(key) as T?;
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
    if (self is _YieldElement) {
      final local = self._provided[key];
      if (local != null) {
        self._watchLocal(key, local);
        return local as T;
      }
    }

    var element = getElementForInheritedWidgetOfExactType<_YieldScope>();
    while (element != null) {
      final scope = element.widget as _YieldScope;
      final value = scope.registry[key];
      if (value != null) {
        dependOnInheritedElement(element, aspect: key);
        return value as T;
      }
      element = scope.parentElement;
    }
    return null;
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
