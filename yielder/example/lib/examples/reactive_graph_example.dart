import 'package:flutter/widgets.dart';
import 'package:yielder/extensions.dart';
import 'package:yielder/yielder.dart';

import '../demo_widgets.dart';

class _Product {
  const _Product({
    required this.id,
    required this.name,
    required this.category,
  });

  final String id;
  final String name;
  final String category;
}

const _catalogItems = <_Product>[
  _Product(id: 'p1', name: 'Running Shoes', category: 'Footwear'),
  _Product(id: 'p2', name: 'Trail Boots', category: 'Footwear'),
  _Product(id: 'p3', name: 'Canvas Backpack', category: 'Gear'),
  _Product(id: 'p4', name: 'Insulated Bottle', category: 'Gear'),
  _Product(id: 'p5', name: 'Wool Beanie', category: 'Apparel'),
];

/// Demonstrates fine-grained `YieldValue` cells + Record `.computed(...)` +
/// `batch(...)` inside a `YieldState`.
class CatalogState extends YieldState {
  final items = _catalogItems.yieldValue;
  final query = ''.yieldValue;
  final category = 'All'.yieldValue;
  final selectedId = YieldValue<String?>(null);

  int filterComputes = 0;

  late final filtered = (items, query, category).computed((list, q, cat) {
    filterComputes++;
    final lower = q.toLowerCase();
    return list
        .where(
          (p) =>
              (cat == 'All' || p.category == cat) &&
              p.name.toLowerCase().contains(lower),
        )
        .toList(growable: false);
  });

  late final count = filtered.computed((list) => list.length);

  void resetFilters() => batch(() {
    query.value = '';
    category.value = 'All';
  });

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    yield onDisposeAll([
      items.dispose,
      query.dispose,
      category.dispose,
      selectedId.dispose,
    ]);
  }
}

/// Demonstrates a glitch-free diamond graph:
///   price -> (subtotal, tax) -> total
///         -> freeShipping (early bailout)
class DiamondPricingState extends YieldState {
  final price = 10.yieldValue;
  final observedTotals = <double>[];
  int totalComputes = 0;
  int shippingComputes = 0;

  late final subtotal = price.computed((p) => p * 1.0);
  late final tax = price.computed((p) => p * 0.1);
  late final total = (subtotal, tax).computed((sub, t) {
    totalComputes++;
    final result = sub + t;
    observedTotals.add(result);
    return result;
  });
  late final freeShipping = subtotal.computed((sub) => sub >= 50.0);
  late final shippingLabel = freeShipping.computed((free) {
    shippingComputes++;
    return free ? 'Free shipping!' : 'Standard shipping (\$50+ for free)';
  });

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    yield onDispose(price.dispose);
  }
}

/// Demonstrates:
/// - `YieldValue<T>`, `.yieldValue` (`package:yielder/extensions.dart`),
///   `increment()`, `batch(...)`
/// - Record `.computed(...)` and single-value `.computed(...)`
/// - Glitch-free diamond dependency graphs and early-bailout memoization
/// - Local lazy `Computed` inside `YieldWidget.setup()`
class ReactiveGraphExample extends StatelessWidget {
  const ReactiveGraphExample({super.key});

  @override
  Widget build(BuildContext context) {
    return YieldScope(
      providers: [
        .create<CatalogState>((_) => CatalogState()),
        .create<DiamondPricingState>((_) => DiamondPricingState()),
      ],
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DemoCard(
            title: 'Catalog Filter Graph & batch()',
            subtitle:
                'Selecting an item does 0 filter recomputes; Reset Filters '
                'uses batch() to recompute filtered only once.',
            child: _CatalogSection(),
          ),
          DemoCard(
            title: 'Glitch-Free Diamond Graph & Early Bailout',
            subtitle:
                'price -> subtotal + tax -> total computes once per update; '
                'shippingLabel skips recomputing until crossing \$50.',
            child: _DiamondSection(),
          ),
        ],
      ),
    );
  }
}

class _CatalogSection extends YieldWidget<_CatalogSection> {
  const _CatalogSection();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final catalog = context.read<CatalogState>();
    // Local lazy Computed — activates on mount, detaches on unmount.
    final previewNames = catalog.filtered.computed(
      (list) => list.map((p) => p.name).join(', '),
    );
    yield listen(catalog.filtered);
    yield listen(catalog.count);
    yield listen(catalog.selectedId);
    yield listen(previewNames);

    yield* build((context, widget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final cat in ['All', 'Footwear', 'Gear', 'Apparel'])
                DemoButton(
                  label: cat,
                  active: catalog.category.value == cat,
                  onPressed: () => catalog.category.value = cat,
                ),
              DemoButton(
                label: catalog.query.value.isEmpty
                    ? 'Filter "Boot"'
                    : 'Clear Query',
                onPressed: () => catalog.query.value =
                    catalog.query.value.isEmpty ? 'Boot' : '',
              ),
              DemoButton(
                label: 'Reset Filters',
                onPressed: catalog.resetFilters,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Matches (${catalog.count.value}): '
            '${previewNames.value.isEmpty ? 'none' : previewNames.value}',
            style: const TextStyle(fontSize: 14, color: Color(0xFF111827)),
          ),
          const SizedBox(height: 6),
          Text(
            'Filter recomputes: ${catalog.filterComputes} | '
            'Selected: ${catalog.selectedId.value ?? 'none'}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final item in catalog.filtered.value)
                DemoButton(
                  label: item.name,
                  active: catalog.selectedId.value == item.id,
                  onPressed: () => catalog.selectedId.value = item.id,
                ),
            ],
          ),
        ],
      );
    });
  }
}

class _DiamondSection extends YieldWidget<_DiamondSection> {
  const _DiamondSection();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final pricing = context.read<DiamondPricingState>();
    yield listen(pricing.total);
    yield listen(pricing.shippingLabel);

    yield* build((context, widget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Price: \$${pricing.price.value} -> '
            'Total (+10% tax): \$${pricing.total.value.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Color(0xFF111827),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            pricing.shippingLabel.value,
            style: const TextStyle(fontSize: 13, color: Color(0xFF2563EB)),
          ),
          const SizedBox(height: 4),
          Text(
            'total computes: ${pricing.totalComputes} | '
            'shippingLabel computes: ${pricing.shippingComputes}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              DemoButton(
                label: '+\$10',
                onPressed: () => pricing.price.increment(10),
              ),
              DemoButton(
                label: '-\$10',
                onPressed: pricing.price.value > 10
                    ? () => pricing.price.decrement(10)
                    : null,
              ),
            ],
          ),
        ],
      );
    });
  }
}
