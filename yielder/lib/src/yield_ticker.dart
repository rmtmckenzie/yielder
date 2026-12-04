part of '../yielder.dart';

/// Mixin for [YieldWidget] subclasses that require a [TickerProvider] (for
/// example, to construct an [AnimationController]).
mixin YieldTickerMixin<W extends YieldWidget<W>> on YieldWidget<W> {
  @override
  ComponentElement createElement() => _TickerYieldElement<W>(this as W);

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
  bool _tickerModeEnabled = true;

  @override
  Ticker createTicker(TickerCallback onTick) {
    _tickers ??= <Ticker>{};
    final result = _YieldTicker(
      onTick,
      this,
      debugLabel: 'created by $widget',
    )..muted = !_tickerModeEnabled;
    _tickers!.add(result);
    return result;
  }

  void _removeTicker(_YieldTicker ticker) {
    assert(_tickers != null);
    assert(_tickers!.contains(ticker));
    _tickers!.remove(ticker);
  }

  void _updateTickerMode() {
    final mode = TickerMode.valuesOf(this);
    _tickerModeEnabled = mode.enabled;
    final tickers = _tickers;
    if (tickers != null) {
      for (final ticker in tickers) {
        ticker.muted = !mode.enabled;
      }
    }
  }

  @override
  Widget build() {
    final result = super.build();
    _updateTickerMode();
    return result;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateTickerMode();
  }

  @override
  void debugCheckBeforeSuperUnmount() {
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
