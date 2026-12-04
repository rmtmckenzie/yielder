# yielder Examples

An interactive gallery demonstrating every usage pattern in `yielder`:

- **Counter & Builder** (`lib/examples/counter_example.dart`) — `YieldWidget` local state, `const` instance isolation, and inline `YieldBuilder`.
- **Props & Lifecycle** (`lib/examples/props_and_lifecycle_example.dart`) — parent `props` + `onUpdate`, LIFO `onDispose` cleanup, and `MediaQuery.sizeOf(context)` inside `build`.
- **Scope & State** (`lib/examples/scope_and_state_example.dart`) — `YieldScope`, `Provide` / `Provide.value`, interface binding & nested scope shadowing, `context.read<T>()` / `context.maybeRead<T>()`, selective `watch`, and cross-state `listen`.
- **AsyncSlot** (`lib/examples/async_slot_example.dart`) — `AsyncSlot<T>` with exhaustive `switch` over sealed `AsyncState<T>` and stale-response race protection.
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
