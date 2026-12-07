import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _CartState extends YieldState {
  _CartState({
    required this.events,
    required this.disposalLog,
  });

  final Stream<int> events;
  final List<String> disposalLog;

  int items = 0;
  int timerTicks = 0;
  int streamEvents = 0;

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      timerTicks++;
    });
    final sub = events.listen((_) {
      streamEvents++;
    });

    yield onDispose(() {
      disposalLog.add('timer_canceled');
      timer.cancel();
    });
    yield onDispose(() {
      disposalLog.add('stream_canceled');
      sub.cancel();
    });
  }

  void addItem() => setState(() => items++);
}

class _CheckoutState extends YieldState {
  int syncedItems = 0;

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final cart = scope.read<_CartState>();
    syncedItems = cart.items;
    yield effect(cart, () {
      setState(() => syncedItems = cart.items);
    });
  }
}

abstract class _ApiClient {
  String get name;
}

class _RealApiClient implements _ApiClient {
  @override
  String get name => 'real';
}

class _MockApiClient implements _ApiClient {
  @override
  String get name => 'mock';
}

class _UnprovidedService {}

class _CartWatcher extends YieldWidget<_CartWatcher> {
  const _CartWatcher({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = context.read<_CartState>();
    yield listen(cart);

    yield* build((context, props) {
      props.onBuild();
      return GestureDetector(
        onTap: cart.addItem,
        child: Text('cart:${cart.items}'),
      );
    });
  }
}

class _StaticSibling extends StatelessWidget {
  const _StaticSibling({required this.onBuild});

  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return const Text('static');
  }
}

class _CheckoutWatcher extends YieldWidget<_CheckoutWatcher> {
  const _CheckoutWatcher();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final checkout = context.read<_CheckoutState>();
    yield listen(checkout);
    yield* build(
      (context, props) => Text('checkout:${checkout.syncedItems}'),
    );
  }
}

class _SimpleState extends YieldState {
  int value = 42;
}

class _DirectProvideWidget extends YieldWidget<_DirectProvideWidget> {
  const _DirectProvideWidget({
    required this.cart,
    required this.label,
    required this.child,
  });

  final _CartState cart;
  final String label;
  final Widget child;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield provide<_CartState>(cart);
    yield provideValue<String>(label);
    yield* build((context, props) => props.child);
  }
}

Widget _wrap(Widget child) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: child,
  );
}

void main() {
  group('YieldScope & Provide', () {
    testWidgets('scoping, selective watch rebuilds, and LIFO disposal of YieldState', (tester) async {
      final streamController = StreamController<int>.broadcast();
      final disposalLog = <String>[];
      late _CartState cartRef;
      var watcherBuilds = 0;
      var siblingBuilds = 0;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_CartState>((_) {
                cartRef = _CartState(
                  events: streamController.stream,
                  disposalLog: disposalLog,
                );
                return cartRef;
              }),
            ],
            child: Column(
              children: [
                _CartWatcher(onBuild: () => watcherBuilds++),
                _StaticSibling(onBuild: () => siblingBuilds++),
              ],
            ),
          ),
        ),
      );

      expect(find.text('cart:0'), findsOneWidget);
      expect(watcherBuilds, 1);
      expect(siblingBuilds, 1);

      await tester.tap(find.text('cart:0'));
      await tester.pump();

      expect(find.text('cart:1'), findsOneWidget);
      expect(watcherBuilds, 2);
      expect(siblingBuilds, 1);

      streamController.add(1);
      await tester.pump(const Duration(milliseconds: 60));
      expect(cartRef.streamEvents, 1);
      expect(cartRef.timerTicks, greaterThanOrEqualTo(1));
      final ticksBeforeUnmount = cartRef.timerTicks;

      // Unmount YieldScope.
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));

      expect(cartRef.disposed, isTrue);
      // Internal disposers must run BEFORE ChangeNotifier.dispose().
      expect(
        disposalLog,
        ['stream_canceled', 'timer_canceled'],
      );

      streamController.add(2);
      await tester.pump(const Duration(milliseconds: 120));
      expect(cartRef.streamEvents, 1);
      expect(cartRef.timerTicks, ticksBeforeUnmount);

      await streamController.close();
    });

    testWidgets('interface binding and nested scope shadowing', (tester) async {
      late String outerName;
      late String innerName;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_ApiClient>((_) => _RealApiClient()),
            ],
            child: Column(
              children: [
                Builder(
                  builder: (context) {
                    outerName = context.read<_ApiClient>().name;
                    return Text('outer:$outerName');
                  },
                ),
                YieldScope(
                  providers: [
                    Provide.create<_ApiClient>((_) => _MockApiClient()),
                  ],
                  child: Builder(
                    builder: (context) {
                      innerName = context.read<_ApiClient>().name;
                      return Text('inner:$innerName');
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(outerName, 'real');
      expect(innerName, 'mock');
      expect(find.text('outer:real'), findsOneWidget);
      expect(find.text('inner:mock'), findsOneWidget);
    });

    testWidgets('nested YieldScope inherits ancestor providers that are not shadowed', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_ApiClient>((_) => _RealApiClient()),
            ],
            child: YieldScope(
              providers: [
                Provide.value<String>('child-config'),
              ],
              child: Builder(
                builder: (context) {
                  final api = context.read<_ApiClient>().name;
                  final cfg = context.read<String>();
                  return Text('$api:$cfg');
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('real:child-config'), findsOneWidget);
    });

    testWidgets('read and maybeRead resolve providers across 3 nested YieldScopes', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_ApiClient>((_) => _RealApiClient()),
            ],
            child: YieldScope(
              providers: [
                Provide.value<int>(7),
              ],
              child: YieldScope(
                providers: [
                  Provide.value<String>('inner'),
                ],
                child: Builder(
                  builder: (context) {
                    final api = context.maybeRead<_ApiClient>()?.name;
                    final numVal = context.maybeRead<int>();
                    final label = context.read<String>();
                    return Text('$api:$numVal:$label');
                  },
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('real:7:inner'), findsOneWidget);
    });

    testWidgets('GlobalKey-reparented nested YieldScope re-merges new parent providers on activate', (tester) async {
      final nestedKey = GlobalKey();
      var innerCreates = 0;

      Widget buildNested() {
        return YieldScope(
          key: nestedKey,
          providers: [
            Provide.create<int>((_) {
              innerCreates++;
              return 99;
            }),
          ],
          child: Builder(
            builder: (context) {
              final api = context.read<_ApiClient>().name;
              final local = context.read<int>();
              return Text('$api:$local');
            },
          ),
        );
      }

      // Mount nested scope under RealApiClient.
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              YieldScope(
                providers: [
                  Provide.create<_ApiClient>((_) => _RealApiClient()),
                ],
                child: buildNested(),
              ),
              YieldScope(
                providers: [
                  Provide.create<_ApiClient>((_) => _MockApiClient()),
                ],
                child: const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );

      expect(find.text('real:99'), findsOneWidget);
      expect(innerCreates, 1);

      // Reparent nested scope under MockApiClient via GlobalKey.
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              YieldScope(
                providers: [
                  Provide.create<_ApiClient>((_) => _RealApiClient()),
                ],
                child: const SizedBox.shrink(),
              ),
              YieldScope(
                providers: [
                  Provide.create<_ApiClient>((_) => _MockApiClient()),
                ],
                child: buildNested(),
              ),
            ],
          ),
        ),
      );

      expect(find.text('mock:99'), findsOneWidget);
      // Confirm the nested scope was reparented (not re-created).
      expect(innerCreates, 1);
    });

    testWidgets('Provide.value does not run setup or dispose on unmount', (tester) async {
      final streamController = StreamController<int>.broadcast();
      final disposalLog = <String>[];
      final externalCart = _CartState(
        events: streamController.stream,
        disposalLog: disposalLog,
      );

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.value<_CartState>(externalCart),
            ],
            child: Builder(
              builder: (context) => Text('${context.read<_CartState>().items}'),
            ),
          ),
        ),
      );

      expect(find.text('0'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(externalCart.disposed, isFalse);
      expect(disposalLog, isEmpty);

      externalCart.dispose();
      await streamController.close();
    });

    testWidgets('cross-state effect updates dependent YieldState without rebuilding scope', (tester) async {
      final streamController = StreamController<int>.broadcast();
      late _CartState cartRef;
      var scopeChildBuilds = 0;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_CartState>((_) {
                cartRef = _CartState(
                  events: streamController.stream,
                  disposalLog: <String>[],
                );
                return cartRef;
              }),
              Provide.create<_CheckoutState>((_) => _CheckoutState()),
            ],
            child: Builder(
              builder: (context) {
                scopeChildBuilds++;
                return const _CheckoutWatcher();
              },
            ),
          ),
        ),
      );

      expect(find.text('checkout:0'), findsOneWidget);
      expect(scopeChildBuilds, 1);

      cartRef.addItem();
      await tester.pump();

      expect(find.text('checkout:1'), findsOneWidget);
      expect(scopeChildBuilds, 1);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      await streamController.close();
    });

    testWidgets('context.read throws descriptive FlutterError when provider is missing', (tester) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) {
              context.read<_UnprovidedService>();
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final exception = tester.takeException();
      expect(exception, isA<FlutterError>());
      expect(exception.toString(), contains('_UnprovidedService'));
    });

    testWidgets('context.maybeRead returns null when absent', (tester) async {
      _UnprovidedService? result = _UnprovidedService();

      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) {
              result = context.maybeRead<_UnprovidedService>();
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(result, isNull);
    });

    testWidgets('top-level provide and provideValue work directly in a YieldWidget', (tester) async {
      final streamController = StreamController<int>.broadcast();
      final cart = _CartState(
        events: streamController.stream,
        disposalLog: <String>[],
      );

      await tester.pumpWidget(
        _wrap(
          _DirectProvideWidget(
            cart: cart,
            label: 'direct',
            child: Builder(
              builder: (context) {
                final c = context.read<_CartState>();
                final l = context.read<String>();
                return Text('$l:${c.items}');
              },
            ),
          ),
        ),
      );

      expect(find.text('direct:0'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(cart.disposed, isTrue);
      await streamController.close();
    });

    testWidgets('parent rebuild updates YieldScope child without re-creating providers', (tester) async {
      var createCalls = 0;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_SimpleState>((_) {
                createCalls++;
                return _SimpleState();
              }),
            ],
            child: Builder(
              builder: (context) => Text('v1:${context.read<_SimpleState>().value}'),
            ),
          ),
        ),
      );

      expect(find.text('v1:42'), findsOneWidget);
      expect(createCalls, 1);

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_SimpleState>((_) {
                createCalls++;
                return _SimpleState();
              }),
            ],
            child: Builder(
              builder: (context) => Text('v2:${context.read<_SimpleState>().value}'),
            ),
          ),
        ),
      );

      expect(find.text('v2:42'), findsOneWidget);
      expect(createCalls, 1);
    });

    testWidgets('tagged providers allow multiple instances of the same type in one scope', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_ApiClient>((_) => _RealApiClient(), tag: 'prod'),
              Provide.create<_ApiClient>((_) => _MockApiClient(), tag: 'mock'),
              Provide.value<String>('untagged'),
              Provide.value<String>('tagged-v', tag: 'special'),
            ],
            child: Builder(
              builder: (context) {
                final prod = context.read<_ApiClient>(tag: 'prod').name;
                final mock = context.read<_ApiClient>(tag: 'mock').name;
                final missing = context.maybeRead<_ApiClient>(tag: 'unknown');
                final plain = context.read<String>();
                final tagged = context.read<String>(tag: 'special');
                return Text('$prod:$mock:$missing:$plain:$tagged');
              },
            ),
          ),
        ),
      );

      expect(find.text('real:mock:null:untagged:tagged-v'), findsOneWidget);
    });

    testWidgets('updating Provide.value on parent rebuild updates value for subsequent reads', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.value<String>('first'),
            ],
            child: Builder(
              builder: (context) => Text(context.read<String>()),
            ),
          ),
        ),
      );

      expect(find.text('first'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.value<String>('second'),
            ],
            child: Builder(
              builder: (context) => Text(context.read<String>()),
            ),
          ),
        ),
      );

      expect(find.text('second'), findsOneWidget);
    });

    testWidgets('duplicate provider for same (type, tag) triggers debug assertion', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.value<String>('a'),
              Provide.value<String>('b'),
            ],
            child: const SizedBox.shrink(),
          ),
        ),
      );

      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets('cached YieldScope instance reparented via GlobalKey updates parent chain (#1)', (tester) async {
      late BuildContext innerContext;
      final cachedNested = YieldScope(
        key: GlobalKey(),
        providers: [
          Provide.value<int>(7),
        ],
        child: Builder(
          builder: (context) {
            innerContext = context;
            return Text(context.read<_ApiClient>().name);
          },
        ),
      );

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              YieldScope(
                providers: [Provide.create<_ApiClient>((_) => _RealApiClient())],
                child: cachedNested,
              ),
              YieldScope(
                providers: [Provide.create<_ApiClient>((_) => _MockApiClient())],
                child: const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
      expect(innerContext.read<_ApiClient>().name, 'real');

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              YieldScope(
                providers: [Provide.create<_ApiClient>((_) => _RealApiClient())],
                child: const SizedBox.shrink(),
              ),
              YieldScope(
                providers: [Provide.create<_ApiClient>((_) => _MockApiClient())],
                child: cachedNested,
              ),
            ],
          ),
        ),
      );
      expect(innerContext.read<_ApiClient>().name, 'mock');
    });

    testWidgets('adding an unknown Provide.value key on YieldScope rebuild triggers assertion (#2)', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const YieldScope(
            providers: [],
            child: SizedBox.shrink(),
          ),
        ),
      );

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [Provide.value<String>('added-later')],
            child: const SizedBox.shrink(),
          ),
        ),
      );

      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets('listen with select and equals only rebuilds when selected slice changes', (tester) async {
      final state = _MultiFieldState();
      var builds = 0;

      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            setup: (context, setState) sync* {
              yield listen(
                state,
                select: () => (state.count, state.tag),
              );
              yield* render((_) {
                builds++;
                return Text('${state.count}:${state.tag}:${state.ignored}');
              });
            },
          ),
        ),
      );

      expect(builds, 1);
      expect(find.text('0:a:0'), findsOneWidget);

      // Mutating unselected field does not trigger rebuild.
      state.bumpIgnored();
      await tester.pump();
      expect(builds, 1);

      // Mutating selected field triggers rebuild.
      state.bumpCount();
      await tester.pump();
      expect(builds, 2);
      expect(find.text('1:a:1'), findsOneWidget);

      // Custom equals: case-insensitive comparison.
      var customBuilds = 0;
      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            key: const ValueKey('custom-equals'),
            setup: (context, setState) sync* {
              yield listen(
                state,
                select: () => state.tag,
                equals: (a, b) => a.toLowerCase() == b.toLowerCase(),
              );
              yield* render((_) {
                customBuilds++;
                return Text(state.tag);
              });
            },
          ),
        ),
      );

      expect(customBuilds, 1);
      state.setTag('A'); // equal case-insensitively
      await tester.pump();
      expect(customBuilds, 1);

      state.setTag('B');
      await tester.pump();
      expect(customBuilds, 2);
      expect(find.text('B'), findsOneWidget);

      state.dispose();
    });

    testWidgets('context.watch reactively updates const descendants for Provide.value without rebuilding siblings', (tester) async {
      var currencyBuilds = 0;
      var localeBuilds = 0;

      // Reuse the exact same child widget instance (simulating a `const`
      // subtree) so parent rebuilds cannot reach descendants directly.
      final subtree = Column(
        children: [
          _ConstTagWatcher(
            tag: #currency,
            onBuild: () => currencyBuilds++,
          ),
          _ConstTagWatcher(
            tag: #locale,
            onBuild: () => localeBuilds++,
          ),
          const _ConstCurrencyText(),
        ],
      );

      Widget buildTree(String currency) {
        return _wrap(
          YieldScope(
            providers: [
              Provide.value<String>(currency, tag: #currency),
              Provide.value<String>('en_US', tag: #locale),
            ],
            child: subtree,
          ),
        );
      }

      await tester.pumpWidget(buildTree('USD'));
      expect(find.text('currency:USD'), findsOneWidget);
      expect(currencyBuilds, 1);
      expect(localeBuilds, 1);

      await tester.pumpWidget(buildTree('EUR'));
      expect(find.text('currency:EUR'), findsOneWidget);
      expect(currencyBuilds, 2);
      // Sibling watching #locale was NOT notified when #currency changed.
      expect(localeBuilds, 1);
    });

    testWidgets('context.watch lazily subscribes to Listenable/YieldState in const StatelessWidget', (tester) async {
      final streamController = StreamController<int>.broadcast();
      late _CartState cartRef;
      var siblingBuilds = 0;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide.create<_CartState>((_) {
                cartRef = _CartState(
                  events: streamController.stream,
                  disposalLog: <String>[],
                );
                return cartRef;
              }),
            ],
            child: Column(
              children: [
                const _StatelessCartText(),
                _StaticSibling(onBuild: () => siblingBuilds++),
              ],
            ),
          ),
        ),
      );

      expect(find.text('stateless-cart:0'), findsOneWidget);
      expect(siblingBuilds, 1);

      cartRef.addItem();
      await tester.pump();

      expect(find.text('stateless-cart:1'), findsOneWidget);
      expect(siblingBuilds, 1);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      await streamController.close();
    });

    testWidgets('context.watch works across nested shadowed YieldScopes', (tester) async {
      Widget buildTree(String currency) {
        return _wrap(
          YieldScope(
            providers: [
              Provide.value<String>(currency, tag: #currency),
              Provide.value<_ApiClient>(_RealApiClient()),
            ],
            child: YieldScope(
              providers: [
                Provide.value<_ApiClient>(_MockApiClient()),
              ],
              child: const _NestedScopeWatcher(),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildTree('USD'));
      expect(find.text('mock:USD:none'), findsOneWidget);

      await tester.pumpWidget(buildTree('JPY'));
      expect(find.text('mock:JPY:none'), findsOneWidget);
    });

    testWidgets('context.watch called inside setup() throws FlutterError', (tester) async {
      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [Provide.value<String>('hello')],
            child: YieldBuilder(
              setup: (context, setState) sync* {
                context.watch<String>();
                yield* render((_) => const SizedBox.shrink());
              },
            ),
          ),
        ),
      );

      final exception = tester.takeException();
      expect(exception, isA<FlutterError>());
      expect(exception.toString(), contains('setup()'));
    });

    testWidgets('Provide.computed diamond graph is glitch-free and reacts to Provide.value updates', (tester) async {
      var totalComputes = 0;
      var shippingComputes = 0;
      late _MultiFieldState cart;

      Widget buildTree(double unitPrice) {
        return _wrap(
          YieldScope(
            providers: [
              Provide.value<double>(unitPrice, tag: #unitPrice),
              Provide.create<_MultiFieldState>((_) {
                cart = _MultiFieldState()..count = 1;
                return cart;
              }),
              Provide.computed<double>(
                tag: #subtotal,
                (s) =>
                    s.watch<_MultiFieldState>().count *
                    s.watch<double>(tag: #unitPrice),
              ),
              Provide.computed<double>(
                tag: #tax,
                (s) => s.watch<double>(tag: #subtotal) * 0.1,
              ),
              Provide.computed<double>(
                tag: #total,
                (s) {
                  totalComputes++;
                  return s.watch<double>(tag: #subtotal) +
                      s.watch<double>(tag: #tax);
                },
              ),
              Provide.computed<bool>(
                tag: #freeShipping,
                (s) => s.watch<double>(tag: #subtotal) >= 50.0,
              ),
              Provide.computed<String>(
                tag: #shippingLabel,
                (s) {
                  shippingComputes++;
                  return s.watch<bool>(tag: #freeShipping) ? 'free' : 'paid';
                },
              ),
            ],
            child: const _ScopedComputedSummary(),
          ),
        );
      }

      await tester.pumpWidget(buildTree(10.0));
      expect(find.text('11.00:paid'), findsOneWidget);
      expect(totalComputes, 1);
      expect(shippingComputes, 1);

      // Bump cart count: total computes ONCE (no diamond glitch), shippingLabel bails out.
      cart.bumpCount();
      await tester.pump();
      expect(find.text('22.00:paid'), findsOneWidget);
      expect(totalComputes, 2);
      expect(shippingComputes, 1);

      // Update Provide.value unitPrice -> crosses $50 threshold!
      await tester.pumpWidget(buildTree(30.0));
      await tester.pump();
      expect(find.text('66.00:free'), findsOneWidget);
      expect(totalComputes, 3);
      expect(shippingComputes, 2);
    });

    testWidgets('Provide.asyncComputed + Provide.computed currency graph cancels prior token on change', (tester) async {
      final rateCompleters = <String, Completer<double>>{};
      final cancelledTokens = <String>[];
      late _MultiFieldState cart;

      Widget buildTree(String currency) {
        return _wrap(
          YieldScope(
            providers: [
              Provide.value<String>(currency, tag: #currency),
              Provide.create<_MultiFieldState>((_) {
                cart = _MultiFieldState()..count = 2;
                return cart;
              }),
              Provide.computed<double>(
                tag: #usdTotal,
                (s) => s.watch<_MultiFieldState>().count * 10.0,
              ),
              Provide.asyncComputed<double>(
                tag: #exchangeRate,
                (s, token) {
                  final target = s.watch<String>(tag: #currency);
                  token.onCancel(() => cancelledTokens.add(target));
                  return (rateCompleters[target] = Completer<double>()).future;
                },
              ),
              Provide.computed<AsyncState<double>>(
                tag: #displayTotal,
                (s) {
                  final usd = s.watch<double>(tag: #usdTotal);
                  final rateState = s.watch<AsyncState<double>>(
                    tag: #exchangeRate,
                  );
                  return switch (rateState) {
                    AsyncData(:final value) => AsyncData(usd * value),
                    AsyncLoading(:final previous) => AsyncLoading(
                        previous: previous != null ? usd * previous : null,
                      ),
                    AsyncError(:final error, :final stackTrace) =>
                      AsyncError(error, stackTrace),
                  };
                },
              ),
            ],
            child: const _ScopedAsyncTotalView(),
          ),
        );
      }

      await tester.pumpWidget(buildTree('USD'));
      expect(find.text('loading'), findsOneWidget);

      rateCompleters['USD']!.complete(1.0);
      await tester.pumpAndSettle();
      expect(find.text('20.00'), findsOneWidget);

      // Updating cart recomputes displayTotal synchronously with 0 new FX fetches.
      cart.bumpCount();
      await tester.pump();
      expect(find.text('30.00'), findsOneWidget);
      expect(rateCompleters.keys, ['USD']);

      // Switch currency to EUR then immediately to JPY -> EUR token is cancelled.
      await tester.pumpWidget(buildTree('EUR'));
      await tester.pump();
      await tester.pumpWidget(buildTree('JPY'));
      await tester.pump();
      expect(cancelledTokens, ['EUR']);

      rateCompleters['JPY']!.complete(150.0);
      await tester.pumpAndSettle();
      expect(find.text('4500.00'), findsOneWidget);
    });

    test('YieldContainer supports provideComputed and provideAsyncComputed without widgets', () async {
      final container = YieldContainer();
      final cart = container.provide(_MultiFieldState()..count = 3);
      container.provideComputed<int>(
        tag: #doubled,
        (s) => s.watch<_MultiFieldState>().count * 2,
      );
      container.provideAsyncComputed<String>(
        tag: #label,
        (s, token) async => 'items:${s.watch<int>(tag: #doubled)}',
      );

      expect(container.read<int>(tag: #doubled), 6);
      await Future<void>.delayed(Duration.zero);
      expect(
        (container.read<AsyncState<String>>(tag: #label) as AsyncData<String>)
            .value,
        'items:6',
      );

      cart.bumpCount();
      expect(container.read<int>(tag: #doubled), 8);
      await Future<void>.delayed(Duration.zero);
      expect(
        (container.read<AsyncState<String>>(tag: #label) as AsyncData<String>)
            .value,
        'items:8',
      );

      container.dispose();
    });

    testWidgets('same sync* setup function works in YieldWidget via context.reader and headless via YieldContainer.mount', (tester) async {
      final disposedInWidget = <String>[];
      final disposedInContainer = <String>[];

      Iterable<YieldItem> sharedSession(
        YieldReader scope,
        List<String> disposeLog,
      ) sync* {
        yield onDispose(() => disposeLog.add('session_closed'));
        final cart = _MultiFieldState()..count = 4;
        yield provide<_MultiFieldState>(cart);
        yield provideComputed<int>(
          tag: #doubled,
          (s) => s.watch<_MultiFieldState>().count * 2,
        );
      }

      // 1. Headless via YieldContainer.mount:
      final headless = YieldContainer()
        ..mount((scope) => sharedSession(scope, disposedInContainer));
      expect(headless.read<int>(tag: #doubled), 8);
      headless.read<_MultiFieldState>().bumpCount();
      expect(headless.read<int>(tag: #doubled), 10);
      headless.dispose();
      expect(disposedInContainer, ['session_closed']);

      // 2. Inside a YieldWidget via yield* sharedSession(context.reader, ...):
      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            setup: (context, setState) sync* {
              yield* sharedSession(context.reader, disposedInWidget);
              yield* render((context) {
                final doubled = context.watch<int>(tag: #doubled);
                final cart = context.read<_MultiFieldState>();
                return GestureDetector(
                  onTap: cart.bumpCount,
                  child: Text('doubled:$doubled'),
                );
              });
            },
          ),
        ),
      );

      expect(find.text('doubled:8'), findsOneWidget);
      await tester.tap(find.text('doubled:8'));
      await tester.pump();
      expect(find.text('doubled:10'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(disposedInWidget, ['session_closed']);
    });
  });
}

class _ScopedComputedSummary extends StatelessWidget {
  const _ScopedComputedSummary();

  @override
  Widget build(BuildContext context) {
    final total = context.watch<double>(tag: #total);
    final label = context.watch<String>(tag: #shippingLabel);
    return Text('${total.toStringAsFixed(2)}:$label');
  }
}

class _ScopedAsyncTotalView extends StatelessWidget {
  const _ScopedAsyncTotalView();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AsyncState<double>>(tag: #displayTotal);
    return Text(switch (state) {
      AsyncData(:final value) => value.toStringAsFixed(2),
      AsyncLoading(:final previous) =>
        previous != null ? 'prev:${previous.toStringAsFixed(2)}' : 'loading',
      AsyncError() => 'error',
    });
  }
}

class _MultiFieldState extends YieldState {
  int count = 0;
  String tag = 'a';
  int ignored = 0;

  void bumpCount() => setState(() => count++);
  void setTag(String next) => setState(() => tag = next);
  void bumpIgnored() => setState(() => ignored++);
}

class _ConstCurrencyText extends StatelessWidget {
  const _ConstCurrencyText();

  @override
  Widget build(BuildContext context) {
    return Text('currency:${context.watch<String>(tag: #currency)}');
  }
}

class _ConstTagWatcher extends StatelessWidget {
  const _ConstTagWatcher({required this.tag, required this.onBuild});

  final Object tag;
  final VoidCallback onBuild;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return Text(context.watch<String>(tag: tag));
  }
}

class _StatelessCartText extends StatelessWidget {
  const _StatelessCartText();

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<_CartState>();
    return Text('stateless-cart:${cart.items}');
  }
}

class _NestedScopeWatcher extends StatelessWidget {
  const _NestedScopeWatcher();

  @override
  Widget build(BuildContext context) {
    final api = context.watch<_ApiClient>().name;
    final currency = context.watch<String>(tag: #currency);
    final missing = context.maybeWatch<String>(tag: #missing) ?? 'none';
    return Text('$api:$currency:$missing');
  }
}
