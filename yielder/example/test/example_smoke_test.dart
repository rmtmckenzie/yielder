import 'package:flutter_test/flutter_test.dart';
import 'package:yielder_example/main.dart';

void main() {
  testWidgets('YielderExampleApp navigates through all example sections cleanly', (tester) async {
    await tester.pumpWidget(const YielderExampleApp());

    // 1. Counter & Builder
    expect(find.text('Counter A: 0'), findsOneWidget);
    await tester.tap(find.text('+1').first);
    await tester.pump();
    expect(find.text('Counter A: 1'), findsOneWidget);
    expect(find.text('Counter B: 0'), findsOneWidget);

    await tester.tap(find.text('Tap'));
    await tester.pump();
    expect(find.text('Inline taps: 1'), findsOneWidget);

    // 2. Widget & Lifecycle
    await tester.tap(find.text('Widget & Lifecycle'));
    await tester.pump();
    expect(find.text('Hello, Alice!'), findsOneWidget);

    await tester.tap(find.text('Next Name'));
    await tester.pump();
    expect(find.text('Hello, Bob!'), findsOneWidget);
    expect(find.text('Last onUpdate: Alice -> Bob'), findsOneWidget);

    // YieldWidget.effect((widget) => ...) reacts when count > limit (3).
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Count +1'));
      await tester.pump();
    }
    expect(find.text('Alert: Exceeded limit 3 (count: 4)'), findsOneWidget);

    await tester.ensureVisible(find.text('Unmount Timer'));
    await tester.pump();
    await tester.tap(find.text('Unmount Timer'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('timer_canceled -> first'), findsOneWidget);

    // 3. Scope & State
    await tester.tap(find.text('Scope & State'));
    await tester.pump();
    expect(find.text('Items in cart: 1'), findsNWidgets(2));
    expect(find.textContaining('Outer scope: Standard'), findsOneWidget);
    expect(find.textContaining('Nested VIP scope: VIP'), findsOneWidget);
    expect(find.textContaining('Widget-scoped: VIP'), findsOneWidget);

    await tester.ensureVisible(find.text('+').first);
    await tester.pump();
    await tester.tap(find.text('+').first);
    await tester.pump();
    expect(find.text('Items in cart: 2'), findsOneWidget);
    expect(find.textContaining('effect() updates: 1 (USD / en_US'), findsOneWidget);

    await tester.tap(find.text('Switch Currency (USD)'));
    await tester.pump();
    expect(find.textContaining('(EUR / en_US'), findsOneWidget);
    expect(find.textContaining('Outer scope: Standard'), findsOneWidget);

    // 4. Reactive Graph
    await tester.tap(find.text('Reactive Graph'));
    await tester.pump();
    expect(find.textContaining('Matches (5):'), findsOneWidget);
    expect(find.textContaining('Filter recomputes: 1 | Selected: none'), findsOneWidget);

    // Selecting an item must NOT recompute the filter.
    await tester.tap(find.text('Running Shoes'));
    await tester.pump();
    expect(find.textContaining('Filter recomputes: 1 | Selected: p1'), findsOneWidget);

    // Diamond graph + early bailout.
    expect(find.text('Price: \$10 -> Total (+10% tax): \$11.00'), findsOneWidget);
    expect(find.text('total computes: 1 | shippingLabel computes: 1'), findsOneWidget);
    await tester.tap(find.text('+\$10'));
    await tester.pump();
    expect(find.text('Price: \$20 -> Total (+10% tax): \$22.00'), findsOneWidget);
    // shippingLabel bailed out (still < $50).
    expect(find.text('total computes: 2 | shippingLabel computes: 1'), findsOneWidget);

    // 5. AsyncSlot
    await tester.tap(find.text('AsyncSlot'));
    await tester.pump();
    expect(find.text('Status: Loading...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Initial fetch completed'), findsOneWidget);

    // 6. Async & Computed
    await tester.tap(find.text('Async & Computed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Items: 1 | Total: USD 10.00'), findsOneWidget);
    expect(find.text('Stream: Inbox: 3 notes'), findsOneWidget);

    await tester.tap(find.text('Add Item'));
    await tester.pump();
    expect(find.text('Items: 2 | Total: USD 20.00'), findsOneWidget);

    await tester.tap(find.text('EUR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Items: 2 | Total: EUR 18.00'), findsOneWidget);

    // 7. Observer & Store
    await tester.tap(find.text('Observer & Store'));
    await tester.pump();
    expect(find.text('Yielder Demo — Store value: 0'), findsOneWidget);
    await tester.tap(find.text('Increment'));
    await tester.pump();
    expect(find.text('Yielder Demo — Store value: 1'), findsOneWidget);
    expect(find.textContaining('store increment: 0 -> 1'), findsOneWidget);
    await tester.tap(find.text('Capture Snapshot'));
    await tester.pump();
    expect(find.textContaining('Snapshot:'), findsOneWidget);

    // 8. Pool Eviction
    await tester.tap(find.text('Pool Eviction'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Loaded: User u1 (fetch #1)'), findsOneWidget);
    await tester.tap(find.text('Unmount Viewer'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Cached keys (0): (none)'), findsOneWidget);

    // 9. Animation
    await tester.tap(find.text('Animation'));
    await tester.pump();
    expect(find.text('Progress: 0%'), findsOneWidget);
    expect(find.text('Inline animation: 0%'), findsOneWidget);
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    expect(find.text('Progress: 100%'), findsOneWidget);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(find.text('Inline animation: 100%'), findsOneWidget);
  });
}
