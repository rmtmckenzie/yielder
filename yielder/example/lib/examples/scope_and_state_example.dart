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
/// - `YieldScope`, `Provide.create`, `Provide.value` (including in-place value
///   updates on rebuild)
/// - Tagged multi-instance providers (`tag: #currency`, `tag: #locale`)
/// - Interface binding (`.value<PricingPolicy>`) and nested scope shadowing
/// - Scoping directly inside a `YieldWidget` with `yield provide(...)` /
///   `yield provideValue(...)`
/// - Selective rebuilds with `watch` and cross-state reactions with `listen`
/// - `context.read<T>()` and optional `context.maybeRead<T>()`
class ScopeAndStateExample extends YieldWidget<ScopeAndStateExample> {
  const ScopeAndStateExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var currency = 'USD';

    yield* build((context, props) {
      return YieldScope(
        providers: [
          // Specify `<PricingPolicy>` explicitly so descendants look this up
          // by the abstract interface (`context.read<PricingPolicy>()`) instead
          // of the concrete `StandardPricing` type.
          .value<PricingPolicy>(const StandardPricing()),
          // Two `String` providers in the same scope distinguished by `tag:`.
          // Toggling `currency` updates this `Provide.value` in-place without
          // recreating `CartState` or `OrderSummaryState`.
          .value<String>(currency, tag: #currency),
          .value<String>('en_US', tag: #locale),
          .create<CartState>((_) => CartState()),
          .create<OrderSummaryState>((_) => OrderSummaryState()),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DemoCard(
              title: 'YieldScope, YieldState & Tagged Providers',
              subtitle:
                  'Mutating CartState only rebuilds widgets that yield '
                  'watch(cart); toggling currency updates a tagged '
                  'Provide.value in-place.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _CartControls(),
                  const SizedBox(height: 10),
                  // Non-const so parent rebuilds propagate and build() reads
                  // the updated tagged `Provide.value` currency.
                  // ignore: prefer_const_constructors
                  _OrderSummaryView(),
                  const SizedBox(height: 10),
                  DemoButton(
                    label: 'Switch Currency ($currency)',
                    onPressed: () => setState(
                      () => currency = currency == 'USD' ? 'EUR' : 'USD',
                    ),
                  ),
                ],
              ),
            ),
            DemoCard(
              title: 'Interface Binding & Nested Scope Shadowing',
              subtitle:
                  'Outer scope provides StandardPricing; inner YieldScope '
                  'shadows PricingPolicy with VipPricing while inheriting '
                  'CartState and tagged values.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ignore: prefer_const_constructors
                  _PriceQuote(title: 'Outer scope'),
                  const SizedBox(height: 8),
                  YieldScope(
                    providers: [
                      // Explicitly key by `<PricingPolicy>` so this shadows the
                      // outer `PricingPolicy` instead of registering separately
                      // under `VipPricing`.
                      .value<PricingPolicy>(const VipPricing()),
                    ],
                    // ignore: prefer_const_constructors
                    child: _PriceQuote(title: 'Nested VIP scope'),
                  ),
                ],
              ),
            ),
            const DemoCard(
              title: 'Scoping Directly in a YieldWidget',
              subtitle:
                  'A YieldWidget can yield provide(...) / provideValue(...) '
                  'directly in setup() — no separate YieldScope wrapper needed.',
              child: _InlineScopedCheckout(),
            ),
          ],
        ),
      );
    });
  }
}

class _InlineScopedCheckout extends YieldWidget<_InlineScopedCheckout> {
  const _InlineScopedCheckout();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = CartState();
    yield provide(cart);
    // Explicitly key by `<PricingPolicy>` with `provideValue` since the const
    // policy object is not owned/disposed by this widget.
    yield provideValue<PricingPolicy>(const VipPricing());

    yield* build((context, props) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CartControls(),
          SizedBox(height: 6),
          _PriceQuote(title: 'Widget-scoped'),
        ],
      );
    });
  }
}

class _CartControls extends YieldWidget<_CartControls> {
  const _CartControls();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = context.read<CartState>();
    yield watch(cart);

    yield* build((context, props) {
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

    yield* build((context, props) {
      // Read tagged values inside build() so in-place Provide.value updates
      // are reflected on rebuild, and use maybeRead() for an optional tag.
      final currency = context.read<String>(tag: #currency);
      final locale = context.read<String>(tag: #locale);
      final promo = context.maybeRead<String>(tag: #promoCode) ?? 'none';
      return Text(
        'OrderSummaryState listen() updates: ${summary.totalUpdates} '
        '($currency / $locale, promo: $promo)',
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
    yield watch(cart);

    yield* build((context, props) {
      final policy = context.read<PricingPolicy>();
      final currency = context.read<String>(tag: #currency);
      final total = policy.priceFor(cart.items).toStringAsFixed(2);
      return Text(
        '${props.title}: ${policy.label} -> $currency $total',
        style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
      );
    });
  }
}
