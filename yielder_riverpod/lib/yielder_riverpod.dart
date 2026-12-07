/// Riverpod 3 adapter for `yielder`.
///
/// Combines `yielder`'s setup-once generator model for local UI state,
/// controllers, and animations with `flutter_riverpod`'s `WidgetRef` and
/// `ProviderContainer` — without `flutter_hooks` call-order rules.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:yielder/yielder.dart';

/// Base widget combining [YieldWidget] local generator-driven setup with
/// Riverpod's [WidgetRef] via [buildConsumer].
///
/// Supports [YieldTickerMixin] directly for animations:
/// ```dart
/// class ProductView extends YieldConsumerWidget<ProductView>
///     with YieldTickerMixin<ProductView> {
///   const ProductView({super.key, required this.id});
///   final String id;
///
///   @override
///   Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
///     final controller = AnimationController(
///       vsync: vsyncOf(context),
///       duration: const Duration(milliseconds: 300),
///     );
///     yield onDispose(controller.dispose);
///     yield refEffect(context, productProvider(id), (prev, next) {
///       controller.forward(from: 0);
///     });
///
///     yield* buildConsumer((context, ref, widget) {
///       final product = ref.watch(productProvider(widget.id));
///       return Text(product);
///     });
///   }
/// }
/// ```
@immutable
abstract class YieldConsumerWidget<W extends YieldConsumerWidget<W>>
    extends YieldWidget<W> {
  const YieldConsumerWidget({super.key});

  /// Registers a Riverpod-aware render closure receiving `(context, ref, widget)`.
  ///
  /// Wraps [builder] in a [Consumer] so `ref.watch(...)` rebuilds only the
  /// consumer subtree without re-running [setup].
  @protected
  Iterable<YieldItem> buildConsumer(
    Widget Function(BuildContext context, WidgetRef ref, W widget) builder,
  ) {
    return build(
      (context, widget) => Consumer(
        builder: (context, ref, _) => builder(context, ref, widget),
      ),
    );
  }
}

/// Top-level render directive for [YieldBuilder] / [YieldBuilder.ticker] that
/// provides a Riverpod [WidgetRef] inside the render closure.
Iterable<YieldItem> renderConsumer(
  Widget Function(BuildContext context, WidgetRef ref) builder,
) {
  return render(
    (context) => Consumer(
      builder: (context, ref, _) => builder(context, ref),
    ),
  );
}

/// Subscribes to a Riverpod [provider] inside `setup()` without rebuilding the
/// widget, automatically closing the [ProviderSubscription] on unmount (or on
/// partial-setup error).
YieldItem refEffect<T>(
  BuildContext context,
  ProviderListenable<T> provider,
  void Function(T? previous, T next) listener, {
  bool fireImmediately = false,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final subscription = container.listen<T>(
    provider,
    listener,
    fireImmediately: fireImmediately,
  );
  return onDispose(subscription.close);
}
