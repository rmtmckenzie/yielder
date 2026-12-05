part of '../yielder.dart';

/// Mixin for [YieldWidget] subclasses that require a [TickerProvider] (for
/// example, to construct an [AnimationController]).
mixin YieldTickerMixin<W extends YieldWidget<W>> on YieldWidget<W> {
  @override
  ComponentElement createElement() {
    assert(
      this is W,
      '$runtimeType must extend YieldWidget<$runtimeType> (got YieldWidget<$W>).',
    );
    return _TickerYieldElement<W>(this as W);
  }

  /// Returns [context] as a [TickerProvider], asserting in debug mode that
  /// [context] comes from a [YieldWidget] mixing in [YieldTickerMixin].
  @protected
  TickerProvider vsyncOf(BuildContext context) {
    assert(
      context is TickerProvider,
      'vsyncOf(context) requires a BuildContext from a YieldWidget '
      'that mixes in YieldTickerMixin.',
    );
    return context as TickerProvider;
  }
}

class _TickerYieldElement<W extends YieldWidget<W>> extends _YieldElement<W>
    implements TickerProvider {
  _TickerYieldElement(super.widget);

  Set<Ticker>? _tickers;
  ValueListenable<TickerModeData>? _tickerModeNotifier;

  @override
  Ticker createTicker(TickerCallback onTick) {
    if (_tickerModeNotifier == null) {
      _updateTickerModeNotifier();
    }
    assert(_tickerModeNotifier != null);
    final values = _tickerModeNotifier!.value;
    _tickers ??= <Ticker>{};
    final result = _YieldTicker(
      onTick,
      this,
      debugLabel: 'created by $widget',
    )
      ..muted = !values.enabled
      ..forceFrames = values.forceFrames;
    _tickers!.add(result);
    return result;
  }

  void _removeTicker(_YieldTicker ticker) {
    assert(_tickers != null);
    assert(_tickers!.contains(ticker));
    _tickers!.remove(ticker);
  }

  void _updateTickers() {
    final tickers = _tickers;
    final notifier = _tickerModeNotifier;
    if (tickers != null && notifier != null) {
      final values = notifier.value;
      final muted = !values.enabled;
      for (final ticker in tickers) {
        ticker
          ..muted = muted
          ..forceFrames = values.forceFrames;
      }
    }
  }

  void _updateTickerModeNotifier() {
    final newNotifier = TickerMode.getValuesNotifier(this);
    if (newNotifier == _tickerModeNotifier) return;
    _tickerModeNotifier?.removeListener(_updateTickers);
    newNotifier.addListener(_updateTickers);
    _tickerModeNotifier = newNotifier;
  }

  @override
  void activate() {
    super.activate();
    if (_tickers != null) {
      _updateTickerModeNotifier();
      _updateTickers();
    }
  }

  @override
  void debugCheckBeforeSuperUnmount() {
    try {
      assert(() {
        final tickers = _tickers;
        if (tickers != null) {
          for (final ticker in tickers) {
            if (ticker.isActive) {
              throw FlutterError.fromParts(<DiagnosticsNode>[
                ErrorSummary('$this was disposed with an active Ticker.'),
                ErrorDescription(
                  '$widget created a Ticker via its YieldTickerMixin, but at '
                  'the time unmount() was called on the element, that Ticker '
                  'was still active. All Tickers must be disposed before '
                  'unmounting.',
                ),
                ErrorHint(
                  'Ensure you yield onDispose(controller.dispose) in setup() '
                  'for every AnimationController or Ticker created.',
                ),
                ticker.describeForError('The offending ticker was'),
              ]);
            }
          }
        }
        return true;
      }());
    } finally {
      _tickerModeNotifier?.removeListener(_updateTickers);
      _tickerModeNotifier = null;
    }
  }
}

class _YieldTicker extends Ticker {
  _YieldTicker(super.onTick, this._creator, {super.debugLabel});

  final _TickerYieldElement<dynamic> _creator;

  @override
  void dispose() {
    _creator._removeTicker(this);
    super.dispose();
  }
}
