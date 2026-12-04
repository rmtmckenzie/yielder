part of '../yielder.dart';

/// Base widget class whose lifecycle, subscriptions, and render closure are
/// declared in a single synchronous generator [setup].
@immutable
abstract class YieldWidget<W extends YieldWidget<W>> extends Widget {
  const YieldWidget({super.key});

  /// Runs once when the underlying element mounts.
  ///
  /// Yield lifecycle directives ([onDispose], [watch], [listen], [onUpdate],
  /// [provide], [provideValue]) and exactly one `yield* build(...)` closure.
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState);

  /// Registers the repeating render closure for this widget with [props]
  /// automatically typed as [W].
  @protected
  Iterable<YieldItem> build(
    Widget Function(BuildContext context, W props) builder,
  ) => _buildDirective<W>(builder);

  /// Registers [callback] to run whenever the parent widget updates this
  /// element, with `oldProps` and `newProps` automatically typed as [W].
  @protected
  YieldItem onUpdate(void Function(W oldProps, W newProps) callback) =>
      _onUpdateDirective<W>(callback);

  @override
  ComponentElement createElement() => _YieldElement<W>(this as W);
}

/// Inline [YieldWidget] for local generator-driven setup inside standard
/// [StatelessWidget] or [StatefulWidget] trees.
@immutable
class YieldBuilder extends YieldWidget<YieldBuilder> {
  const YieldBuilder({
    super.key,
    required Iterable<YieldItem> Function(
      BuildContext context,
      YieldSetState setState,
    ) setup,
  }) : _setup = setup;

  final Iterable<YieldItem> Function(
    BuildContext context,
    YieldSetState setState,
  ) _setup;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) {
    return _setup(context, setState);
  }
}

class _YieldElement<W extends YieldWidget<W>> extends ComponentElement {
  _YieldElement(W super.widget);

  bool _isInitialized = false;
  bool _isMounted = false;
  bool _isSettingUp = false;
  bool _hasLocalProviders = false;

  final List<VoidCallback> _disposers = <VoidCallback>[];
  final List<void Function(Object oldProps, Object newProps)> _updaters =
      <void Function(Object oldProps, Object newProps)>[];
  final Map<Type, Object> _provided = <Type, Object>{};
  Widget Function(BuildContext context, Object props)? _builder;

  void _setState([VoidCallback? fn]) {
    if (!_isMounted || !mounted) return;
    fn?.call();
    if (!_isSettingUp) {
      markNeedsBuild();
    }
  }

  void _runSetup() {
    _isInitialized = true;
    _isMounted = true;
    _isSettingUp = true;

    try {
      final items = (widget as W).setup(this, _setState);
      for (final item in items) {
        _processItem(item);
      }

      assert(
        _builder != null,
        'YieldWidget.setup() completed without yielding build(...) in $widget.',
      );
    } catch (_) {
      _isSettingUp = false;
      _isMounted = false;
      _cleanupAfterError();
      rethrow;
    }

    _isSettingUp = false;
  }

  void _processItem(YieldItem item) {
    switch (item) {
      case _DisposeItem(:final callback):
        _disposers.add(callback);
      case _WatchItem(:final listenable):
        void listener() => _setState();
        listenable.addListener(listener);
        _disposers.add(() => listenable.removeListener(listener));
      case _ListenItem(:final listenable, :final listener):
        listenable.addListener(listener);
        _disposers.add(() => listenable.removeListener(listener));
      case _UpdateItem(:final callback):
        _updaters.add(callback);
      case _ProvideItem(:final type, :final value, :final managed):
        if (managed && value is YieldState) {
          _disposers.add(value.dispose);
          for (final stateItem in value.setup(this)) {
            _processItem(stateItem);
          }
        }
        if (!_hasLocalProviders) {
          _hasLocalProviders = true;
          final parentScope = getInheritedWidgetOfExactType<_YieldScope>();
          if (parentScope != null) {
            _provided.addAll(parentScope.registry);
          }
        }
        _provided[type] = value;
      case _BuildItem(:final builder):
        assert(
          _builder == null,
          'YieldWidget.setup() yielded build(...) more than once in $widget.',
        );
        _builder = builder;
    }
  }

  void _cleanupAfterError() {
    for (final disposer in _disposers.reversed) {
      try {
        disposer();
      } catch (_) {
        // Best-effort cleanup so the original setup() error is preserved.
      }
    }
    _disposers.clear();
    _updaters.clear();
    _provided.clear();
    _builder = null;
  }

  void _runDisposers() {
    Object? firstError;
    StackTrace? firstStackTrace;
    for (final disposer in _disposers.reversed) {
      try {
        disposer();
      } catch (error, stackTrace) {
        firstError ??= error;
        firstStackTrace ??= stackTrace;
      }
    }
    _disposers.clear();
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStackTrace!);
    }
  }

  @override
  InheritedWidget dependOnInheritedElement(
    InheritedElement ancestor, {
    Object? aspect,
  }) {
    if (_isSettingUp) {
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary(
          'Cannot call dependOnInheritedWidgetOfExactType() during setup().',
        ),
        ErrorDescription(
          '${ancestor.widget.runtimeType} was depended on inside '
          '$widget.setup(), which only runs once on mount and will not '
          're-run when inherited dependencies change.',
        ),
        ErrorHint(
          'Move calls like Theme.of(context) or MediaQuery.of(context) '
          'inside yield* build((context, props) => ...), or use '
          'context.read<T>() for non-listening YieldScope lookups.',
        ),
      ]);
    }
    return super.dependOnInheritedElement(ancestor, aspect: aspect);
  }

  @override
  Widget build() {
    if (!_isInitialized) {
      _runSetup();
    }
    final child = _builder!(this, widget as W);
    if (_provided.isNotEmpty) {
      return _YieldScope(registry: _provided, child: child);
    }
    return child;
  }

  @override
  void update(covariant W newWidget) {
    final oldWidget = widget as W;
    super.update(newWidget);
    assert(widget == newWidget);
    for (final updater in _updaters) {
      updater(oldWidget, newWidget);
    }
    rebuild(force: true);
  }

  @protected
  void debugCheckBeforeSuperUnmount() {}

  @override
  void unmount() {
    _isMounted = false;
    try {
      _runDisposers();
      debugCheckBeforeSuperUnmount();
    } finally {
      _updaters.clear();
      _provided.clear();
      _builder = null;
      super.unmount();
    }
  }
}
