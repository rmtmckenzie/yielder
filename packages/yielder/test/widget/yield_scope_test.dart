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
  Iterable<YieldItem> setup(BuildContext context) sync* {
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

  @override
  void dispose() {
    disposalLog.add('cart_disposed');
    super.dispose();
  }
}

class _CheckoutState extends YieldState {
  int syncedItems = 0;

  @override
  Iterable<YieldItem> setup(BuildContext context) sync* {
    final cart = context.read<_CartState>();
    syncedItems = cart.items;
    yield listen(cart, () {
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
    yield watch(cart);

    yield* build<_CartWatcher>((context, props) {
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
    yield watch(checkout);
    yield* build<_CheckoutWatcher>(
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
    yield* provide<_CartState>(cart, context);
    yield provideValue<String>(label);
    yield* build<_DirectProvideWidget>((context, props) => props.child);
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
              Provide<_CartState>((_) {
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
        ['stream_canceled', 'timer_canceled', 'cart_disposed'],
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
              Provide<_ApiClient>((_) => _RealApiClient()),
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
                    Provide<_ApiClient>((_) => _MockApiClient()),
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
              Provide<_ApiClient>((_) => _RealApiClient()),
            ],
            child: YieldScope(
              providers: const [
                Provide<String>.value('child-config'),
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
              Provide<_CartState>.value(externalCart),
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

    testWidgets('cross-state listen updates dependent YieldState without rebuilding scope', (tester) async {
      final streamController = StreamController<int>.broadcast();
      late _CartState cartRef;
      var scopeChildBuilds = 0;

      await tester.pumpWidget(
        _wrap(
          YieldScope(
            providers: [
              Provide<_CartState>((_) {
                cartRef = _CartState(
                  events: streamController.stream,
                  disposalLog: <String>[],
                );
                return cartRef;
              }),
              Provide<_CheckoutState>((_) => _CheckoutState()),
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
              Provide<_SimpleState>((_) {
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
              Provide<_SimpleState>((_) {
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
  });
}
