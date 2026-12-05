import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

/// Demonstrates:
/// - Parent prop updates via `props` in `build` and `onUpdate`
/// - Deterministic LIFO cleanup via `onDispose` (timers)
/// - Reading inherited dependencies (`MediaQuery.sizeOf`) safely inside `build`
class PropsAndLifecycleExample extends YieldWidget<PropsAndLifecycleExample> {
  const PropsAndLifecycleExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    const names = ['Alice', 'Bob', 'Charlie'];
    var nameIndex = 0;
    var showTimer = true;
    final disposalLog = <String>[];

    yield* build((context, props) {
      // Inherited lookups like MediaQuery.of(context) belong inside build(...),
      // never at the top of setup().
      final width = MediaQuery.sizeOf(context).width.round();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DemoCard(
            title: 'Parent Props & onUpdate',
            subtitle:
                'Updating parent props re-runs build and fires onUpdate '
                'without re-running setup. Viewport width: ${width}px.',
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
            title: 'onDispose (LIFO Resource Cleanup)',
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

class _GreetingBanner extends YieldWidget<_GreetingBanner> {
  const _GreetingBanner({required this.name});

  final String name;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var lastTransition = 'Initial mount';

    yield onUpdate((oldProps, newProps) {
      if (oldProps.name != newProps.name) {
        lastTransition = '${oldProps.name} -> ${newProps.name}';
      }
    });

    yield* build((context, props) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Hello, ${props.name}!',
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
    // Read the latest widget via `context.widget` instead of capturing `this`.
    yield onDispose(() {
      (context.widget as _LiveTickerCard).onDisposed('first');
    });
    // Registered second, runs first (LIFO).
    yield onDispose(() {
      timer.cancel();
      (context.widget as _LiveTickerCard).onDisposed('timer_canceled');
    });

    yield* build((context, props) {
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
