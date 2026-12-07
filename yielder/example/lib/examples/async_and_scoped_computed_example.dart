import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

class _FxCartState extends YieldState {
  int items = 1;
  void addItem() => setState(() => items++);
}

class _UploadQueueState extends YieldState {
  final uploads = AsyncPool<String, String>();

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    yield onDispose(uploads.dispose);
  }

  void startUpload(String id, {Duration delay = const Duration(milliseconds: 200)}) {
    unawaited(
      uploads.run(id, (token) async {
        await Future<void>.delayed(delay);
        if (token.isCancelled) return 'cancelled';
        return 'Uploaded $id';
      }),
    );
  }
}

/// Demonstrates:
/// - `Provide.computed` + `Provide.asyncComputed` currency exchange-rate graph
/// - `AsyncSlot.bindStream(...)` switching between simulated folder streams
/// - `AsyncPool<String, String>` concurrent per-ID uploads with `CancelToken`
class AsyncAndScopedComputedExample
    extends YieldWidget<AsyncAndScopedComputedExample> {
  const AsyncAndScopedComputedExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var currency = 'USD';
    var fxFetches = 0;

    yield* build((context, widget) {
      return YieldScope(
        providers: [
          .value<String>(currency, tag: #currency),
          .create<_FxCartState>((_) => _FxCartState()),
          .create<_UploadQueueState>((_) => _UploadQueueState()),
          // 1. Sync computed — depends ONLY on _FxCartState.
          .computed<double>(
            tag: #usdTotal,
            (scope) => scope.watch<_FxCartState>().items * 10.0,
          ),
          // 2. Async computed — depends ONLY on #currency (never refetches when cart changes).
          .asyncComputed<double>(
            tag: #exchangeRate,
            (scope, token) async {
              final target = scope.watch<String>(tag: #currency);
              fxFetches++;
              await Future<void>.delayed(const Duration(milliseconds: 80));
              return switch (target) {
                'EUR' => 0.9,
                'JPY' => 150.0,
                _ => 1.0,
              };
            },
          ),
          // 3. Downstream sync computed combining sync #usdTotal + async #exchangeRate.
          .computed<AsyncState<double>>(
            tag: #displayTotal,
            (scope) {
              final usd = scope.watch<double>(tag: #usdTotal);
              final rateState = scope.watch<AsyncState<double>>(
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DemoCard(
              title: 'Provide.computed + Provide.asyncComputed',
              subtitle:
                  'Adding cart items recomputes #displayTotal with 0 FX '
                  'fetches; switching currency refetches #exchangeRate.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _CurrencyCheckoutView(),
                  const SizedBox(height: 6),
                  Text(
                    'FX fetches: $fxFetches',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF6B7280),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final code in ['USD', 'EUR', 'JPY'])
                        DemoButton(
                          label: code,
                          active: currency == code,
                          onPressed: () => setState(() => currency = code),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const DemoCard(
              title: 'AsyncSlot.bindStream',
              subtitle:
                  'Switch folders to re-bind a live stream while preserving '
                  'previous data during transitions.',
              child: _FolderStreamDemo(),
            ),
            const DemoCard(
              title: 'AsyncPool<String, String> Concurrent Uploads',
              subtitle:
                  'Each attachment gets its own cancellable AsyncSlot keyed by '
                  'ID with explicit evict().',
              child: _UploadPoolDemo(),
            ),
          ],
        ),
      );
    });
  }
}

class _CurrencyCheckoutView extends StatelessWidget {
  const _CurrencyCheckoutView();

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<_FxCartState>();
    final currency = context.watch<String>(tag: #currency);
    final totalState = context.watch<AsyncState<double>>(tag: #displayTotal);

    final totalText = switch (totalState) {
      AsyncData(:final value) => '$currency ${value.toStringAsFixed(2)}',
      AsyncLoading(:final previous) when previous != null =>
        'Updating... (prev: ${previous.toStringAsFixed(2)})',
      AsyncLoading() => 'Fetching rate...',
      AsyncError(:final error) => 'Error: $error',
    };

    return Row(
      children: [
        Expanded(
          child: Text(
            'Items: ${cart.items} | Total: $totalText',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111827),
            ),
          ),
        ),
        DemoButton(label: 'Add Item', onPressed: cart.addItem),
      ],
    );
  }
}

class _FolderStreamDemo extends YieldWidget<_FolderStreamDemo> {
  const _FolderStreamDemo();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final folder = YieldValue<String>('Inbox');
    final slot = AsyncSlot<String>();
    yield onDisposeAll([folder.dispose, slot.dispose]);

    Stream<String> watchFolder(String name) async* {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      yield '$name: 3 notes';
    }

    slot.bindStream(watchFolder(folder.value));
    yield listen(folder);
    yield listen(slot);
    yield effect(folder, (_) => slot.bindStream(watchFolder(folder.value)));

    yield* build((context, widget) {
      final status = switch (slot.state) {
        AsyncData(:final value) => value,
        AsyncLoading(:final previous) when previous != null =>
          'Switching... ($previous)',
        AsyncLoading() => 'Opening folder...',
        AsyncError(:final error) => 'Error: $error',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Stream: $status',
            style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final name in ['Inbox', 'Work', 'Archive'])
                DemoButton(
                  label: name,
                  active: folder.value == name,
                  onPressed: () => folder.value = name,
                ),
            ],
          ),
        ],
      );
    });
  }
}

class _UploadPoolDemo extends StatelessWidget {
  const _UploadPoolDemo();

  @override
  Widget build(BuildContext context) {
    final queue = context.read<_UploadQueueState>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final id in ['photo_1.png', 'report.pdf']) ...[
          _UploadRow(id: id, queue: queue),
          const SizedBox(height: 6),
        ],
      ],
    );
  }
}

class _UploadRow extends YieldWidget<_UploadRow> {
  const _UploadRow({required this.id, required this.queue});

  final String id;
  final _UploadQueueState queue;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield listen(queue.uploads);
    yield* build((context, widget) {
      final state = widget.queue.uploads.stateOf(widget.id);
      final label = switch (state) {
        null => 'Idle',
        AsyncLoading() => 'Uploading...',
        AsyncData(:final value) => value,
        AsyncError(:final error) => 'Error: $error',
      };
      return Row(
        children: [
          Expanded(
            child: Text(
              '${widget.id}: $label',
              style: const TextStyle(fontSize: 13, color: Color(0xFF111827)),
            ),
          ),
          DemoButton(
            label: 'Upload',
            onPressed: () => widget.queue.startUpload(widget.id),
          ),
          const SizedBox(width: 6),
          DemoButton(
            label: 'Evict',
            onPressed: state == null
                ? null
                : () => widget.queue.uploads.evict(widget.id),
          ),
        ],
      );
    });
  }
}
