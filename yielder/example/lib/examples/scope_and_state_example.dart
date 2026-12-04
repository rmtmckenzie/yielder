import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

/// Interface demonstrating type-keyed registration and nested scope shadowing.
abstract class PricingPolicy {
  String get label;
  double priceFor(int itemCount);
}

class StandardPricing implements PricingPolicy {
  const StandardPricing();

  @override
  String get label => 'Standard (\$10/item)';

  @override
  double priceFor(int itemCount) => itemCount * 10.0;
}

class VipPricing implements PricingPolicy {
  const VipPricing();

  @override
  String get label => 'VIP 20% off (\$8/item)';

  @override
  double priceFor(int itemCount) => itemCount * 8.0;
}

/// Reactive state provided via `YieldScope`.
class CartState extends YieldState {
  int items = 1;

  void addItem() => setState(() => items++);
  void removeItem() {
    if (items > 0) setState(() => items--);
  }
}

/// Dependent state that reacts to [CartState] via `yield listen(...)` without
/// forcing the parent `YieldScope` to rebuild.
class OrderSummaryState extends YieldState {
  int totalUpdates = 0;

  @override
  Iterable<YieldItem> setup(BuildContext context) sync* {
    final cart = context.read<CartState>();
    yield listen(cart, () {
      setState(() => totalUpdates++);
    });
  }
}

/// Demonstrates:
/// - `YieldScope`, `Provide`, `Provide.value`
/// - Interface binding (`Provide<PricingPolicy>`) and nested scope shadowing
/// - Selective rebuilds with `watch` and cross-state reactions with `listen`
/// - `context.read<T>()` and `context.maybeRead<T>()`
class ScopeAndStateExample extends StatelessWidget {
  const ScopeAndStateExample({super.key});

  @override
  Widget build(BuildContext context) {
    return YieldScope(
      providers: [
        const Provide<PricingPolicy>.value(StandardPricing()),
        Provide<CartState>((_) => CartState()),
        Provide<OrderSummaryState>((_) => OrderSummaryState()),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DemoCard(
            title: 'YieldScope, YieldState & watch',
            subtitle:
                'Mutating CartState only rebuilds widgets that yield '
                'watch(cart); OrderSummaryState updates via listen(cart, ...).',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CartControls(),
                SizedBox(height: 10),
                _OrderSummaryView(),
              ],
            ),
          ),
          DemoCard(
            title: 'Interface Binding & Nested Scope Shadowing',
            subtitle:
                'Outer scope provides StandardPricing; inner YieldScope '
                'shadows PricingPolicy with VipPricing while inheriting '
                'CartState.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _PriceQuote(title: 'Outer scope'),
                const SizedBox(height: 8),
                YieldScope(
                  providers: const [
                    Provide<PricingPolicy>.value(VipPricing()),
                  ],
                  child: const _PriceQuote(title: 'Nested VIP scope'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartControls extends YieldWidget<_CartControls> {
  const _CartControls();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = context.read<CartState>();
    yield watch(cart);

    yield* build<_CartControls>((context, props) {
      return Row(
        children: [
          Text(
            'Items in cart: ${cart.items}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111827),
            ),
          ),
          const Spacer(),
          DemoButton(label: '-', onPressed: cart.removeItem),
          const SizedBox(width: 8),
          DemoButton(label: '+', onPressed: cart.addItem),
        ],
      );
    });
  }
}

class _OrderSummaryView extends YieldWidget<_OrderSummaryView> {
  const _OrderSummaryView();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final summary = context.read<OrderSummaryState>();
    yield watch(summary);

    yield* build<_OrderSummaryView>((context, props) {
      final missing = context.maybeRead<String>();
      return Text(
        'OrderSummaryState listen() updates: ${summary.totalUpdates} '
        '(maybeRead<String>: $missing)',
        style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
      );
    });
  }
}

class _PriceQuote extends YieldWidget<_PriceQuote> {
  const _PriceQuote({required this.title});

  final String title;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = context.read<CartState>();
    final policy = context.read<PricingPolicy>();
    yield watch(cart);

    yield* build<_PriceQuote>((context, props) {
      final total = policy.priceFor(cart.items).toStringAsFixed(2);
      return Text(
        '${props.title}: ${policy.label} -> \$$total',
        style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
      );
    });
  }
}
