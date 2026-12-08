part of '../yielder.dart';

/// Base widget class whose lifecycle, subscriptions, and render closure are
/// declared in a single synchronous generator [setup].
@immutable
abstract class YieldWidget<W extends YieldWidget<W>> extends Widget {
  const YieldWidget({super.key});

  /// Runs once when the underlying element mounts.
  ///
  /// Yield lifecycle directives ([onDispose], [listen], [effect], [onUpdate],
  /// [provide], [provideValue]) and exactly one `yield* build(...)` closure.
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState);

  /// Registers the repeating render closure for this widget with [widget]
  /// automatically typed as [W].
  @protected
  Iterable<YieldItem> build(
    Widget Function(BuildContext context, W widget) builder,
  ) => _buildDirective<W>(builder);

  /// Registers [callback] to run whenever the parent widget updates this
  /// element, with `oldWidget` and `newWidget` automatically typed as [W].
  @protected
  YieldItem onUpdate(void Function(W oldWidget, W newWidget) callback) =>
      _onUpdateDirective<W>(callback);

  /// Returns the latest widget instance for [context], typed as [W].
  ///
  /// Use inside callbacks registered in [setup] (such as `Timer.periodic`,
  /// `Stream.listen`, `Future.then`, or `onDispose`) to avoid capturing a stale
  /// `this`.
  @protected
  W widgetOf(BuildContext context) => context.widget as W;

  /// Registers [callback] to be invoked in reverse (LIFO) order on unmount (or
  /// if [setup] throws mid-execution), passing the latest [W] widget instance.
  @protected
  YieldItem onDisposeWidget(void Function(W widget) callback) =>
      _WidgetDisposeItem((Object w) => callback(w as W));

  /// Attaches [callback] to [listenable] without rebuilding this widget,
  /// passing the latest [W] widget instance whenever [listenable] notifies (or
  /// when [select] changes). Automatically removed on unmount.
  @protected
  YieldItem effect<R>(
    Listenable listenable,
    void Function(W widget) callback, {
    R Function()? select,
    bool Function(R previous, R next)? equals,
  }) => _WidgetEffectItem<R>(
    listenable,
    (Object w) => callback(w as W),
    select: select,
    equals: equals,
  );

  @override
  ComponentElement createElement() {
    assert(
      this is W,
      '$runtimeType must extend YieldWidget<$runtimeType> (got YieldWidget<$W>).',
    );
    return _YieldElement<W>(this as W);
  }
}

/// Inline [YieldWidget] for self-contained local generator-driven setup inside
/// standard [StatelessWidget] or [StatefulWidget] trees.
///
/// Note: [setup] runs once on mount, so avoid capturing mutable or changing
/// variables from an enclosing `build()` method; extract a [YieldWidget]
/// subclass and read from `widget` when parent updates are needed.
@immutable
class YieldBuilder extends YieldWidget<YieldBuilder> {
  const YieldBuilder({
    super.key,
    required Iterable<YieldItem> Function(
      BuildContext context,
      YieldSetState setState,
    ) setup,
  }) : _setup = setup;

  /// Creates an inline [YieldBuilder] whose element implements
  /// [TickerProvider], enabling `AnimationController(vsync: context.vsync)`
  /// without defining a separate widget class.
  const factory YieldBuilder.ticker({
    Key? key,
    required Iterable<YieldItem> Function(
      BuildContext context,
      YieldSetState setState,
    ) setup,
  }) = _TickerYieldBuilder;

  final Iterable<YieldItem> Function(
    BuildContext context,
    YieldSetState setState,
  ) _setup;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) {
    return _setup(context, setState);
  }
}

@immutable
final class _TickerYieldBuilder extends YieldBuilder
    with YieldTickerMixin<YieldBuilder> {
  const _TickerYieldBuilder({super.key, required super.setup});
}

class _YieldElement<W extends YieldWidget<W>> extends ComponentElement
    implements YieldReader, _ScopeLookup {
  _YieldElement(W super.widget);

  @override
  T read<T extends Object>({Object? tag}) =>
      YieldContextExt(this).read<T>(tag: tag);

  @override
  T? maybeRead<T extends Object>({Object? tag}) =>
      YieldContextExt(this).maybeRead<T>(tag: tag);

  @override
  T readKey<T extends Object>(YieldKey<T> key) =>
      YieldContextExt(this).readKey<T>(key);

  @override
  T? maybeReadKey<T extends Object>(YieldKey<T> key) =>
      YieldContextExt(this).maybeReadKey<T>(key);

  @override
  Object? lookupRaw((Type, Object?) key) {
    final local = _provided[key];
    if (local != null) return local;
    return getInheritedWidgetOfExactType<_YieldScope>()?.lookup(key);
  }

  @override
  Listenable? lookupListenable((Type, Object?) key) {
    final local = _provided[key];
    if (local != null) {
      if (local is Listenable) return local;
      return _valueNotifiers.putIfAbsent(key, () => YieldValue<Object>(local));
    }
    var element = getElementForInheritedWidgetOfExactType<_YieldScope>();
    while (element != null) {
      final scope = element.widget as _YieldScope;
      final found = scope.registry[key];
      if (found != null) {
        if (found is Listenable) return found;
        return scope.owner?._notifierForValue(key, found);
      }
      element = scope.parentElement;
    }
    return null;
  }

  YieldValue<Object> _notifierForValue((Type, Object?) key, Object current) {
    return _valueNotifiers.putIfAbsent(key, () => YieldValue<Object>(current));
  }

  bool _isInitialized = false;
  bool _isMounted = false;
  bool _isSettingUp = false;

  final List<VoidCallback> _unsubscribers = <VoidCallback>[];
  final List<VoidCallback> _disposers = <VoidCallback>[];
  final List<void Function(Object oldWidget, Object newWidget)> _updaters =
      <void Function(Object oldWidget, Object newWidget)>[];
  final Map<(Type, Object?), Object> _provided = <(Type, Object?), Object>{};
  final Map<(Type, Object?), YieldValue<Object>> _valueNotifiers =
      <(Type, Object?), YieldValue<Object>>{};
  final Map<(Type, Object?), int> _versions = <(Type, Object?), int>{};
  Map<(Type, Object?), int> _versionsSnapshot = const <(Type, Object?), int>{};
  final Set<(Type, Object?)> _selfWatchedKeys = <(Type, Object?)>{};
  Widget Function(BuildContext context, Object widget)? _builder;
  YieldObserver? _observer;

  // Debug-only inspection metadata (unused and unallocated in release mode).
  int _debugBuildCount = 0;
  List<({Listenable listenable, bool hasSelect})>? _debugListens;
  List<({Listenable listenable, bool hasSelect})>? _debugEffects;
  Set<String>? _debugReads;
  Set<String>? _debugWatches;

  YieldObserver? get _effectiveObserver => kDebugMode
      ? YieldContainer._resolveObserver(_DevToolsBridge.observer, _observer)
      : _observer;

  void _setState([VoidCallback? fn]) {
    if (!_isMounted || !mounted) return;
    fn?.call();
    if (!_isSettingUp) {
      markNeedsBuild();
    }
  }

  void _updateProvidedValue((Type, Object?) key, Object value) {
    if (_provided[key] == value) return;
    _provided[key] = value;
    _versions[key] = (_versions[key] ?? 0) + 1;
    _versionsSnapshot = Map<(Type, Object?), int>.unmodifiable(_versions);
    _valueNotifiers[key]?.value = value;
  }

  void _watchLocal((Type, Object?) key, Object value) {
    if (_isSettingUp) {
      throw FlutterError.fromParts(<DiagnosticsNode>[
        ErrorSummary('Cannot call context.watch() during setup().'),
        ErrorDescription(
          'context.watch<${key.$1}>() was called inside $widget.setup(), '
          'which only runs once on mount.',
        ),
        ErrorHint(
          'Move context.watch<T>() inside yield* build((context, widget) => ...), '
          'or use context.read<T>() + yield listen(...) inside setup().',
        ),
      ]);
    }
    if (value is Listenable && _selfWatchedKeys.add(key)) {
      void listener() => _setState();
      value.addListener(listener);
      _unsubscribers.add(() => value.removeListener(listener));
    }
  }

  void _runSetup() {
    _isInitialized = true;
    _isMounted = true;
    _isSettingUp = true;

    final parentObserver =
        getInheritedWidgetOfExactType<_YieldScope>()?.observer;
    final currentWidget = widget;
    if (currentWidget is YieldScope) {
      _observer = YieldContainer._resolveObserver(
        currentWidget.inheritObserver ? parentObserver : null,
        currentWidget.observer,
      );
    } else {
      _observer = parentObserver;
    }

    try {
      final items = (widget as W).setup(this, _setState);
      for (final item in items) {
        _processItem(item);
      }

      if (_builder == null) {
        throw FlutterError.fromParts(<DiagnosticsNode>[
          ErrorSummary(
            'YieldWidget.setup() completed without yielding build(...) or render(...).',
          ),
          ErrorDescription(
            '$widget finished executing setup() without registering a render closure.',
          ),
          ErrorHint(
            'Ensure setup() yields exactly one `yield* build((context, widget) => ...)` '
            'or `yield* render((context) => ...)` directive.',
          ),
        ]);
      }
    } catch (_) {
      _isSettingUp = false;
      _isMounted = false;
      _cleanupAfterError();
      rethrow;
    }

    _isSettingUp = false;

    if (kDebugMode) {
      _YieldElement<dynamic>? parentYieldElement;
      visitAncestorElements((ancestor) {
        if (ancestor is _YieldElement<dynamic>) {
          parentYieldElement = ancestor;
          return false;
        }
        return true;
      });
      _DevToolsBridge.registerScope(
        owner: this,
        parentOwner: parentYieldElement,
        label: '${widget.runtimeType}',
        kind: widget is YieldScope ? 'YieldScope' : 'YieldWidget',
        provided: _provided,
        valueNotifiers: _valueNotifiers,
        element: this,
      );
    }
  }

  void _processItem(YieldItem item) {
    switch (item) {
      case _DisposeItem(:final callback):
        _disposers.add(callback);
      case _DisposeAllItem(:final callbacks):
        _disposers.addAll(callbacks);
      case _WidgetDisposeItem(:final callback):
        _disposers.add(() => callback(widget));
      case _ListenItem():
        if (kDebugMode) {
          (_debugListens ??= <({Listenable listenable, bool hasSelect})>[]).add(
            (listenable: item.listenable, hasSelect: item.select != null),
          );
        }
        final listener = item._createListener(_setState);
        item.listenable.addListener(listener);
        _unsubscribers.add(() => item.listenable.removeListener(listener));
      case _EffectItem():
        if (kDebugMode) {
          (_debugEffects ??= <({Listenable listenable, bool hasSelect})>[]).add(
            (listenable: item.listenable, hasSelect: item.select != null),
          );
        }
        final listener = item._createListener();
        item.listenable.addListener(listener);
        _unsubscribers.add(() => item.listenable.removeListener(listener));
      case _WidgetEffectItem():
        if (kDebugMode) {
          (_debugEffects ??= <({Listenable listenable, bool hasSelect})>[]).add(
            (listenable: item.listenable, hasSelect: item.select != null),
          );
        }
        final listener = item._createListener(() => widget);
        item.listenable.addListener(listener);
        _unsubscribers.add(() => item.listenable.removeListener(listener));
      case _UpdateItem(:final callback):
        _updaters.add(callback);
      case _ProvideItem(:final type, :final value, :final tag, :final managed):
        final key = (type, tag);
        assert(
          !_provided.containsKey(key),
          'Duplicate provider for $type${tag == null ? '' : ' (tag: $tag)'} '
          'in $widget. Use distinct `tag` values to provide multiple instances '
          'of the same type in one scope.',
        );
        if (managed && value is YieldState) {
          final obs = _effectiveObserver;
          if (obs != null) {
            value._attachObserver(obs);
          }
          _disposers.add(() {
            obs?.onDispose(value, tag: tag);
            value.dispose();
          });
          for (final stateItem in value.setup(this)) {
            _processItem(stateItem);
          }
          obs?.onMount(value, tag: tag);
        }
        _provided[key] = value;
      case _ProvideComputedItem():
        final key = (item.type, item.tag);
        assert(
          !_provided.containsKey(key),
          'Duplicate provider for ${item.type}${item.tag == null ? '' : ' (tag: ${item.tag})'} '
          'in $widget.',
        );
        final cell = item._createCell(this);
        _disposers.add(cell.dispose);
        _provided[key] = cell;
      case _ProvideAsyncComputedItem():
        final key = (item.type, item.tag);
        assert(
          !_provided.containsKey(key),
          'Duplicate provider for ${item.type}${item.tag == null ? '' : ' (tag: ${item.tag})'} '
          'in $widget.',
        );
        final cell = item._createCell(this, observer: _effectiveObserver);
        _disposers.add(cell.dispose);
        _provided[key] = cell;
      case _BuildItem(:final builder):
        assert(
          _builder == null,
          'YieldWidget.setup() yielded build(...) more than once in $widget.',
        );
        _builder = builder;
    }
  }

  void _cleanupAfterError() {
    if (kDebugMode) {
      _DevToolsBridge.unregisterScope(this);
    }
    for (final unsub in _unsubscribers.reversed) {
      try {
        unsub();
      } catch (_) {
        // Best-effort cleanup so the original setup() error is preserved.
      }
    }
    for (final disposer in _disposers.reversed) {
      try {
        disposer();
      } catch (_) {
        // Best-effort cleanup so the original setup() error is preserved.
      }
    }
    _unsubscribers.clear();
    _disposers.clear();
    _updaters.clear();
    _provided.clear();
    for (final n in _valueNotifiers.values) {
      n.dispose();
    }
    _valueNotifiers.clear();
    _versions.clear();
    _versionsSnapshot = const <(Type, Object?), int>{};
    _selfWatchedKeys.clear();
    _isInitialized = false;
    _builder = null;
  }

  void _runDisposers() {
    for (final unsub in _unsubscribers.reversed) {
      try {
        unsub();
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'yielder',
            context: ErrorDescription('while unsubscribing listeners in $this'),
          ),
        );
      }
    }
    _unsubscribers.clear();

    for (final disposer in _disposers.reversed) {
      try {
        disposer();
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'yielder',
            context: ErrorDescription('while running onDispose in $this'),
          ),
        );
      }
    }
    _disposers.clear();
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
          'Move calls like Theme.of(context), MediaQuery.of(context), or '
          'context.watch<T>() inside yield* build((context, widget) => ...), '
          'or use context.read<T>() for non-listening YieldScope lookups.',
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
    if (kDebugMode) {
      _debugBuildCount++;
    }
    final child = _builder!(this, widget as W);
    if (_provided.isNotEmpty || widget is YieldScope) {
      final parentElement =
          getElementForInheritedWidgetOfExactType<_YieldScope>();
      return _YieldScope(
        registry: _provided,
        versions: _versionsSnapshot,
        parentElement: parentElement,
        owner: this,
        observer: _observer,
        child: child,
      );
    }
    return child;
  }

  @override
  void activate() {
    super.activate();
    if (_provided.isNotEmpty || widget is YieldScope) {
      markNeedsBuild();
    }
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
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    if (kDebugMode) {
      if (_provided.isNotEmpty) {
        for (final entry in _provided.entries) {
          final label = _formatRegistryKey(entry.key);
          final raw = entry.value;
          final display = raw is _ScopedValueCell ? raw.currentValue : raw;
          properties.add(DiagnosticsProperty<Object?>(label, display));
        }
      }
      if (_unsubscribers.isNotEmpty) {
        properties.add(IntProperty('subscriptions', _unsubscribers.length));
      }
      if (_debugBuildCount > 0) {
        properties.add(IntProperty('buildCount', _debugBuildCount));
      }
      if (_debugListens != null && _debugListens!.isNotEmpty) {
        properties.add(
          IterableProperty<String>(
            'listens',
            _debugListens!.map((e) => _describeListenableTarget(e.listenable)),
          ),
        );
      }
      if (_debugReads != null && _debugReads!.isNotEmpty) {
        properties.add(IterableProperty<String>('reads', _debugReads!));
      }
      if (_debugWatches != null && _debugWatches!.isNotEmpty) {
        properties.add(IterableProperty<String>('watches', _debugWatches!));
      }
      if (_disposers.isNotEmpty) {
        properties.add(IntProperty('disposers', _disposers.length));
      }
      if (_observer != null) {
        properties.add(
          DiagnosticsProperty<YieldObserver>('observer', _observer),
        );
      }
    }
  }

  @override
  void unmount() {
    _isMounted = false;
    if (kDebugMode) {
      _DevToolsBridge.unregisterScope(this);
    }
    try {
      _runDisposers();
      debugCheckBeforeSuperUnmount();
    } finally {
      _updaters.clear();
      _provided.clear();
      for (final n in _valueNotifiers.values) {
        n.dispose();
      }
      _valueNotifiers.clear();
      _versions.clear();
      _versionsSnapshot = const <(Type, Object?), int>{};
      _selfWatchedKeys.clear();
      _debugListens = null;
      _debugEffects = null;
      _debugReads = null;
      _debugWatches = null;
      _builder = null;
      _observer = null;
      super.unmount();
    }
  }
}
