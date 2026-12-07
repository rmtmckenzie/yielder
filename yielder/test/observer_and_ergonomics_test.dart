import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _RecordingObserver extends YieldObserver {
  final List<String> events = <String>[];

  @override
  void onMount(YieldState state, {Object? tag}) {
    events.add('mount:${state.runtimeType}${tag == null ? '' : '($tag)'}');
  }

  @override
  void onDispose(YieldState state, {Object? tag}) {
    events.add('dispose:${state.runtimeType}${tag == null ? '' : '($tag)'}');
  }

  @override
  void onStateChange(YieldState state, {String? action}) {
    events.add(
      'state:${state.runtimeType}${action == null ? '' : '.$action'}',
    );
  }

  @override
  void onStoreChange<S>(
    YieldStore<S> store,
    S previous,
    S next, {
    String? action,
  }) {
    events.add(
      'store:${store.runtimeType}${action == null ? '' : '.$action'}:$previous->$next',
    );
  }

  @override
  void onValueChange<T>(YieldValue<T> value, T previous, T next) {
    events.add('value:${value.debugLabel ?? T}:$previous->$next');
  }

  @override
  void onAsyncChange<T>(
    AsyncSlot<T> slot,
    AsyncState<T> previous,
    AsyncState<T> next,
  ) {
    final nextLabel = switch (next) {
      AsyncLoading() => 'loading',
      AsyncData(:final value) => 'data($value)',
      AsyncError(:final error) => 'error($error)',
    };
    events.add('async:${slot.debugLabel ?? T}:$nextLabel');
  }

  @override
  void onError(Object source, Object error, StackTrace stackTrace) {
    events.add('error:${source.runtimeType}:$error');
  }
}

class _OwnedDemoState extends YieldState {
  _OwnedDemoState(this.log);

  final List<String> log;
  late final count = own(YieldValue<int>(0, debugLabel: 'count'));
  late final slot = own(AsyncSlot<String>(debugLabel: 'slot'));
  late final custom = ownWith<String>('res', (r) => log.add('disposed:$r'));

  void bump() {
    setState(() => count.value++, 'bump');
  }

  @override
  Object? toSnapshot() => <String, Object?>{'count': count.value};
}

class _CounterStore extends YieldStore<int> {
  _CounterStore([super.initial = 0]);

  void increment() => emit(value + 1, action: 'increment');
  void setSame() => emit(value, action: 'noop');
}

const _primaryTitleKey = YieldKey<String>('primaryTitle');
const _secondaryTitleKey = YieldKey<String>('secondaryTitle');
const _storeKey = YieldKey<_CounterStore>('counterStore');
const _doubledKey = YieldKey<int>('doubled');
const _asyncGreetingKey = YieldKey<AsyncState<String>>('greeting');

void main() {
  group('YieldState.own and ownWith', () {
    test('disposes owned resources in LIFO order on standalone dispose()', () {
      final log = <String>[];
      final state = _OwnedDemoState(log);

      // Trigger late initializers.
      final count = state.count;
      final slot = state.slot;
      expect(state.custom, 'res');

      count.addListener(() {});
      state.dispose();

      expect(count.disposed, isTrue);
      expect(slot.disposed, isTrue);
      expect(log, <String>['disposed:res']);
    });

    test('propagates YieldObserver to owned YieldValue and AsyncSlot', () async {
      final observer = _RecordingObserver();
      final container = YieldContainer(observer: observer);
      final log = <String>[];
      final state = container.provide(_OwnedDemoState(log));

      // Initialize late owned fields after mount.
      state.count.value = 5;
      await state.slot.run((_) async => 'ok');
      state.bump();
      container.dispose();

      expect(
        observer.events,
        containsAllInOrder(<String>[
          'mount:_OwnedDemoState',
          'value:count:0->5',
          'async:slot:data(ok)',
          'value:count:5->6',
          'state:_OwnedDemoState.bump',
          'dispose:_OwnedDemoState',
        ]),
      );
    });
  });

  group('YieldStore', () {
    test('emits updates with == bailout and reports onStoreChange', () {
      final observer = _RecordingObserver();
      final container = YieldContainer(observer: observer);
      final store = container.provide(_CounterStore(1));

      var notifications = 0;
      store.addListener(() => notifications++);

      store.setSame();
      expect(notifications, 0);

      store.increment();
      expect(store.value, 2);
      expect(notifications, 1);

      expect(
        observer.events,
        contains('store:_CounterStore.increment:1->2'),
      );
      expect(
        observer.events.where((e) => e.startsWith('state:')),
        isEmpty,
      );
      container.dispose();
    });

    testWidgets('works with YieldScope, context.watch, and Computed', (tester) async {
      final store = _CounterStore(10);
      final doubled = store.computed((v) => v * 2);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldScope(
            providers: [
              Provide.create<_CounterStore>((_) => store),
            ],
            child: YieldBuilder(
              setup: (context, setState) sync* {
                yield listen(doubled);
                yield* render((context) {
                  final s = context.watch<_CounterStore>();
                  return Text('${s.value}/${doubled.value}');
                });
              },
            ),
          ),
        ),
      );

      expect(find.text('10/20'), findsOneWidget);
      store.increment();
      await tester.pump();
      expect(find.text('11/22'), findsOneWidget);
    });
  });

  group('YieldKey', () {
    test('works in YieldContainer for value, state, computed, and asyncComputed', () async {
      final container = YieldContainer();
      container.provideValueKey(_primaryTitleKey, 'Hello');
      container.provideValueKey(_secondaryTitleKey, 'World');
      container.provideKey(_storeKey, _CounterStore(3));
      container.provideComputedKey(
        _doubledKey,
        (scope) => scope.watchKey(_storeKey).value * 2,
      );
      container.provideAsyncComputedKey(
        _asyncGreetingKey,
        (scope, token) async {
          final prefix = scope.watchKey(_primaryTitleKey);
          final n = scope.watchKey(_doubledKey);
          return '$prefix #$n';
        },
      );

      expect(container.readKey(_primaryTitleKey), 'Hello');
      expect(container.readKey(_secondaryTitleKey), 'World');
      expect(container.readKey(_doubledKey), 6);

      await Future<void>.delayed(Duration.zero);
      final greeting = container.readKey(_asyncGreetingKey);
      expect(greeting, isA<AsyncData<String>>());
      expect((greeting as AsyncData<String>).value, 'Hello #6');

      container.readKey(_storeKey).increment();
      expect(container.readKey(_doubledKey), 8);

      await Future<void>.delayed(Duration.zero);
      final updated = container.readKey(_asyncGreetingKey);
      expect((updated as AsyncData<String>).value, 'Hello #8');

      container.dispose();
    });

    testWidgets('works in YieldScope with Provide.key / valueKey / computedKey / watchKey', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldScope(
            providers: [
              Provide.valueKey(_primaryTitleKey, 'First'),
              Provide.valueKey(_secondaryTitleKey, 'Second'),
              Provide.key(_storeKey, (_) => _CounterStore(5)),
              Provide.computedKey(
                _doubledKey,
                (scope) => scope.watchKey(_storeKey).value * 2,
              ),
            ],
            child: Builder(
              builder: (context) {
                final a = context.watchKey(_primaryTitleKey);
                final b = context.watchKey(_secondaryTitleKey);
                final d = context.watchKey(_doubledKey);
                return Text('$a-$b-$d');
              },
            ),
          ),
        ),
      );

      expect(find.text('First-Second-10'), findsOneWidget);
    });
  });

  group('AsyncPool eviction', () {
    test('autoEvict without keepAlive evicts on microtask after last listener leaves', () async {
      final pool = AsyncPool<String, String>(autoEvict: true);
      await pool.run('a', (_) async => 'alpha');
      // Never listened yet -> should not auto-evict.
      await Future<void>.delayed(Duration.zero);
      expect(pool.containsKey('a'), isTrue);

      void listener() {}
      final slot = pool.slot('a');
      slot.addListener(listener);
      slot.removeListener(listener);

      // Still present synchronously (allows reparenting), evicted on microtask.
      expect(pool.containsKey('a'), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(pool.containsKey('a'), isFalse);

      pool.dispose();
    });

    test('autoEvict with keepAlive cancels timer if re-listened within grace period', () async {
      final pool = AsyncPool<String, String>(
        autoEvict: true,
        keepAlive: const Duration(milliseconds: 40),
      );
      await pool.run('a', (_) async => 'alpha');

      void l1() {}
      void l2() {}
      final slot = pool.slot('a');
      slot.addListener(l1);
      slot.removeListener(l1);

      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(pool.containsKey('a'), isTrue);

      // Re-subscribe before timer expires -> cancels eviction.
      slot.addListener(l2);
      await Future<void>.delayed(const Duration(milliseconds: 45));
      expect(pool.containsKey('a'), isTrue);

      // Unsubscribe again -> evicts after keepAlive.
      slot.removeListener(l2);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(pool.containsKey('a'), isFalse);

      pool.dispose();
    });

    test('maxEntries evicts least-recently-used inactive slot and preserves active ones', () async {
      final pool = AsyncPool<String, String>(maxEntries: 2);
      void activeListener() {}

      pool.slot('a').addListener(activeListener);
      await pool.run('b', (_) async => 'B');
      // Touch 'a' (still active) and add 'c' -> 'b' is oldest inactive, should be evicted.
      await pool.run('c', (_) async => 'C');

      expect(pool.containsKey('a'), isTrue);
      expect(pool.containsKey('b'), isFalse);
      expect(pool.containsKey('c'), isTrue);

      pool.slot('a').removeListener(activeListener);
      pool.dispose();
    });
  });

  group('YieldObserver, LoggingYieldObserver, snapshot(), and Diagnosticable', () {
    testWidgets('YieldScope inherits observer and respects inheritObserver: false', (tester) async {
      final parentObs = _RecordingObserver();
      final childObs = _RecordingObserver();
      final isolatedObs = _RecordingObserver();
      late _CounterStore inheritedStore;
      late _CounterStore isolatedStore;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldScope(
            observer: parentObs,
            providers: const [],
            child: Column(
              children: [
                YieldScope(
                  observer: childObs,
                  providers: [
                    Provide.create<_CounterStore>((_) {
                      inheritedStore = _CounterStore(0);
                      return inheritedStore;
                    }),
                  ],
                  child: const SizedBox.shrink(),
                ),
                YieldScope(
                  observer: isolatedObs,
                  inheritObserver: false,
                  providers: [
                    Provide.create<_CounterStore>((_) {
                      isolatedStore = _CounterStore(10);
                      return isolatedStore;
                    }),
                  ],
                  child: const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      );

      inheritedStore.increment();
      isolatedStore.increment();

      expect(
        parentObs.events,
        contains('store:_CounterStore.increment:0->1'),
      );
      expect(
        childObs.events,
        contains('store:_CounterStore.increment:0->1'),
      );
      expect(
        parentObs.events,
        isNot(contains('store:_CounterStore.increment:10->11')),
      );
      expect(
        isolatedObs.events,
        contains('store:_CounterStore.increment:10->11'),
      );
    });

    test('AsyncSlot errors report to YieldObserver.onError', () async {
      final observer = _RecordingObserver();
      final container = YieldContainer(observer: observer);
      final slot = container.provide(AsyncSlot<int>(debugLabel: 'boom'));

      await slot.run((_) async => throw StateError('kaboom'));

      expect(observer.events, contains('async:boom:error(Bad state: kaboom)'));
      expect(
        observer.events,
        contains('error:AsyncSlot<int>:Bad state: kaboom'),
      );
      container.dispose();
    });

    test('LoggingYieldObserver formats events to custom sink', () {
      final logs = <String>[];
      final container = YieldContainer(
        observer: LoggingYieldObserver(log: logs.add),
      );
      final store = container.provide(_CounterStore(0));
      store.increment();
      container.dispose();

      expect(logs.any((l) => l.contains('mount _CounterStore')), isTrue);
      expect(logs.any((l) => l.contains('store _CounterStore.increment: 0 -> 1')), isTrue);
      expect(logs.any((l) => l.contains('dispose _CounterStore')), isTrue);
    });

    test('YieldContainer.snapshot() captures root-to-leaf state hierarchy', () {
      final root = YieldContainer();
      root.provideValueKey(_primaryTitleKey, 'RootTitle');
      root.provide(_CounterStore(42));

      final child = YieldContainer(parent: root);
      final owned = child.provide(_OwnedDemoState(<String>[]));
      owned.count.value = 7;

      final snap = child.snapshot();
      expect(snap['YieldKey<String>(primaryTitle)'], 'RootTitle');
      expect(snap['_CounterStore'], 42);
      expect(snap['_OwnedDemoState'], <String, Object?>{'count': 7});

      child.dispose();
      root.dispose();
    });

    testWidgets('context.yieldSnapshot() and debugFillProperties expose scope state', (tester) async {
      late Map<String, Object?> capturedSnapshot;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldScope(
            providers: [
              Provide.valueKey(_primaryTitleKey, 'App'),
              Provide.create<_CounterStore>((_) => _CounterStore(9)),
            ],
            child: Builder(
              builder: (context) {
                capturedSnapshot = context.yieldSnapshot();
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(capturedSnapshot['YieldKey<String>(primaryTitle)'], 'App');
      expect(capturedSnapshot['_CounterStore'], 9);

      final scopeElement = tester.element(find.byType(YieldScope));
      final props = scopeElement.toDiagnosticsNode().getProperties();
      expect(props.any((p) => p.name == 'YieldKey<String>(primaryTitle)'), isTrue);
      expect(props.any((p) => p.name == '_CounterStore'), isTrue);

      final val = YieldValue<int>(3, debugLabel: 'myVal');
      final valProps = val.toDiagnosticsNode().getProperties();
      expect(valProps.any((p) => p.name == 'debugLabel' && p.value == 'myVal'), isTrue);
      expect(valProps.any((p) => p.name == 'value' && p.value == 3), isTrue);
      val.dispose();
    });
  });
}
