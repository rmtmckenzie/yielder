# yielder

Generator-driven state and UI library for Flutter.

`yielder` is a zero-dependency Flutter package (importing only `package:flutter/widgets.dart` and `package:flutter/scheduler.dart`) that replaces `StatefulWidget`/`State` boilerplate and `InheritedWidget` pyramids with Dart synchronous generators (`sync*`).

## Design Goals

- **Zero ambient globals**: No static `_activeElement` pointers or call-order hook arrays. All lifecycle bindings, subscriptions, and dependency injections are yielded explicitly as `YieldItem` directives.
- **Setup-once, render-many**: `setup()` runs once when the underlying `Element` mounts, keeping local Dart variables, controllers, and closures alive in lexical scope. Rebuilds only re-invoke the registered `build(...)` closure.
- **Immutable widgets**: All `Widget` subclasses remain `@immutable` and `const`-compatible. Mutable lifecycle state lives exclusively inside the custom `ComponentElement` and `YieldState` instances.

## Requirements

- Dart `^3.4.0`
- Flutter `>=3.22.0`

## Usage

### Local State with `YieldWidget`

```dart
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({super.key, required this.label});

  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;

    yield* build((context, props) {
      return GestureDetector(
        onTap: () => setState(() => count++),
        child: Text('${props.label}: $count'),
      );
    });
  }
}
```

### Scoped Reactive State with `YieldScope` & `YieldState`

```dart
class CartState extends YieldState {
  int items = 0;
  void addItem() => setState(() => items++);
}

final tree = YieldScope(
  providers: [
    Provide<CartState>((_) => CartState()),
  ],
  child: const CartView(),
);

class CartView extends YieldWidget<CartView> {
  const CartView({super.key});

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final cart = context.read<CartState>();
    yield watch(cart);

    yield* build((context, props) {
      return GestureDetector(
        onTap: cart.addItem,
        child: Text('Items: ${cart.items}'),
      );
    });
  }
}
```

### Directives Reference

| Directive | Usage | Behavior |
| --- | --- | --- |
| `onDispose(cb)` | `yield onDispose(...)` | Runs `cb` in reverse (LIFO) order on unmount or partial-setup failure. |
| `watch(listenable)` | `yield watch(...)` | Rebuilds the owning widget when `listenable` notifies; removes listener on unmount. |
| `listen(listenable, fn)` | `yield listen(a, fn)` | Runs `fn` when `listenable` notifies without rebuilding the host; removes listener on unmount. |
| `onUpdate(cb)` | `yield onUpdate(...)` | Instance method on `YieldWidget<W>`: invoked with typed `(oldProps, newProps)` on parent updates. |
| `provide<T>(value)` | `yield provide(s)` | Exposes `value` under type `T`; if it is a `YieldState`, also runs `setup(context)` and schedules `dispose()` on unmount. |
| `provideValue<T>(value)` | `yield provideValue<T>(v)` | Exposes `value` under type `T` without setup or disposal. |
| `build(builder)` | `yield* build(...)` | Instance method on `YieldWidget<W>`: registers the render closure with typed `(context, props)`. |
| `render(builder)` | `yield* render(...)` | Top-level directive for `YieldBuilder` (or prop-less widgets): registers `(context) => Widget`. |

### Async & Animations

- **`AsyncSlot<T>` & `AsyncState<T>`**: `YieldState` managing sealed `AsyncLoading` / `AsyncData` / `AsyncError` states with automatic stale-response and post-disposal protection.
- **`YieldTickerMixin<W>`**: Provides a `TickerProvider` via `vsyncOf(context)` with `TickerMode` support and debug active-ticker unmount assertions.

## Example App

A full interactive gallery covering every feature is available in the [`example/`](example/) directory. Platform runner folders are omitted from git to keep the repo Dart-only — see [`example/README.md`](example/README.md) for quick instructions on generating runners with `flutter create --platforms=... .` and running the app or its smoke tests.

## License

MIT — see [LICENSE](LICENSE).
