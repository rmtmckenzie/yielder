import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

/// Demonstrates:
/// - `AsyncSlot<T>` provided via `yield provide(...)` and consumed by a child
///   widget via `context.read<AsyncSlot<String>>()`
/// - Exhaustive Dart 3 `switch` over sealed `AsyncState<T>`
/// - Stale-while-revalidate refreshes using `AsyncLoading.previous`
/// - Race-condition protection when starting a fast request after a slow one
class AsyncSlotExample extends YieldWidget<AsyncSlotExample> {
  const AsyncSlotExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = AsyncSlot<String>();
    yield provide(slot);

    Future<void> load({
      required String label,
      required Duration delay,
      bool shouldFail = false,
    }) {
      return slot.run((token) async {
        await Future<void>.delayed(delay);
        if (token.isCancelled) return '';
        if (shouldFail) {
          throw StateError('$label failed');
        }
        return '$label completed (${delay.inMilliseconds}ms)';
      });
    }

    // Trigger an initial load on mount.
    unawaited(
      load(label: 'Initial fetch', delay: const Duration(milliseconds: 250)),
    );

    yield* build((context, widget) {
      return DemoCard(
        title: 'AsyncSlot<T> & Sealed AsyncState<T>',
        subtitle:
            'Click "Slow (600ms)" then immediately "Fast (100ms)" — the stale '
            'slow resolution is automatically discarded.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _AsyncStatusBanner(),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DemoButton(
                  label: 'Slow (600ms)',
                  onPressed: () => load(
                    label: 'Slow request',
                    delay: const Duration(milliseconds: 600),
                  ),
                ),
                DemoButton(
                  label: 'Fast (100ms)',
                  onPressed: () => load(
                    label: 'Fast request',
                    delay: const Duration(milliseconds: 100),
                  ),
                ),
                DemoButton(
                  label: 'Simulate Error',
                  onPressed: () => load(
                    label: 'Error request',
                    delay: const Duration(milliseconds: 150),
                    shouldFail: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    });
  }
}

class _AsyncStatusBanner extends YieldWidget<_AsyncStatusBanner> {
  const _AsyncStatusBanner();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = context.read<AsyncSlot<String>>();
    yield listen(slot);

    yield* build((context, widget) {
      return switch (slot.state) {
        AsyncLoading(:final previous) when previous != null => Text(
            'Status: Refreshing... (previous: $previous)',
            style: const TextStyle(color: Color(0xFF2563EB), fontSize: 15),
          ),
        AsyncLoading() => const Text(
            'Status: Loading...',
            style: TextStyle(color: Color(0xFF2563EB), fontSize: 15),
          ),
        AsyncData(:final value) => Text(
            'Status: $value',
            style: const TextStyle(
              color: Color(0xFF047857),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
        AsyncError(:final error) => Text(
            'Status: Error ($error)',
            style: const TextStyle(color: Color(0xFFDC2626), fontSize: 15),
          ),
      };
    });
  }
}
