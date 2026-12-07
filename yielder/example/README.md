# yielder Examples

An interactive gallery demonstrating every usage pattern in `yielder`:

- **Counter & Builder** (`lib/examples/counter_example.dart`) — `YieldWidget` local state, `const` instance isolation, and inline `YieldBuilder`.
- **Widget & Lifecycle** (`lib/examples/widget_and_lifecycle_example.dart`) — parent `widget` updates + `onUpdate`, `YieldWidget.effect((widget) => ...)`, LIFO `onDisposeWidget` & `widgetOf(context)` cleanup, and `MediaQuery.sizeOf(context)` inside `build`.
- **Scope & State** (`lib/examples/scope_and_state_example.dart`) — `YieldScope`, `Provide.create` / `Provide.value`, interface binding & nested scope shadowing, `context.watch<T>()` in `const` `StatelessWidget`s, `listen(..., select: ...)`, and cross-state `effect`.
- **Reactive Graph** (`lib/examples/reactive_graph_example.dart`) — `YieldValue<T>`, Record `.computed(...)`, `batch(...)`, glitch-free diamond dependencies, and early-bailout memoization.
- **AsyncSlot** (`lib/examples/async_slot_example.dart`) — `AsyncSlot<T>` with exhaustive `switch` over sealed `AsyncState<T>` and stale-response race protection.
- **Async & Computed** (`lib/examples/async_and_scoped_computed_example.dart`) — scoped `Provide.computed` + `Provide.asyncComputed` currency graph, `AsyncSlot.bindStream`, and `AsyncPool<K, T>` concurrent uploads.
- **Animation** (`lib/examples/animation_example.dart`) — `YieldTickerMixin`, `vsyncOf(context)`, `AnimationController`, `onDispose`, and `TickerMode` muting.

## Running the Example App

Platform runner directories (`web/`, `macos/`, `windows/`, `linux/`, `ios/`, `android/`) are intentionally omitted from version control (and listed in `.gitignore`) so the repository stays pure Dart/Flutter.

To run the app on a platform of your choice, generate the runner(s) locally from inside the `example/` directory:

```bash
cd example

# Generate one or more platform runners (pick whichever you want to run on):
flutter create --platforms=web .
# Other supported platforms: macos, windows, linux, ios, android
# optionally pass an org i.e. --org com.github.rmtmckenzie

# Fetch dependencies and run:
flutter pub get
flutter run -d chrome   # or -d macos, -d windows, -d linux, etc.
```

## Running the Example Tests

No platform runners are needed to run the widget smoke test:

```bash
cd example
flutter test
```
