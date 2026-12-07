## 0.1.0

* Initial release of `yielder`, a zero-dependency generator-driven state and UI library for Flutter.
* Added `YieldWidget<W>`, `YieldBuilder`, and `_YieldElement<W>` with setup-once / render-many lifecycle, LIFO `onDispose` cleanup, partial-setup error safety, `onUpdate`, hot reload preservation, and debug directive validation.
* Added top-level directives: `onDispose`, `watch`, `listen`, `onUpdate`, `provide`, `provideValue`, and `build`.
* Added `YieldState`, `AsyncState<T>` (`AsyncLoading`, `AsyncData`, `AsyncError`), and race-safe `AsyncSlot<T>`.
* Added `YieldScope`, `Provide.create<T>` / `Provide.value<T>` (dot-shorthand friendly), and `YieldContextExt` (`read<T>` / `maybeRead<T>`).
* Added `YieldTickerMixin<W>` with `vsyncOf(context)`, `TickerMode` support, and active-ticker unmount assertions.
* Added unit tests, widget tests, and an interactive `example/` gallery.

