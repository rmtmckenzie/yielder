import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';
import 'package:yielder_riverpod/yielder_riverpod.dart';

class _CounterNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void increment() => state++;
}

final _counterProvider = NotifierProvider<_CounterNotifier, int>(
  _CounterNotifier.new,
);

class _ConsumerCard extends YieldConsumerWidget<_ConsumerCard> {
  const _ConsumerCard({required this.label, required this.onSetup});

  final String label;
  final VoidCallback onSetup;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    onSetup();
    var localTaps = 0;
    var lastTransition = 'init';

    yield onUpdate((oldWidget, newWidget) {
      if (oldWidget.label != newWidget.label) {
        lastTransition = '${oldWidget.label}->${newWidget.label}';
      }
    });

    yield* buildConsumer((context, ref, widget) {
      final globalCount = ref.watch(_counterProvider);
      return Column(
        children: [
          Text('${widget.label}|global:$globalCount|local:$localTaps|$lastTransition'),
          GestureDetector(
            onTap: () => setState(() => localTaps++),
            child: const Text('local+1'),
          ),
          GestureDetector(
            onTap: () => ref.read(_counterProvider.notifier).increment(),
            child: const Text('global+1'),
          ),
        ],
      );
    });
  }
}

class _AnimatedRiverpodCard extends YieldConsumerWidget<_AnimatedRiverpodCard>
    with YieldTickerMixin<_AnimatedRiverpodCard> {
  const _AnimatedRiverpodCard({required this.onRefEffect});

  final ValueChanged<int> onRefEffect;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(
      vsync: vsyncOf(context),
      duration: const Duration(milliseconds: 100),
    );
    yield onDispose(controller.dispose);
    yield listen(controller);
    yield refEffect<int>(context, _counterProvider, (prev, next) {
      onRefEffect(next);
      controller.forward(from: 0);
    });

    yield* buildConsumer((context, ref, widget) {
      final count = ref.watch(_counterProvider);
      return Text('count:$count|anim:${controller.value.toStringAsFixed(1)}');
    });
  }
}

Widget _wrap(Widget child, {ProviderContainer? container}) {
  final tree = Directionality(
    textDirection: TextDirection.ltr,
    child: child,
  );
  if (container != null) {
    return UncontrolledProviderScope(container: container, child: tree);
  }
  return ProviderScope(child: tree);
}

void main() {
  group('yielder_riverpod', () {
    testWidgets('YieldConsumerWidget preserves local state across Riverpod and prop updates', (tester) async {
      var setupCalls = 0;

      await tester.pumpWidget(
        _wrap(_ConsumerCard(label: 'A', onSetup: () => setupCalls++)),
      );

      expect(setupCalls, 1);
      expect(find.text('A|global:0|local:0|init'), findsOneWidget);

      await tester.tap(find.text('local+1'));
      await tester.pump();
      expect(find.text('A|global:0|local:1|init'), findsOneWidget);

      await tester.tap(find.text('global+1'));
      await tester.pump();
      expect(find.text('A|global:1|local:1|init'), findsOneWidget);
      expect(setupCalls, 1);

      // Update parent prop without re-running setup.
      await tester.pumpWidget(
        _wrap(_ConsumerCard(label: 'B', onSetup: () => setupCalls++)),
      );
      expect(setupCalls, 1);
      expect(find.text('B|global:1|local:1|A->B'), findsOneWidget);
    });

    testWidgets('YieldConsumerWidget + YieldTickerMixin + refEffect cleans up on unmount', (tester) async {
      final container = ProviderContainer();
      final observed = <int>[];

      await tester.pumpWidget(
        _wrap(
          _AnimatedRiverpodCard(onRefEffect: observed.add),
          container: container,
        ),
      );

      expect(find.text('count:0|anim:0.0'), findsOneWidget);
      expect(observed, isEmpty);

      container.read(_counterProvider.notifier).increment();
      await tester.pumpAndSettle();

      expect(observed, [1]);
      expect(find.text('count:1|anim:1.0'), findsOneWidget);

      // Unmount closes refEffect subscription and disposes AnimationController cleanly.
      await tester.pumpWidget(
        _wrap(const SizedBox.shrink(), container: container),
      );
      expect(tester.takeException(), isNull);

      container.read(_counterProvider.notifier).increment();
      await tester.pump();
      expect(observed, [1]);

      container.dispose();
    });

    testWidgets('YieldBuilder + renderConsumer works inline with ProviderScope overrides', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            _counterProvider.overrideWith(_FixedTenNotifier.new),
          ],
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: YieldBuilder(
              setup: (context, setState) sync* {
                var bonus = 5;
                yield* renderConsumer((context, ref) {
                  final base = ref.watch(_counterProvider);
                  return GestureDetector(
                    onTap: () => setState(() => bonus++),
                    child: Text('sum:${base + bonus}'),
                  );
                });
              },
            ),
          ),
        ),
      );

      expect(find.text('sum:15'), findsOneWidget);
      await tester.tap(find.text('sum:15'));
      await tester.pump();
      expect(find.text('sum:16'), findsOneWidget);
    });
  });
}

class _FixedTenNotifier extends _CounterNotifier {
  @override
  int build() => 10;
}
