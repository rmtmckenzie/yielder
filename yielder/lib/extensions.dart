/// Optional ergonomic extensions for `yielder`.
///
/// Import `package:yielder/extensions.dart` if you want postfix helpers such
/// as `0.yieldValue` or `<Product>[].yieldValue` without adding extensions on
/// `Object` to every file that imports `package:yielder/yielder.dart`.
library;

import 'yielder.dart';

/// Postfix constructor for wrapping any initial value in a [YieldValue].
extension YieldValueExt<T> on T {
  /// Creates a [YieldValue] initialized to `this`.
  YieldValue<T> get yieldValue => YieldValue<T>(this);
}
