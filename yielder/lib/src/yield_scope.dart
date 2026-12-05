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
  /// `context.read<T>()` is non-listening; use a [YieldState] + `watch(...)`
  /// for reactive rebuilds.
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

/// Internal [InheritedWidget] carrying the local `(Type, tag)` registry and a
/// pointer to the nearest ancestor [_YieldScope] for parent-chain lookup.
class _YieldScope extends InheritedWidget {
  const _YieldScope({
    required this.registry,
    required this.parent,
    required super.child,
  });

  final Map<(Type, Object?), Object> registry;
  final _YieldScope? parent;

  Object? lookup((Type, Object?) key) {
    return registry[key] ?? parent?.lookup(key);
  }

  @override
  bool updateShouldNotify(_YieldScope oldWidget) => false;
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
    yield onUpdate((oldProps, newProps) {
      final element = context as _YieldElement<YieldScope>;
      for (final provider in newProps.providers) {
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
    yield* build((context, props) => props.child);
  }
}

/// Non-listening dependency lookup extensions on [BuildContext].
extension YieldContextExt on BuildContext {
  /// Returns the nearest provided instance of type [T] (and optional [tag]).
  ///
  /// Throws a descriptive [FlutterError] if no ancestor [YieldScope] or
  /// [YieldWidget] provides `(T, tag)`.
  T read<T extends Object>({Object? tag}) {
    final value = maybeRead<T>(tag: tag);
    if (value == null) {
      final tagSuffix = tag == null ? '' : ' (tag: $tag)';
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary(
          'No provider of type $T$tagSuffix found in the widget tree.',
        ),
        ErrorDescription(
          'context.read<$T>($tagSuffix) was called from $widget, but no '
          'ancestor YieldScope or YieldWidget provides an instance of '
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
    return value;
  }

  /// Returns the nearest provided instance of type [T] (and optional [tag]),
  /// or `null` if absent.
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
