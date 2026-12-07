import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

const _appNameKey = YieldKey<String>('appName');
const _counterStoreKey = YieldKey<_AuditCounterStore>('auditCounter');

class _AuditCounterStore extends YieldStore<int> {
  _AuditCounterStore() : super(0);

  void increment() => emit(value + 1, action: 'increment');
  void decrement() => emit(value > 0 ? value - 1 : 0, action: 'decrement');
  void reset() => emit(0, action: 'reset');
}

class _LiveLogObserver(final YieldValue<List<String>> entries)
    extends YieldObserver {

  void _record(String line) {
    final next = <String>[...entries.value, line];
    if (next.length > 6) {
      next.removeAt(0);
    }
    entries.value = next;
  }

  @override
  void onMount(YieldState state, {Object? tag}) =>
      _record('mount ${state.runtimeType}');

  @override
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) =>
      _record('store ${action ?? 'emit'}: $previous -> $next');
}

/// Demonstrates `YieldStore<S>`, compile-time typed `YieldKey<T>`,
/// scoped `YieldObserver`, and on-demand `context.yieldSnapshot()`.
class ObserverAndStoreExample extends YieldWidget<ObserverAndStoreExample> {
  const ObserverAndStoreExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final log = YieldValue<List<String>>(const <String>[]);
    yield onDispose(log.dispose);
    final observer = _LiveLogObserver(log);

    yield* build((context, widget) {
      return YieldScope(
        observer: observer,
        providers: [
          Provide.valueKey(_appNameKey, 'Yielder Demo'),
          Provide.key(_counterStoreKey, (_) => _AuditCounterStore()),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DemoCard(
              title: 'YieldStore, YieldKey & YieldObserver',
              subtitle:
                  'YieldStore emits immutable values with == bailout; '
                  'YieldKey provides typed DI; YieldObserver logs transitions.',
              child: _StoreBody(log: log),
            ),
          ],
        ),
      );
    });
  }
}

class const _StoreBody({required final YieldValue<List<String>> log})
    extends YieldWidget<_StoreBody> {

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield listen(log);
    Map<String, Object?>? lastSnapshot;

    yield* build((context, widget) {
      final appName = context.readKey(_appNameKey);
      final store = context.watchKey(_counterStoreKey);
      final entries = widget.log.value;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$appName — Store value: ${store.value}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DemoButton(label: 'Increment', onPressed: store.increment),
              DemoButton(label: 'Decrement', onPressed: store.decrement),
              DemoButton(label: 'Reset', onPressed: store.reset),
              DemoButton(
                label: 'Capture Snapshot',
                onPressed: () =>
                    setState(() => lastSnapshot = context.yieldSnapshot()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Observer log: ${entries.isEmpty ? '(empty)' : entries.join(' | ')}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
          ),
          if (lastSnapshot != null) ...[
            const SizedBox(height: 6),
            Text(
              'Snapshot: $lastSnapshot',
              style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB)),
            ),
          ],
        ],
      );
    });
  }
}
