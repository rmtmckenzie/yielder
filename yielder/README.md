# yielder

Generator-driven state and UI library for Flutter.

`yielder` is a zero-dependency Flutter package (importing only `package:flutter/widgets.dart` and `package:flutter/scheduler.dart`) that replaces `StatefulWidget`/`State` boilerplate and `InheritedWidget` pyramids with Dart synchronous generators (`sync*`).

## Design Goals

- **Zero ambient globals**: No static `_activeElement` pointers or call-order hook arrays. All lifecycle bindings, subscriptions, and dependency injections are yielded explicitly as `YieldItem` directives.
- **Setup-once, render-many**: `setup()` runs once when the underlying `Element` mounts, keeping local Dart variables, controllers, and closures alive in lexical scope. Rebuilds only re-invoke the registered `build(...)` closure.
- **Immutable widgets**: All `Widget` subclasses remain `@immutable` and `const`-compatible. Mutable lifecycle state lives exclusively inside the custom `ComponentElement` and `YieldState` instances.

## Requirements

- Dart `^3.6.0`
- Flutter `>=3.35.0`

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

    yield* build((context, widget) {
      return GestureDetector(
        onTap: () => setState(() => count++),
        child: Text('${widget.label}: $count'),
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
    Provide.create((_) => CartState()), // or dot-shorthand: .create((_) => CartState())
  ],
  child: const CartView(),
);

class CartView extends StatelessWidget {
  const CartView({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartState>();
    return GestureDetector(
      onTap: cart.addItem,
      child: Text('Items: ${cart.items}'),
    );
  }
}
```

### Directives Reference

| Directive | Usage | Behavior |
| --- | --- | --- |
| `onDispose(cb)` | `yield onDispose(...)` | Runs `cb` in reverse (LIFO) order on unmount or partial-setup failure. |
| `onDisposeAll(cbs)` | `yield onDisposeAll([...])` | Registers multiple cleanup callbacks in LIFO order in one line. |
| `onDisposeWidget(cb)` | `yield onDisposeWidget((w) => ...)` | Instance method on `YieldWidget<W>`: runs `cb` in LIFO order on unmount with the latest typed `W` widget instance. |
| `listen(listenable, {select, equals})` | `yield listen(...)` | Rebuilds the owning widget when `listenable` notifies (or when the `select`ed value changes); removes listener on unmount. |
| `effect(listenable, fn, {select, equals})` | `yield effect(a, fn)` | Runs `fn` when `listenable` notifies (or when the `select`ed value changes) without rebuilding the host; on `YieldWidget<W>`, passes the latest `(widget) => ...`. |
| `onUpdate(cb)` | `yield onUpdate(...)` | Instance method on `YieldWidget<W>`: invoked with typed `(oldWidget, newWidget)` on parent updates. |
| `widgetOf(context)` | `widgetOf(context)` | Instance method on `YieldWidget<W>`: reads the latest typed `W` widget inside timers, streams, `onDispose`, or async callbacks in `setup()`. |
| `provide<T>(value)` | `yield provide(s)` | Exposes `value` under type `T`; if it is a `YieldState`, also runs `setup(scope)` and schedules `dispose()` on unmount. |
| `provideValue<T>(value)` | `yield provideValue<T>(v)` | Exposes `value` under type `T` without setup or disposal. |
| `provideComputed<T>(fn)` | `yield provideComputed((s) => ...)` | Exposes a lazy, push-pull derived value tracked via explicit `s.watch<T>()`. |
| `provideAsyncComputed<T>(fn)` | `yield provideAsyncComputed((s, token) async => ...)` | Exposes an `AsyncState<T>` derived asynchronously with automatic `CancelToken` cancellation. |
| `build(builder)` | `yield* build(...)` | Instance method on `YieldWidget<W>`: registers the render closure with typed `(context, widget)`. |
| `render(builder)` | `yield* render(...)` | Top-level directive for `YieldBuilder` (or field-less widgets): registers `(context) => Widget`. |

### Async, Animations & Tagged Providers

- **`AsyncSlot<T>`, `CancelToken`, `bindStream`, & `AsyncPool<K, T>`**: `AsyncSlot<T>` implements `ValueListenable<AsyncState<T>>`, passes a `CancelToken` to `run((token) async => ...)`, supports `AsyncConcurrency` modes (`restartable`, `droppable`, `coalesce`), and bridges streams via `bindStream(stream)`. `AsyncPool<K, T>` manages concurrent per-ID `AsyncSlot`s with explicit `cancel(id)` / `evict(id)` / `clear()`.
- **Scoped Computed Providers (`Provide.computed` / `Provide.asyncComputed`)**: Derive sync and async values directly inside `YieldScope` (or `YieldContainer`) via explicit `scope.watch<T>()` with zero ambient globals and glitch-free push-pull updates.
- **`YieldTickerMixin<W>` & `YieldBuilder.ticker`**: Provides a `TickerProvider` via `vsyncOf(context)` (or `context as TickerProvider` in `YieldBuilder.ticker`) with `TickerMode.getValuesNotifier` support and debug active-ticker unmount assertions.
- **Tagged Providers & Reactive Lookups**: Pass an optional `tag:` (`String`, `Enum`, etc.) to `Provide.create`, `Provide.value`, `provide`, `provideValue`, `context.read`, `context.maybeRead`, `context.watch`, and `context.maybeWatch`. Inside `build()`, `context.watch<T>()` subscribes reactively to both `Provide.value` updates and `Listenable`/`YieldState` notifications (including inside `const` widgets and plain `StatelessWidget`s).
- **Push-Pull Derived State (`YieldValue<T>`, `Computed<T>`, `batch`)**: Use `YieldValue<T>` for fine-grained reactive cells (`.update(...)`, `.toggle()`, `.increment()` / `.decrement()`) and `Computed<T>` (via `(a, b).computed((a, b) => ...)` or `[a, b].computed(() => ...)`) for lazy, memoized, glitch-free diamond dependency graphs. Group multi-field mutations with `batch(() { ... })`. Optional postfix `.yieldValue` is available via `import 'package:yielder/extensions.dart';`.
- **Widget-Free Unit Testing (`YieldReader` & `YieldContainer`)**: `YieldState.setup(YieldReader scope)` is decoupled from `BuildContext`, so states with cross-state dependencies can be mounted and tested directly in unit tests using `YieldContainer`.
- **Hot Reload Note**: `setup()` runs once on mount and is intentionally preserved across hot reloads (re-running only `build(...)` / `render(...)`). Adding new `listen`/`effect`/`provide`/`onDispose` directives in `setup()` requires a hot restart or remount.

## Example App

A full interactive gallery covering every feature is available in the [`example/`](example/) directory. Platform runner folders are omitted from git to keep the repo Dart-only — see [`example/README.md`](example/README.md) for quick instructions on generating runners with `flutter create --platforms=... .` and running the app or its smoke tests.

## License

MIT — see [LICENSE](LICENSE).
