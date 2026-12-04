## 0.1.0

* Initial release of `yielder_lint` analyzer plugin.
* Added rules:
  * `yielder_undisposed_resource` (with quick fix to insert `yield onDispose(...)`)
  * `yielder_avoid_inherited_lookup_in_setup`
  * `yielder_missing_or_duplicate_build`
  * `yielder_avoid_watch_in_yield_state`
  * `yielder_missing_ticker_mixin` (with quick fix to add `with YieldTickerMixin<W>`)
