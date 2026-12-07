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

/// Dependent state that reacts to [CartState] via `yield effect(...)` without
/// forcing the parent `YieldScope` to rebuild.
class OrderSummaryState extends YieldState {
  int totalUpdates = 0;

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final cart = scope.read<CartState>();
    yield effect(
      cart,
      () => setState(() => totalUpdates++),
      select: () => cart.items,
    );
  }
}

/// Demonstrates:
/// - `YieldScope`, `Provide.create`, `Provide.value` (including in-place value
///   updates on rebuild)
/// - Tagged multi-instance providers (`tag: #currency`, `tag: #locale`)
/// - Interface binding (`.value<PricingPolicy>`) and nested scope shadowing
/// - Scoping directly inside a `YieldWidget` with `yield provide(...)` /
///   `yield provideValue(...)`
/// - Selective rebuilds with `context.watch<T>()` / `listen(..., select: ...)`
///   and cross-state reactions with `effect`
/// - `context.read<T>()`, `context.maybeRead<T>()`, `context.watch<T>()`, and
///   `context.maybeWatch<T>()`
class ScopeAndStateExample extends YieldWidget<ScopeAndStateExample> {
  const ScopeAndStateExample({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var currency = 'USD';

    yield* build((context, widget) {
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
                  'Mutating CartState only rebuilds widgets that listen or '
                  'context.watch(CartState); toggling currency reactively '
                  'updates const descendants via context.watch<String>().',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _CartControls(),
                  const SizedBox(height: 10),
                  const _OrderSummaryView(),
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
                  const _PriceQuote(title: 'Outer scope'),
                  const SizedBox(height: 8),
                  YieldScope(
                    providers: [
                      // Explicitly key by `<PricingPolicy>` so this shadows the
                      // outer `PricingPolicy` instead of registering separately
                      // under `VipPricing`.
                      .value<PricingPolicy>(const VipPricing()),
                    ],
                    child: const _PriceQuote(title: 'Nested VIP scope'),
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

/// Reusable widget-free `sync*` setup function.
///
/// Can be delegated inside a `YieldWidget.setup()` via
/// `yield* _vipCheckoutSetup(context.reader)` OR mounted headless for
/// background tasks / integration unit tests via
/// `YieldContainer()..mount(_vipCheckoutSetup)`.
Iterable<YieldItem> _vipCheckoutSetup(YieldReader scope) sync* {
  yield provide(CartState());
  // Explicitly key by `<PricingPolicy>` with `provideValue` since the const
  // policy object is not owned/disposed by this scope.
  yield provideValue<PricingPolicy>(const VipPricing());
}

class _InlineScopedCheckout extends YieldWidget<_InlineScopedCheckout> {
  const _InlineScopedCheckout();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* _vipCheckoutSetup(context.reader);

    yield* build((context, widget) {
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
    // Fine-grained selection: only rebuild when `cart.items` changes.
    yield listen(cart, select: () => cart.items);

    yield* build((context, widget) {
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

/// Plain `StatelessWidget` consuming both `OrderSummaryState` and reactive
/// tagged `Provide.value` entries via `context.watch<T>()`.
class _OrderSummaryView extends StatelessWidget {
  const _OrderSummaryView();

  @override
  Widget build(BuildContext context) {
    final summary = context.watch<OrderSummaryState>();
    final currency = context.watch<String>(tag: #currency);
    final locale = context.watch<String>(tag: #locale);
    final promo = context.maybeWatch<String>(tag: #promoCode) ?? 'none';
    return Text(
      'OrderSummaryState effect() updates: ${summary.totalUpdates} '
      '($currency / $locale, promo: $promo)',
      style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280)),
    );
  }
}

class _PriceQuote extends StatelessWidget {
  const _PriceQuote({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartState>();
    final policy = context.watch<PricingPolicy>();
    final currency = context.watch<String>(tag: #currency);
    final total = policy.priceFor(cart.items).toStringAsFixed(2);
    return Text(
      '$title: ${policy.label} -> $currency $total',
      style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
    );
  }
}
