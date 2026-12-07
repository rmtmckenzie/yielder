import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/extensions.dart';
import 'package:yielder/yielder.dart';

class _CartState extends YieldState {
  int items = 1;
  void addItem() => setState(() => items++);
}

Widget _wrap(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: child,
    );

void main() {
  group('YieldValue', () {
    test('notifies only when value changes and supports custom equals', () {
      final count = YieldValue<int>(0);
      var notifications = 0;
      count.addListener(() => notifications++);

      count.value = 0;
      expect(notifications, 0);

      count.value = 1;
      expect(count.value, 1);
      expect(notifications, 1);

      count.update((n) => n + 4);
      expect(count.value, 5);
      expect(notifications, 2);

      count.increment();
      count.decrement(2);
      expect(count.value, 4);
      expect(notifications, 4);

      count.dispose();
      expect(count.disposed, isTrue);
      count.value = 99;
      expect(count.value, 4);
      expect(notifications, 4);

      // Custom equals for lists.
      final list = YieldValue<List<int>>([1, 2], equals: listEquals);
      var listNotifications = 0;
      list.addListener(() => listNotifications++);
      list.value = [1, 2];
      expect(listNotifications, 0);
      list.value = [1, 2, 3];
      expect(listNotifications, 1);
      list.dispose();
    });

    test('BoolYieldValueExt.toggle and opt-in .yieldValue extension work', () {
      final flag = false.yieldValue;
      expect(flag.value, isFalse);
      flag.toggle();
      expect(flag.value, isTrue);
      flag.toggle();
      expect(flag.value, isFalse);
      flag.dispose();
    });
  });

  group('Computed & push-pull graph', () {
    test('diamond dependency computes once with zero glitches', () {
      final price = 10.yieldValue;
      final subtotal = price.computed((p) => p * 1.0);
      final tax = price.computed((p) => p * 0.1);

      var totalComputes = 0;
      final observedTotals = <double>[];
      final total = (subtotal, tax).computed((sub, t) {
        totalComputes++;
        return sub + t;
      });

      total.addListener(() => observedTotals.add(total.value));
      expect(total.value, 11.0);
      expect(totalComputes, 1);

      price.value = 20;
      expect(total.value, 22.0);
      expect(totalComputes, 2);
      // Never saw glitched 21.0!
      expect(observedTotals, [22.0]);

      price.value = 30;
      expect(total.value, 33.0);
      expect(totalComputes, 3);
      expect(observedTotals, [22.0, 33.0]);

      price.dispose();
    });

    test('early bailout skips downstream recomputation and notifications', () {
      final price = 10.yieldValue;
      final subtotal = price.computed((p) => p * 1.0);
      final freeShipping = subtotal.computed((sub) => sub >= 50.0);

      var labelComputes = 0;
      var labelNotifications = 0;
      final label = freeShipping.computed((free) {
        labelComputes++;
        return free ? 'free' : 'paid';
      });
      label.addListener(() => labelNotifications++);

      expect(label.value, 'paid');
      expect(labelComputes, 1);
      expect(labelNotifications, 0);

      // Still < 50: freeShipping returns false (unchanged), so label bails out.
      price.value = 25;
      expect(label.value, 'paid');
      expect(labelComputes, 1);
      expect(labelNotifications, 0);

      // Crosses 50: label recomputes and notifies once.
      price.value = 50;
      expect(label.value, 'free');
      expect(labelComputes, 2);
      expect(labelNotifications, 1);

      price.dispose();
    });

    test('Record 3/4 and List<Listenable> .computed extensions work', () {
      final a = 1.yieldValue;
      final b = 2.yieldValue;
      final c = 3.yieldValue;
      final d = 4.yieldValue;

      final sum3 = (a, b, c).computed((x, y, z) => x + y + z);
      final sum4 = (a, b, c, d).computed((w, x, y, z) => w + x + y + z);
      final sumList = [a, b, c, d].computed(
        () => a.value + b.value + c.value + d.value,
      );

      expect(sum3.value, 6);
      expect(sum4.value, 10);
      expect(sumList.value, 10);

      a.value = 10;
      expect(sum3.value, 15);
      expect(sum4.value, 19);
      expect(sumList.value, 19);

      a.dispose();
      b.dispose();
      c.dispose();
      d.dispose();
    });

    test('lazy attach/detach propagates through chains and unattached reads stay fresh', () {
      final source = 1.yieldValue;
      final mid = source.computed((v) => v * 2);
      final leaf = mid.computed((v) => v + 1);

      // Nothing attached yet.
      expect(mid.isAttached, isFalse);
      expect(leaf.isAttached, isFalse);
      expect(leaf.value, 3);

      // Unattached reads always reflect latest upstream changes.
      source.value = 5;
      expect(leaf.value, 11);
      expect(mid.isAttached, isFalse);

      // Adding listener on leaf attaches entire chain.
      void listener() {}
      leaf.addListener(listener);
      expect(leaf.isAttached, isTrue);
      expect(mid.isAttached, isTrue);
      expect(leaf.value, 11);

      // Removing listener detaches entire chain.
      leaf.removeListener(listener);
      expect(leaf.isAttached, isFalse);
      expect(mid.isAttached, isFalse);

      source.value = 10;
      expect(leaf.value, 21);

      source.dispose();
    });

    test('batch() coalesces multiple updates and handles nested batches and errors', () {
      final a = 1.yieldValue;
      final b = 2.yieldValue;
      final c = 3.yieldValue;

      var computes = 0;
      var notifications = 0;
      final sum = (a, b, c).computed((x, y, z) {
        computes++;
        return x + y + z;
      });
      sum.addListener(() => notifications++);

      expect(sum.value, 6);
      expect(computes, 1);

      batch(() {
        a.value = 10;
        batch(() {
          b.value = 20;
        });
        c.value = 30;
      });

      expect(sum.value, 60);
      expect(computes, 2);
      expect(notifications, 1);

      // Exception inside batch still flushes prior mutations and resets depth.
      expect(
        () => batch(() {
          a.value = 100;
          throw StateError('abort');
        }),
        throwsStateError,
      );
      expect(sum.value, 150);
      expect(notifications, 2);

      // Subsequent non-batched update works normally.
      b.value = 200;
      expect(sum.value, 330);
      expect(notifications, 3);

      a.dispose();
      b.dispose();
      c.dispose();
    });

    test('interoperates with YieldState and plain Flutter ValueNotifier', () {
      final cart = _CartState();
      final taxRate = ValueNotifier<double>(0.1);

      final subtotal = [cart].computed(() => cart.items * 10.0);
      final total = (subtotal, taxRate).computed((s, r) => s * (1 + r));

      var notifications = 0;
      total.addListener(() => notifications++);
      expect(total.value, closeTo(11.0, 0.001));

      cart.addItem();
      expect(total.value, closeTo(22.0, 0.001));
      expect(notifications, 1);

      taxRate.value = 0.2;
      expect(total.value, closeTo(24.0, 0.001));
      expect(notifications, 2);

      cart.dispose();
      taxRate.dispose();
    });

    test('detects circular dependencies with StateError', () {
      late Computed<int> self;
      self = Computed<int>(const [], () => self.value + 1);
      expect(() => self.value, throwsStateError);
    });

    testWidgets('YieldWidget listen(computed) activates on mount and detaches on unmount', (tester) async {
      final count = 1.yieldValue;
      final doubled = count.computed((v) => v * 2);

      expect(doubled.isAttached, isFalse);

      await tester.pumpWidget(
        _wrap(
          YieldBuilder(
            setup: (context, setState) sync* {
              yield listen(doubled);
              yield* render((_) => Text('val:${doubled.value}'));
            },
          ),
        ),
      );

      expect(doubled.isAttached, isTrue);
      expect(find.text('val:2'), findsOneWidget);

      count.value = 5;
      await tester.pump();
      expect(find.text('val:10'), findsOneWidget);

      // Unmount detaches lazy Computed automatically.
      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      expect(doubled.isAttached, isFalse);

      count.dispose();
    });
  });
}
