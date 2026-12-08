import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _CartState extends YieldState {
  int items = 1;

  void addItem() => setState(() => items++, 'addItem');

  @override
  Object? toSnapshot() => <String, Object?>{'items': items};
}

class _CounterStore extends YieldStore<int> {
  _CounterStore([super.initial = 0]);
  void increment() => emit(value + 1, action: 'increment');
}

const _currencyKey = YieldKey<String>('currency');
const _totalKey = YieldKey<double>('total');
const _asyncRateKey = YieldKey<AsyncState<double>>('rate');

void main() {
  setUp(() {
    YielderDevToolsBridge.resetForTest();
  });

  group('YielderDevToolsBridge', () {
    test('serializes container hierarchy, dependency edges, snapshots, and events', () async {
      final root = YieldContainer(debugLabel: 'Root');
      final store = root.provide(_CounterStore(2));

      final child = YieldContainer(parent: root, debugLabel: 'Checkout');
      final cart = child.provide(_CartState());
      child.provideValueKey(_currencyKey, 'USD');
      child.provideComputedKey(
        _totalKey,
        (scope) => scope.watch<_CartState>().items * 10.0,
      );
      child.provideAsyncComputedKey(
        _asyncRateKey,
        (scope, token) async {
          final curr = scope.watchKey(_currencyKey);
          return curr == 'USD' ? 1.0 : 0.9;
        },
      );

      // Evaluate computed so its dependencies are recorded.
      expect(child.readKey(_totalKey), 10.0);
      await Future<void>.delayed(Duration.zero);

      store.increment();
      cart.addItem();

      final tree = YielderDevToolsBridge.getTreePayload();
      final scopes = tree['scopes']! as List<Object?>;
      expect(scopes, hasLength(2));

      final rootJson = scopes[0]! as Map<String, Object?>;
      final childJson = scopes[1]! as Map<String, Object?>;
      expect(rootJson['label'], 'Root');
      expect(rootJson['parentId'], isNull);
      expect(childJson['label'], 'Checkout');
      expect(childJson['parentId'], rootJson['id']);

      // Dependency edge from _CartState -> YieldKey<double>(total).
      final edges = tree['edges']! as List<Object?>;
      expect(
        edges.any((e) {
          final m = e! as Map<String, Object?>;
          return (m['from']! as String).endsWith(':_CartState') &&
              (m['to']! as String).endsWith(':YieldKey<double>(total)');
        }),
        isTrue,
      );

      // Events recorded automatically even without a user YieldObserver.
      final events = tree['events']! as List<Object?>;
      expect(
        events.any(
          (e) => (e! as Map<String, Object?>)['target'] == '_CounterStore.increment',
        ),
        isTrue,
      );
      expect(
        events.any(
          (e) => (e! as Map<String, Object?>)['target'] == '_CartState.addItem',
        ),
        isTrue,
      );

      // Snapshot payload includes both scopes.
      final snap = YielderDevToolsBridge.getSnapshotPayload();
      expect(snap.keys, containsAll(<String>['Root#1', 'Checkout#2']));

      YielderDevToolsBridge.clearEvents();
      expect(
        YielderDevToolsBridge.getTreePayload()['events']! as List<Object?>,
        isEmpty,
      );

      // Disposing containers removes them from the debug registry.
      child.dispose();
      root.dispose();
      expect(
        YielderDevToolsBridge.getTreePayload()['scopes']! as List<Object?>,
        isEmpty,
      );
    });

    test('evictPoolKey evicts individual keys and clears AsyncPool', () async {
      final container = YieldContainer(debugLabel: 'PoolScope');
      final pool = container.provide(AsyncPool<String, String>());
      await pool.run('u1', (_) async => 'Alice');
      await pool.run('u2', (_) async => 'Bob');

      final tree = YielderDevToolsBridge.getTreePayload();
      final scopes = tree['scopes']! as List<Object?>;
      final scopeId = (scopes.first! as Map<String, Object?>)['id']! as int;

      expect(
        YielderDevToolsBridge.evictPoolKey(
          scopeId: scopeId,
          providerKey: 'AsyncPool<String, String>',
          poolKey: 'u1',
        ),
        isTrue,
      );
      expect(pool.containsKey('u1'), isFalse);
      expect(pool.containsKey('u2'), isTrue);

      expect(
        YielderDevToolsBridge.evictPoolKey(
          scopeId: scopeId,
          providerKey: 'AsyncPool<String, String>',
          clearAll: true,
        ),
        isTrue,
      );
      expect(pool.keys, isEmpty);

      container.dispose();
    });

    testWidgets('registers and unregisters nested YieldScope elements in widget tree', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldScope(
            providers: [
              Provide.create<_CounterStore>((_) => _CounterStore(1)),
            ],
            child: YieldScope(
              providers: [
                Provide.create<_CartState>((_) => _CartState()),
              ],
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );

      final tree = YielderDevToolsBridge.getTreePayload();
      final scopes = tree['scopes']! as List<Object?>;
      expect(scopes, hasLength(2));
      final outer = scopes[0]! as Map<String, Object?>;
      final inner = scopes[1]! as Map<String, Object?>;
      expect(outer['kind'], 'YieldScope');
      expect(inner['parentId'], outer['id']);

      // Unmount tree -> scopes removed cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        YielderDevToolsBridge.getTreePayload()['scopes']! as List<Object?>,
        isEmpty,
      );
    });

    testWidgets('registers plain YieldWidgets without YieldScope and tracks listens, reads, watches, buildCount, and owned resources',
        (tester) async {
      final localCount = YieldValue<int>(7, debugLabel: 'localCount');
      addTearDown(localCount.dispose);

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: YieldBuilder(
            setup: (context, setState) sync* {
              yield listen(localCount);
              yield* render((context) => Text('${localCount.value}'));
            },
          ),
        ),
      );

      final tree = YielderDevToolsBridge.getTreePayload();
      final scopes = tree['scopes']! as List<Object?>;
      expect(scopes, hasLength(1));
      final widgetNode = scopes.first! as Map<String, Object?>;
      expect(widgetNode['kind'], 'YieldWidget');
      expect(widgetNode['buildCount'], 1);
      final listens = widgetNode['listens']! as List<Object?>;
      expect(listens, hasLength(1));
      final firstListen = listens.first! as Map<String, Object?>;
      expect(firstListen['label'], 'localCount');
      expect(firstListen['value'], '7');

      // Owned resources on YieldState serialize with live values.
      final container = YieldContainer(debugLabel: 'OwnedTest');
      final ownedState = container.provide(_OwnedInspectionState());
      ownedState.query.value = 'boots';
      final containerTree = YielderDevToolsBridge.getTreePayload();
      final containerScopes = containerTree['scopes']! as List<Object?>;
      final ownedScope = containerScopes.last! as Map<String, Object?>;
      final providers = ownedScope['providers']! as List<Object?>;
      final providerJson = providers.first! as Map<String, Object?>;
      final owned = providerJson['owned']! as List<Object?>;
      expect(owned, hasLength(1));
      expect((owned.first! as Map<String, Object?>)['label'], 'query');
      expect((owned.first! as Map<String, Object?>)['value'], 'boots');

      // Value change on owned YieldValue links back to the owning provider nodeId + metadata.
      final events = containerTree['events']! as List<Object?>;
      final valueEvent = events.cast<Map<String, Object?>>().lastWhere(
            (e) => e['kind'] == 'value' && e['target'] == 'query',
          );
      expect(valueEvent['nodeId'], endsWith(':_OwnedInspectionState'));
      final meta = valueEvent['metadata']! as Map<String, Object?>;
      expect(meta['previous'], '');
      expect(meta['next'], 'boots');
      container.dispose();
    });
  });
}

class _OwnedInspectionState extends YieldState {
  late final query = own(YieldValue<String>('', debugLabel: 'query'));
}
