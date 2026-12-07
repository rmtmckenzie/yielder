import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

/// Demonstrates:
/// - `YieldTickerMixin` + `vsyncOf(context)`
/// - `AnimationController` with `onDispose(controller.dispose)` and `listen`
/// - `TickerMode` muting/unmuting support
class AnimationExample extends YieldWidget<AnimationExample> {
  const AnimationExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var tickersEnabled = true;

    yield* build((context, widget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DemoCard(
            title: 'YieldTickerMixin & AnimationController',
            subtitle:
                'Mixes in YieldTickerMixin for a TickerProvider, disposes via '
                'onDispose, and respects TickerMode.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TickerMode(
                  enabled: tickersEnabled,
                  child: const _AnimatedProgressBar(),
                ),
                const SizedBox(height: 12),
                DemoButton(
                  label:
                      tickersEnabled ? 'Mute TickerMode' : 'Unmute TickerMode',
                  onPressed: () =>
                      setState(() => tickersEnabled = !tickersEnabled),
                ),
              ],
            ),
          ),
          DemoCard(
            title: 'Inline YieldBuilder.ticker & context.vsync',
            subtitle:
                'Create an AnimationController inline without defining a '
                'separate YieldWidget subclass.',
            child: YieldBuilder.ticker(
              setup: (context, setState) sync* {
                final controller = AnimationController(
                  vsync: context.vsync,
                  duration: const Duration(milliseconds: 400),
                );
                yield onDispose(controller.dispose);
                yield listen(controller);

                yield* render((context) {
                  final pct = (controller.value * 100).round();
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Inline animation: $pct%',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Color(0xFF111827),
                        ),
                      ),
                      DemoButton(
                        label: controller.value > 0.5 ? 'Reset' : 'Play',
                        onPressed: () => controller.value > 0.5
                            ? controller.reverse()
                            : controller.forward(),
                      ),
                    ],
                  );
                });
              },
            ),
          ),
        ],
      );
    });
  }
}

class _AnimatedProgressBar extends YieldWidget<_AnimatedProgressBar>
    with YieldTickerMixin<_AnimatedProgressBar> {
  const _AnimatedProgressBar();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(
      vsync: vsyncOf(context),
      duration: const Duration(milliseconds: 800),
    );
    yield onDispose(controller.dispose);
    yield listen(controller);

    yield* build((context, widget) {
      final percent = (controller.value * 100).round();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Progress: $percent%',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 14,
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFFE5E7EB),
              borderRadius: BorderRadius.circular(7),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: controller.value,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB),
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              DemoButton(
                label: 'Forward',
                onPressed: controller.forward,
              ),
              DemoButton(
                label: 'Reverse',
                onPressed: controller.reverse,
              ),
              DemoButton(
                label: 'Repeat',
                onPressed: () => controller.repeat(reverse: true),
              ),
              DemoButton(
                label: 'Stop',
                onPressed: controller.stop,
              ),
            ],
          ),
        ],
      );
    });
  }
}
