import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

/// Demonstrates:
/// - Parent widget updates via `widget` in `build` and `onUpdate`
/// - `YieldWidget.effect((widget) => ...)` reacting to a `YieldValue` with
///   always-fresh widget fields/callbacks
/// - Deterministic LIFO cleanup via `onDisposeWidget` and `widgetOf(context)`
/// - Reading inherited dependencies (`MediaQuery.sizeOf`) safely inside `build`
class WidgetAndLifecycleExample extends YieldWidget<WidgetAndLifecycleExample> {
  const WidgetAndLifecycleExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    const names = ['Alice', 'Bob', 'Charlie'];
    var nameIndex = 0;
    var showTimer = true;
    final disposalLog = <String>[];

    final counter = YieldValue<int>(0);
    yield onDispose(counter.dispose);
    var limit = 3;
    var alertMessage = 'Under limit';

    yield* build((context, widget) {
      // Inherited lookups like MediaQuery.of(context) belong inside build(...),
      // never at the top of setup().
      final width = MediaQuery.sizeOf(context).width.round();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DemoCard(
            title: 'Parent Widget Updates & onUpdate',
            subtitle:
                'Updating parent widget fields re-runs build and fires '
                'onUpdate without re-running setup. Viewport width: ${width}px.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GreetingBanner(name: names[nameIndex]),
                const SizedBox(height: 10),
                DemoButton(
                  label: 'Next Name',
                  onPressed: () => setState(
                    () => nameIndex = (nameIndex + 1) % names.length,
                  ),
                ),
              ],
            ),
          ),
          DemoCard(
            title: 'YieldWidget.effect((widget) => ...)',
            subtitle:
                'Bump the counter past the dynamic limit — effect() always '
                'receives the latest widget instance without capturing stale `this`.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _LimitWatcher(
                  counter: counter,
                  limit: limit,
                  onLimitExceeded: (val, currentLimit) {
                    setState(
                      () => alertMessage =
                          'Exceeded limit $currentLimit (count: $val)',
                    );
                  },
                ),
                const SizedBox(height: 6),
                Text(
                  'Alert: $alertMessage',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF2563EB)),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    DemoButton(
                      label: 'Count +1',
                      onPressed: counter.increment,
                    ),
                    DemoButton(
                      label: 'Raise Limit ($limit -> ${limit + 2})',
                      onPressed: () => setState(() {
                        limit += 2;
                        alertMessage = 'Under limit';
                      }),
                    ),
                  ],
                ),
              ],
            ),
          ),
          DemoCard(
            title: 'onDisposeWidget & widgetOf(context) (LIFO Cleanup)',
            subtitle:
                'Toggle the timer widget off to unmount it and observe reverse '
                'disposal order.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showTimer)
                  _LiveTickerCard(
                    onDisposed: (entry) {
                      disposalLog.add(entry);
                      // Child onDispose callbacks run during finalizeTree()
                      // while the widget tree is locked, so parent UI updates
                      // triggered from disposal must be deferred to the next
                      // frame.
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        setState();
                      });
                    },
                  )
                else
                  const Text(
                    'Timer widget unmounted.',
                    style: TextStyle(color: Color(0xFF6B7280)),
                  ),
                const SizedBox(height: 10),
                DemoButton(
                  label: showTimer ? 'Unmount Timer' : 'Mount Timer',
                  onPressed: () => setState(() => showTimer = !showTimer),
                ),
                if (disposalLog.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Disposal log: ${disposalLog.join(' -> ')}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF374151),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    });
  }
}

class _LimitWatcher extends YieldWidget<_LimitWatcher> {
  const _LimitWatcher({
    required this.counter,
    required this.limit,
    required this.onLimitExceeded,
  });

  final YieldValue<int> counter;
  final int limit;
  final void Function(int value, int limit) onLimitExceeded;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield listen(counter);
    yield effect(counter, (widget) {
      if (counter.value > widget.limit) {
        widget.onLimitExceeded(counter.value, widget.limit);
      }
    });

    yield* build((context, widget) {
      return Text(
        'Count: ${counter.value} / Limit: ${widget.limit}',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: Color(0xFF111827),
        ),
      );
    });
  }
}

class _GreetingBanner extends YieldWidget<_GreetingBanner> {
  const _GreetingBanner({required this.name});

  final String name;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var lastTransition = 'Initial mount';

    yield onUpdate((oldWidget, newWidget) {
      if (oldWidget.name != newWidget.name) {
        lastTransition = '${oldWidget.name} -> ${newWidget.name}';
      }
    });

    yield* build((context, widget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hello, ${widget.name}!',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Last onUpdate: $lastTransition',
            style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
          ),
        ],
      );
    });
  }
}

class _LiveTickerCard extends YieldWidget<_LiveTickerCard> {
  const _LiveTickerCard({required this.onDisposed});

  final ValueChanged<String> onDisposed;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var seconds = 0;
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => seconds++);
    });

    // Registered first, runs second (LIFO).
    // `onDisposeWidget` receives the latest widget instance automatically.
    yield onDisposeWidget((widget) {
      widget.onDisposed('first');
    });
    // Registered second, runs first (LIFO).
    // `widgetOf(context)` also reads the latest widget instance inside any
    // closure in `setup()` (timers, streams, `onDispose`, etc.).
    yield onDispose(() {
      timer.cancel();
      widgetOf(context).onDisposed('timer_canceled');
    });

    yield* build((context, widget) {
      return Text(
        'Elapsed: ${seconds}s',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: Color(0xFF111827),
        ),
      );
    });
  }
}
