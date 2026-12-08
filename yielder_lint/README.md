# yielder_lint

Native Dart analyzer plugin providing static lint rules and IDE quick fixes for [`yielder`](../yielder/).

## Enabling in Your Project

Add `yielder_lint` under `plugins:` in your project's `analysis_options.yaml`:

```yaml
plugins:
  yielder_lint: ^0.1.0
```

## Rules & Quick Fixes

| Rule | Quick Fix | Description |
| --- | --- | --- |
| `yielder_undisposed_resource` | Inserts `yield onDispose(<var>.<dispose\|cancel\|close\|remove>);` | Flags controllers (`ChangeNotifier` subtypes like `AnimationController`, `TextEditingController`, `ScrollController`, `FocusNode`, `ValueNotifier`, `YieldState`), `StreamSubscription`, `StreamController`/`Sink`, `Timer`, `Ticker`, and `OverlayEntry` created in `setup()` without disposal or `yield provide(...)`. |
| `yielder_avoid_inherited_lookup_in_setup` | — | Flags `Theme.of(context)`, `MediaQuery.of(context)` / `MediaQuery.sizeOf(context)`, `context.watch<T>()`, `context.dependOnInheritedWidgetOfExactType()`, etc. called directly inside `setup()` instead of inside `yield* build(...)`. |
| `yielder_missing_or_duplicate_build` | — | Flags `YieldWidget.setup()` / `YieldBuilder(setup: ...)` that omit `yield* build(...)` or yield `build(...)` more than once. |
| `yielder_avoid_listen_in_yield_state` | — | Flags `yield listen(...)` inside `YieldState.setup()`, where `yield effect(...)` is almost always intended instead. |
| `yielder_missing_ticker_mixin` | Adds `with YieldTickerMixin<W>` | Flags creating an `AnimationController` inside a `YieldWidget` that does not mix in `YieldTickerMixin`. |
| `yielder_prefer_widget_param` | Replaces with `widget.<member>` / `widgetOf(context).<member>` | Flags accessing widget fields/methods via `this` inside `yield* build(...)` or nested closures in `setup()` (timers, streams, `onDispose`, `effect`), which capture the initial widget instance instead of the latest one. |
| `yielder_invalid_set_state` | — | Flags calling `setState()` synchronously inside `build()`/`render()`, `onDispose()`, or at the top level of `setup()`. |
| `yielder_avoid_outer_capture_in_yield_builder` | — | Flags capturing non-const outer variables or widget fields inside `YieldBuilder.setup()`, which freeze across parent rebuilds. |
| `yielder_unlistened_in_build` | Inserts `yield listen(<var>);` | Flags local `YieldValue`, `Computed`, or `AsyncSlot` variables read in `build()`/`render()` without `yield listen(...)`. |

## Refactoring Assists

`yielder_lint` also registers IDE refactoring assists (available via the quick-action lightbulb in VS Code / Android Studio even when there is no warning):

| Assist | Where to Trigger | Transformation |
| --- | --- | --- |
| **Convert to YieldWidget** | Class header of a `StatelessWidget` | Converts `extends StatelessWidget` → `extends YieldWidget<W>`, wraps `build()` in `setup()` + `yield* build((context, widget) ...)`, and rewrites bare instance field references to `widget.<field>`. |
| **Convert to YieldValue** | Local variable in `YieldWidget.setup()` / `YieldBuilder.setup()` | Upgrades `var x = init;` → `final x = YieldValue(init, debugLabel: 'x');` + `yield onDispose(x.dispose);` + `yield listen(x);`, rewriting references to `x.value`. |
| **Convert field to owned YieldValue** | Plain field on a `YieldState` subclass | Upgrades `int x = 0;` → `late final x = own(YieldValue<int>(0, debugLabel: 'x'));`, rewriting in-class references to `x.value`. |
| **Wrap field in own(...)** | `ChangeNotifier` field on a `YieldState` subclass | Rewrites `final c = TextEditingController();` → `late final c = own(TextEditingController());`. |

## Running Tests

```bash
cd yielder_lint
dart test
```

## Future Improvements

- **Dart Primary Constructors (`declaring-constructors`)**: Once `yielder_lint` bumps its minimum SDK constraint to match Dart's primary-constructor release, add test coverage (and any AST-visitor updates if needed) to verify rules like `yielder_prefer_widget_param` and `yielder_avoid_outer_capture_in_yield_builder` on `YieldWidget` / `YieldState` classes using primary constructors.
