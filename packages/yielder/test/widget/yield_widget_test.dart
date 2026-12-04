import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _CounterWidget extends YieldWidget<_CounterWidget> {
  const _CounterWidget({this.onSetup, this.onBuild});

  final VoidCallback? onSetup;
  final VoidCallback? onBuild;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    onSetup?.call();
    var count = 0;

    yield* build<_CounterWidget>((context, props) {
      props.onBuild?.call();
      return GestureDetector(
        onTap: () => setState(() => count++),
        child: Text('$count'),
      );
    });
  }
}

class _ConstCounterCard extends YieldWidget<_ConstCounterCard> {
  const _ConstCounterCard({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    yield* build<_ConstCounterCard>(
      (context, props) => GestureDetector(
        onTap: () => setState(() => count++),
        child: Text('$count'),
      ),
    );
  }
}

class _DisposableWidget extends YieldWidget<_DisposableWidget> {
  const _DisposableWidget({
    required this.log,
    required this.stream,
    required this.onEvent,
  });

  final List<String> log;
  final Stream<int> stream;
  final ValueChanged<int> onEvent;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    final subscription = stream.listen(onEvent);

    yield onDispose(() => log.add('first'));
    yield onDispose(() => log.add('second'));
    yield onDispose(controller.dispose);
    yield onDispose(() => subscription.cancel());

    yield* build<_DisposableWidget>((context, props) => const SizedBox.shrink());
  }
}

class _ThrowingSetupWidget extends YieldWidget<_ThrowingSetupWidget> {
  const _ThrowingSetupWidget({required this.onCleanup});

  final VoidCallback onCleanup;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(onCleanup);
    throw StateError('setup exploded');
  }
}

class _GreetingWidget extends YieldWidget<_GreetingWidget> {
  const _GreetingWidget({
    super.key,
    required this.name,
    required this.onSetup,
    required this.onPropsUpdated,
  });

  final String name;
  final VoidCallback onSetup;
  final void Function(String oldName, String newName) onPropsUpdated;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    onSetup();
    yield onUpdate<_GreetingWidget>((oldProps, newProps) {
      onPropsUpdated(oldProps.name, newProps.name);
    });
    yield* build<_GreetingWidget>((context, props) => Text(props.name));
  }
}

class _MediaQueryReaderInBuild extends YieldWidget<_MediaQueryReaderInBuild> {
  const _MediaQueryReaderInBuild({required this.onSetup});

  final VoidCallback onSetup;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    onSetup();
    yield* build<_MediaQueryReaderInBuild>((context, props) {
      final brightness = MediaQuery.of(context).platformBrightness;
      return Text(brightness.name);
    });
  }
}

class _MediaQueryReaderInSetup extends YieldWidget<_MediaQueryReaderInSetup> {
  const _MediaQueryReaderInSetup();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    // Mistakenly calling MediaQuery.of(context) directly in setup().
    final brightness = MediaQuery.of(context).platformBrightness;
    yield* build<_MediaQueryReaderInSetup>(
      (context, props) => Text(brightness.name),
    );
  }
}

class _AsyncCompleterWidget extends YieldWidget<_AsyncCompleterWidget> {
  const _AsyncCompleterWidget({
    required this.completer,
    required this.onMutate,
  });

  final Completer<String> completer;
  final VoidCallback onMutate;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var label = 'pending';
    completer.future.then((value) {
      setState(() {
        onMutate();
        label = value;
      });
    });

    yield* build<_AsyncCompleterWidget>((context, props) => Text(label));
  }
}

class _NoBuildWidget extends YieldWidget<_NoBuildWidget> {
  const _NoBuildWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(() {});
  }
}

class _DoubleBuildWidget extends YieldWidget<_DoubleBuildWidget> {
  const _DoubleBuildWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build<_DoubleBuildWidget>((context, props) => const SizedBox());
    yield* build<_DoubleBuildWidget>((context, props) => const SizedBox());
  }
}

class _SetStateDuringSetupWidget extends YieldWidget<_SetStateDuringSetupWidget> {
  const _SetStateDuringSetupWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var value = 'initial';
    setState(() => value = 'updated-in-setup');
    yield* build<_SetStateDuringSetupWidget>((context, props) => Text(value));
  }
}

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) {
  return MediaQuery(
    data: MediaQueryData(platformBrightness: brightness),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: child,
    ),
  );
}

void main() {
  group('YieldWidget basic rendering & local state', () {
    testWidgets('updates local state via setState without re-running setup', (tester) async {
      var setupCalls = 0;
      var buildCalls = 0;

      await tester.pumpWidget(
        _wrap(
          _CounterWidget(
            onSetup: () => setupCalls++,
            onBuild: () => buildCalls++,
          ),
        ),
      );

      expect(find.text('0'), findsOneWidget);
      expect(setupCalls, 1);
      expect(buildCalls, 1);

      await tester.tap(find.text('0'));
      await tester.pump();

      expect(find.text('1'), findsOneWidget);
      expect(setupCalls, 1);
      expect(buildCalls, 2);
    });

    testWidgets('const widgets maintain isolated element state', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Row(
            children: [
              _ConstCounterCard(key: Key('first')),
              _ConstCounterCard(key: Key('second')),
            ],
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('first')));
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const Key('first')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('second')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('YieldBuilder supports inline local setup', (tester) async {
      var setupCalls = 0;

      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            setup: (context, setState) sync* {
              setupCalls++;
              var count = 0;
              yield* build((context, _) {
                return GestureDetector(
                  onTap: () => setState(() => count++),
                  child: Text('builder:$count'),
                );
              });
            },
          ),
        ),
      );

      expect(find.text('builder:0'), findsOneWidget);
      expect(setupCalls, 1);

      await tester.tap(find.text('builder:0'));
      await tester.pump();

      expect(find.text('builder:1'), findsOneWidget);
      expect(setupCalls, 1);
    });

    testWidgets('calling setState synchronously inside setup mutates without error', (tester) async {
      await tester.pumpWidget(_wrap(const _SetStateDuringSetupWidget()));
      expect(find.text('updated-in-setup'), findsOneWidget);
    });
  });

  group('Disposal order & resource cleanup', () {
    testWidgets('runs onDispose callbacks in strict LIFO order and cancels subscriptions', (tester) async {
      final log = <String>[];
      final streamController = StreamController<int>.broadcast();
      final received = <int>[];

      await tester.pumpWidget(
        _wrap(
          _DisposableWidget(
            log: log,
            stream: streamController.stream,
            onEvent: received.add,
          ),
        ),
      );

      streamController.add(1);
      await tester.pump();
      expect(received, [1]);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));

      expect(log, ['second', 'first']);

      streamController.add(2);
      await tester.pump();
      expect(received, [1]);

      await streamController.close();
    });

    testWidgets('partial-setup exception runs already-registered disposers', (tester) async {
      var cleanedUp = false;

      await tester.pumpWidget(
        _wrap(_ThrowingSetupWidget(onCleanup: () => cleanedUp = true)),
      );

      final exception = tester.takeException();
      expect(exception, isA<StateError>());
      expect(cleanedUp, isTrue);
    });

    testWidgets('disposer throwing during unmount still runs remaining disposers', (tester) async {
      final log = <String>[];

      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            setup: (context, setState) sync* {
              yield onDispose(() => log.add('first'));
              yield onDispose(() {
                log.add('throwing');
                throw StateError('dispose boom');
              });
              yield* build((context, _) => const SizedBox.shrink());
            },
          ),
        ),
      );

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));

      expect(tester.takeException(), isA<StateError>());
      expect(log, ['throwing', 'first']);
    });
  });

  group('Parent prop updates', () {
    testWidgets('invokes onUpdate and updates build props without re-running setup', (tester) async {
      var setupCalls = 0;
      final updates = <(String, String)>[];

      await tester.pumpWidget(
        _wrap(
          _GreetingWidget(
            key: const ValueKey('greeting'),
            name: 'Alice',
            onSetup: () => setupCalls++,
            onPropsUpdated: (oldName, newName) => updates.add((oldName, newName)),
          ),
        ),
      );

      expect(find.text('Alice'), findsOneWidget);
      expect(setupCalls, 1);
      expect(updates, isEmpty);

      await tester.pumpWidget(
        _wrap(
          _GreetingWidget(
            key: const ValueKey('greeting'),
            name: 'Bob',
            onSetup: () => setupCalls++,
            onPropsUpdated: (oldName, newName) => updates.add((oldName, newName)),
          ),
        ),
      );

      expect(find.text('Bob'), findsOneWidget);
      expect(setupCalls, 1);
      expect(updates, [('Alice', 'Bob')]);
    });
  });

  group('Inherited dependency updates', () {
    testWidgets('MediaQuery.of inside build updates without re-running setup', (tester) async {
      var setupCalls = 0;

      await tester.pumpWidget(
        _wrap(
          _MediaQueryReaderInBuild(onSetup: () => setupCalls++),
          brightness: Brightness.light,
        ),
      );

      expect(find.text('light'), findsOneWidget);
      expect(setupCalls, 1);

      await tester.pumpWidget(
        _wrap(
          _MediaQueryReaderInBuild(onSetup: () => setupCalls++),
          brightness: Brightness.dark,
        ),
      );

      expect(find.text('dark'), findsOneWidget);
      expect(setupCalls, 1);
    });

    testWidgets('MediaQuery.of directly inside setup throws helpful FlutterError', (tester) async {
      await tester.pumpWidget(
        _wrap(const _MediaQueryReaderInSetup(), brightness: Brightness.light),
      );

      final exception = tester.takeException();
      expect(exception, isA<FlutterError>());
      expect(exception.toString(), contains('yield* build'));
    });
  });

  group('Async & unmounted safety', () {
    testWidgets('setState after unmount is a safe no-op', (tester) async {
      final completer = Completer<String>();
      var mutated = false;

      await tester.pumpWidget(
        _wrap(
          _AsyncCompleterWidget(
            completer: completer,
            onMutate: () => mutated = true,
          ),
        ),
      );

      expect(find.text('pending'), findsOneWidget);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));

      completer.complete('done');
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(mutated, isFalse);
    });
  });

  group('Hot reload simulation', () {
    testWidgets('reassembleApplication re-runs build while preserving local state', (tester) async {
      var setupCalls = 0;
      var buildCalls = 0;

      await tester.pumpWidget(
        _wrap(
          _CounterWidget(
            onSetup: () => setupCalls++,
            onBuild: () => buildCalls++,
          ),
        ),
      );

      for (var i = 0; i < 5; i++) {
        await tester.tap(find.text('$i'));
        await tester.pump();
      }
      expect(find.text('5'), findsOneWidget);
      expect(setupCalls, 1);
      final buildsBeforeReload = buildCalls;

      final reassembleFuture = tester.binding.reassembleApplication();
      await tester.pump();
      await reassembleFuture;

      expect(find.text('5'), findsOneWidget);
      expect(setupCalls, 1);
      expect(buildCalls, greaterThan(buildsBeforeReload));
    });
  });

  group('Directive validation assertions', () {
    testWidgets('omitting yield* build(...) triggers assertion error', (tester) async {
      await tester.pumpWidget(_wrap(const _NoBuildWidget()));
      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets('yielding build(...) twice triggers assertion error', (tester) async {
      await tester.pumpWidget(_wrap(const _DoubleBuildWidget()));
      expect(tester.takeException(), isA<AssertionError>());
    });
  });
}
