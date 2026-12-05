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

    // 2. Props & Lifecycle
    await tester.tap(find.text('Props & Lifecycle'));
    await tester.pump();
    expect(find.text('Hello, Alice!'), findsOneWidget);

    await tester.tap(find.text('Next Name'));
    await tester.pump();
    expect(find.text('Hello, Bob!'), findsOneWidget);
    expect(find.text('Last onUpdate: Alice -> Bob'), findsOneWidget);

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

    await tester.tap(find.text('+').first);
    await tester.pump();
    expect(find.text('Items in cart: 2'), findsOneWidget);
    expect(find.textContaining('listen() updates: 1 (USD / en_US'), findsOneWidget);

    await tester.tap(find.text('Switch Currency (USD)'));
    await tester.pump();
    expect(find.textContaining('(EUR / en_US'), findsOneWidget);
    expect(find.textContaining('Outer scope: Standard'), findsOneWidget);

    // 4. AsyncSlot
    await tester.tap(find.text('AsyncSlot'));
    await tester.pump();
    expect(find.text('Status: Loading...'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Initial fetch completed'), findsOneWidget);

    // 5. Animation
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
