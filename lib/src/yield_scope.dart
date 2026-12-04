part of '../yielder.dart';

/// Typed dependency descriptor used by [YieldScope].
@immutable
class Provide<T extends Object> {
  /// Creates an instance of [T] during [YieldScope.setup].
  ///
  /// If the created instance is a [YieldState], its [YieldState.setup] is
  /// flattened into the scope and its [YieldState.dispose] is automatically
  /// registered for unmount.
  ///
  /// The instance is exposed keyed by the generic type [T] (not
  /// `instance.runtimeType`), enabling interface registration such as
  /// `Provide<AuthRepo>((_) => ApiAuthRepo())`.
  const Provide(T Function(BuildContext context) create)
      : _create = create,
        _value = null,
        _isValue = false;

  /// Exposes an existing [value] keyed by [T] without running setup or
  /// disposing it on unmount.
  const Provide.value(T value)
      : _create = null,
        _value = value,
        _isValue = true;

  final T Function(BuildContext context)? _create;
  final T? _value;
  final bool _isValue;

  Iterable<YieldItem> _mount(BuildContext context) sync* {
    if (_isValue) {
      yield _ProvideItem(T, _value as T);
    } else {
      final instance = _create!(context);
      if (instance is YieldState) {
        yield onDispose(instance.dispose);
        yield* instance.setup(context);
      }
      yield _ProvideItem(T, instance);
    }
  }
}

/// Internal [InheritedWidget] carrying the O(1) type-keyed dependency registry
/// for a [YieldScope] or [YieldWidget] that yields providers.
class _YieldScope extends InheritedWidget {
  const _YieldScope({
    required this.registry,
    required super.child,
  });

  final Map<Type, Object> registry;

  @override
  bool updateShouldNotify(_YieldScope oldWidget) => false;
}

/// Mounts a list of [Provide] descriptors in order and exposes them to [child]
/// and its descendants.
///
/// Parent rebuilds update [child] without re-initializing [providers].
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
      yield* provider._mount(context);
    }
    yield* build<YieldScope>((context, props) => props.child);
  }
}

/// Non-listening O(1) dependency lookup extensions on [BuildContext].
extension YieldContextExt on BuildContext {
  /// Returns the nearest provided instance of type [T].
  ///
  /// Throws a descriptive [FlutterError] if no ancestor [YieldScope] or
  /// [YieldWidget] provides [T].
  T read<T extends Object>() {
    final value = maybeRead<T>();
    if (value == null) {
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary('No provider of type $T found in the widget tree.'),
        ErrorDescription(
          'context.read<$T>() was called from $widget, but no ancestor '
          'YieldScope or YieldWidget provides an instance of $T.',
        ),
        ErrorHint(
          'Ensure a YieldScope with Provide<$T>(...) or a YieldWidget '
          'yielding provide<$T>(...) / provideValue<$T>(...) is an ancestor '
          'of this widget.',
        ),
      ]);
    }
    return value;
  }

  /// Returns the nearest provided instance of type [T], or `null` if absent.
  T? maybeRead<T extends Object>() {
    final self = this;
    if (self is _YieldElement) {
      final local = self._provided[T];
      if (local != null) return local as T;
    }
    final scope = getInheritedWidgetOfExactType<_YieldScope>();
    return scope?.registry[T] as T?;
  }
}
