# yielder_riverpod

Riverpod 3 adapter for [`yielder`](../yielder/) — pair `yielder`'s setup-once generator model for local UI state, controllers, and animations with `flutter_riverpod` for cross-app querying, without `flutter_hooks` call-order rules.

## Usage

### `YieldConsumerWidget` & `refEffect`

```dart
class ProductCard extends YieldConsumerWidget<ProductCard>
    with YieldTickerMixin<ProductCard> {
  const ProductCard({super.key, required this.id});

  final String id;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(
      vsync: vsyncOf(context),
      duration: const Duration(milliseconds: 250),
    );
    yield onDispose(controller.dispose);
    yield listen(controller);

    // React to Riverpod changes in setup(); closes subscription automatically on unmount.
    yield refEffect(context, productProvider(id), (prev, next) {
      controller.forward(from: 0);
    });

    yield* buildConsumer((context, ref, widget) {
      final product = ref.watch(productProvider(widget.id));
      return Text('${product.name} (${(controller.value * 100).round()}%)');
    });
  }
}
```

### Inline with `YieldBuilder` + `renderConsumer`

```dart
YieldBuilder(
  setup: (context, setState) sync* {
    var expanded = false;
    yield* renderConsumer((context, ref) {
      final count = ref.watch(counterProvider);
      return Text('Count: $count (expanded: $expanded)');
    });
  },
)
```

## Running Tests

```bash
cd yielder_riverpod
flutter test
```
