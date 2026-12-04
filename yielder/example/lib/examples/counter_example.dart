import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';
import 'package:yielder/yielder.dart' as y;

import '../demo_widgets.dart';

/// Demonstrates:
/// - Basic `YieldWidget` with setup-once local variables and `setState`
/// - `const` widget reuse with isolated element state
/// - Inline `YieldBuilder` inside a standard `StatelessWidget`
class CounterExample extends StatelessWidget {
  const CounterExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DemoCard(
          title: 'YieldWidget & Const Isolation',
          subtitle:
              'Two const CounterCard instances keep independent local state in '
              'their own _YieldElement.',
          child: Row(
            children: [
              Expanded(child: _CounterCard(label: 'Counter A')),
              SizedBox(width: 12),
              Expanded(child: _CounterCard(label: 'Counter B')),
            ],
          ),
        ),
        DemoCard(
          title: 'Inline YieldBuilder',
          subtitle:
              'Add local generator-driven state inside any StatelessWidget '
              'without creating a new class.',
          child: YieldBuilder(
            setup: (context, setState) sync* {
              var taps = 0;

              // Inside a StatelessWidget, `build` refers to StatelessWidget.build,
              // so prefix yielder's `build` directive when using YieldBuilder.
              yield* y.build((context, _) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Inline taps: $taps',
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFF111827),
                      ),
                    ),
                    DemoButton(
                      label: 'Tap',
                      onPressed: () => setState(() => taps++),
                    ),
                  ],
                );
              });
            },
          ),
        ),
      ],
    );
  }
}

class _CounterCard extends YieldWidget<_CounterCard> {
  const _CounterCard({required this.label});

  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    // Runs once on mount; `count` stays alive in lexical scope across rebuilds.
    var count = 0;

    yield* build<_CounterCard>((context, props) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFE5E7EB)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${props.label}: $count',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: Color(0xFF111827),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                DemoButton(
                  label: '+1',
                  onPressed: () => setState(() => count++),
                ),
                const SizedBox(width: 8),
                DemoButton(
                  label: 'Reset',
                  onPressed: count == 0 ? null : () => setState(() => count = 0),
                ),
              ],
            ),
          ],
        ),
      );
    });
  }
}
