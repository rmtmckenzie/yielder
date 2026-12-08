import 'package:devtools_app_shared/ui.dart';
import 'package:devtools_app_shared/utils.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder_devtools_extension/src/devtools_controller.dart';
import 'package:yielder_devtools_extension/src/models.dart';
import 'package:yielder_devtools_extension/src/yielder_extension_screen.dart';

void main() {
  testWidgets(
      'YielderExtensionScreen renders scopes, widgets, owned resources, VM fields, graph, snapshot, and timeline',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? evictedKey;
    final controller = YielderDevToolsController.forTest(
      payload: const YieldTreePayload(
        scopes: [
          ScopeNode(
            id: 1,
            parentId: null,
            label: 'YieldScope',
            kind: 'YieldScope',
            providers: [
              ProviderEntry(
                id: '1:CartState',
                scopeId: 1,
                key: 'CartState',
                kind: 'YieldState',
                summary: '{items: 2}',
                objectId: 'obj/cart',
                details: {'type': 'CartState', 'items': 2},
                owned: [
                  OwnedResourceEntry(
                    label: 'query',
                    type: 'YieldValue<String>',
                    value: 'boots',
                  ),
                ],
              ),
              ProviderEntry(
                id: '1:double(tag: #total)',
                scopeId: 1,
                key: 'double(tag: #total)',
                kind: 'Computed',
                summary: '20.0',
                details: {'value': 20.0, 'dependencies': 1},
              ),
              ProviderEntry(
                id: '1:AsyncPool<String, String>',
                scopeId: 1,
                key: 'AsyncPool<String, String>',
                kind: 'AsyncPool',
                summary: '1 slot',
                details: {'slotCount': 1, 'autoEvict': true},
                poolSlots: [
                  PoolSlotEntry(key: 'u1', state: 'data(Alice)'),
                ],
              ),
            ],
          ),
          ScopeNode(
            id: 2,
            parentId: 1,
            label: '_CatalogSection',
            kind: 'YieldWidget',
            providers: [],
            buildCount: 3,
            listens: [
              ListenableEntry(
                label: 'query',
                type: 'YieldValue<String>',
                value: 'boots',
              ),
            ],
            reads: ['CartState'],
          ),
        ],
        edges: [
          DepEdge(from: '1:CartState', to: '1:double(tag: #total)'),
        ],
        events: [
          YieldDevToolsEvent(
            timestamp: '2026-12-07T12:00:00.123',
            kind: 'state',
            target: 'CartState.addItem',
            detail: '{items: 2}',
            scopeId: 1,
            nodeId: '1:CartState',
            metadata: {'action': 'addItem', 'previous': 1, 'next': 2},
          ),
          YieldDevToolsEvent(
            timestamp: '2026-12-07T12:00:01.456',
            kind: 'error',
            target: 'AsyncSlot<String>',
            detail: 'TimeoutException',
          ),
        ],
      ),
      vmFieldsByObjectId: const {
        'obj/cart': [
          VmFieldEntry(name: 'filterComputes', type: 'int', value: '4'),
        ],
      },
      snapshot: const {
        'YieldScope#1': {'CartState': {'items': 2}},
      },
      onEvict: (scopeId, providerKey, {poolKey, clearAll = false}) async {
        evictedKey = poolKey;
      },
    );
    addTearDown(controller.dispose);

    setGlobal(IdeTheme, IdeTheme());

    await tester.pumpWidget(
      MaterialApp(
        theme: themeFor(
          isDarkTheme: false,
          ideTheme: IdeTheme(),
          theme: ThemeData.light(),
        ),
        home: YielderExtensionScreen(controller: controller),
      ),
    );
    await tester.pump();

    // Tree, Owned Resources, and VM Fields visible for CartState.
    expect(find.text('Scope & Widget Tree'), findsOneWidget);
    expect(find.text('Owned Resources (1)'), findsOneWidget);
    expect(find.text('boots'), findsOneWidget);
    expect(find.text('Live Dart Fields (VM)'), findsOneWidget);
    expect(find.text('4 (int)'), findsOneWidget);

    // Select plain YieldWidget (_CatalogSection) and inspect listens/reads/buildCount.
    await tester.tap(find.text('▾ _CatalogSection (#2)'));
    await tester.pump();
    expect(find.text('Listens (1)'), findsOneWidget);
    expect(find.text('context.read (1)'), findsOneWidget);

    // Toggle Scopes Only hides _CatalogSection.
    await tester.tap(find.text('Scopes Only'));
    await tester.pump();
    expect(find.text('▾ _CatalogSection (#2)'), findsNothing);
    await tester.tap(find.text('All Widgets'));
    await tester.pump();

    // Select AsyncPool and tap Evict.
    await tester.tap(find.text('AsyncPool<String, String>'));
    await tester.pump();
    expect(find.text('u1: data(Alice)'), findsOneWidget);
    await tester.tap(find.text('Evict'));
    await tester.pump();
    expect(evictedKey, 'u1');

    // Switch to Dependency Graph tab.
    await tester.tap(find.text('Dependency Graph (1)'));
    await tester.pump();
    expect(find.text('double(tag: #total)'), findsWidgets);

    // Switch to Snapshot JSON tab.
    await tester.tap(find.text('Snapshot JSON'));
    await tester.pump();
    expect(find.byType(FormattedJson), findsOneWidget);

    // Click timeline event to open Event Details and Jump to Tree.
    await tester.tap(find.text('CartState.addItem'));
    await tester.pump();
    expect(find.text('Jump to Tree'), findsOneWidget);
    expect(find.text('addItem'), findsOneWidget);
    await tester.tap(find.text('Jump to Tree'));
    await tester.pump();
    expect(find.text('Owned Resources (1)'), findsOneWidget);

    // Filter timeline by error.
    await tester.tap(find.text('error'));
    await tester.pump();
    expect(find.text('Live YieldObserver Timeline (1)'), findsOneWidget);
    expect(find.text('TimeoutException'), findsOneWidget);
  });
}
