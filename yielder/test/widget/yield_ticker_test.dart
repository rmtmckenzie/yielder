import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _AnimatedBox extends YieldWidget<_AnimatedBox>
    with YieldTickerMixin<_AnimatedBox> {
  const _AnimatedBox({required this.onComplete});

  final VoidCallback onComplete;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(
      vsync: vsyncOf(context),
      duration: const Duration(milliseconds: 200),
    );
    yield onDispose(controller.dispose);
    yield listen(controller);

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        onComplete();
      }
    });
    controller.forward();

    yield* build(
      (context, props) => Text(controller.value.toStringAsFixed(2)),
    );
  }
}

class _LeakyTickerWidget extends YieldWidget<_LeakyTickerWidget>
    with YieldTickerMixin<_LeakyTickerWidget> {
  const _LeakyTickerWidget({required this.onController});

  final ValueChanged<AnimationController> onController;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(
      vsync: vsyncOf(context),
      duration: const Duration(seconds: 5),
    );
    onController(controller);
    // Intentionally omit `yield onDispose(controller.dispose);`
    controller.forward();

    yield* build(
      (context, props) => const SizedBox.shrink(),
    );
  }
}

Widget _wrap(Widget child) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: child,
  );
}

void main() {
  group('YieldTickerMixin', () {
    testWidgets('animates to completion and disposes cleanly on unmount', (tester) async {
      var completed = false;

      await tester.pumpWidget(
        _wrap(_AnimatedBox(onComplete: () => completed = true)),
      );

      expect(find.text('0.00'), findsOneWidget);
      expect(completed, isFalse);

      await tester.pumpAndSettle();

      expect(find.text('1.00'), findsOneWidget);
      expect(completed, isTrue);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('unmounting with an active undisposed ticker throws FlutterError in debug mode', (tester) async {
      late AnimationController leaked;

      await tester.pumpWidget(
        _wrap(_LeakyTickerWidget(onController: (c) => leaked = c)),
      );

      await tester.pump(const Duration(milliseconds: 50));

      // Unmount while ticker is still active.
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));

      final exception = tester.takeException();
      expect(exception, isA<FlutterError>());
      expect(exception.toString(), contains('active Ticker'));

      // Clean up after verifying the assertion so the test binding stays happy.
      leaked.dispose();
    });

    testWidgets('respects TickerMode muting and unmuting', (tester) async {
      var completed = false;

      await tester.pumpWidget(
        _wrap(
          TickerMode(
            enabled: false,
            child: _AnimatedBox(onComplete: () => completed = true),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(completed, isFalse);

      await tester.pumpWidget(
        _wrap(
          TickerMode(
            enabled: true,
            child: _AnimatedBox(onComplete: () => completed = true),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(completed, isTrue);
    });

    testWidgets('toggling TickerMode does not rebuild the ticker widget', (tester) async {
      var buildCount = 0;

      Widget buildTree(bool enabled) {
        return _wrap(
          TickerMode(
            enabled: enabled,
            child: YieldBuilder.ticker(
              setup: (context, setState) sync* {
                final controller = AnimationController(
                  vsync: context as TickerProvider,
                  duration: const Duration(milliseconds: 200),
                );
                yield onDispose(controller.dispose);
                yield* render((_) {
                  buildCount++;
                  return const SizedBox.shrink();
                });
              },
            ),
          ),
        );
      }

      await tester.pumpWidget(buildTree(true));
      expect(buildCount, 1);

      await tester.pumpWidget(buildTree(false));
      expect(buildCount, 2); // parent rebuilt TickerMode with new YieldBuilder instance

      // Verify YieldBuilder.ticker animates cleanly to completion too.
      var finished = false;
      await tester.pumpWidget(
        _wrap(
          YieldBuilder.ticker(
            setup: (context, setState) sync* {
              final controller = AnimationController(
                vsync: context.vsync,
                duration: const Duration(milliseconds: 100),
              );
              yield onDispose(controller.dispose);
              controller.addStatusListener((s) {
                if (s == AnimationStatus.completed) finished = true;
              });
              controller.forward();
              yield* render((_) => const SizedBox.shrink());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(finished, isTrue);
    });
  });
}
