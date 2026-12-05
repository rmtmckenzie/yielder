part of '../yielder.dart';

/// Base class for reactive state objects managed by [provide] or [YieldScope].
abstract class YieldState extends ChangeNotifier {
  bool _disposed = false;

  /// Whether [dispose] has been called on this state object.
  bool get disposed => _disposed;

  /// Optional generator invoked once when this state is mounted via [provide]
  /// or [Provide.create].
  Iterable<YieldItem> setup(BuildContext context) sync* {}

  /// Runs [fn] (if provided) and notifies listeners, unless [disposed] is true.
  @protected
  void setState([VoidCallback? fn]) {
    if (_disposed) return;
    fn?.call();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Sealed representation of an asynchronous operation's state.
sealed class AsyncState<T> {
  const AsyncState();
}

/// Loading state of an [AsyncSlot].
///
/// When refreshing after a prior [AsyncData], [previous] holds the last
/// resolved value so UIs can render stale-while-revalidate views without
/// losing the previous content.
final class AsyncLoading<T> extends AsyncState<T> {
  const AsyncLoading({this.previous});

  /// The last resolved value before this load started, or `null` on the
  /// initial load or after an error.
  final T? previous;
}

/// Resolved data state of an [AsyncSlot].
final class AsyncData<T> extends AsyncState<T> {
  const AsyncData(this.value);

  /// The resolved value.
  final T value;
}

/// Error state of an [AsyncSlot].
final class AsyncError<T> extends AsyncState<T> {
  const AsyncError(this.error, this.stackTrace);

  /// The thrown error object.
  final Object error;

  /// The stack trace associated with [error].
  final StackTrace stackTrace;
}

/// A [YieldState] managing an [AsyncState] with built-in race-condition and
/// disposal protection.
class AsyncSlot<T> extends YieldState {
  AsyncState<T> _state = AsyncLoading<T>();
  int _callId = 0;

  /// The current asynchronous state.
  AsyncState<T> get state => _state;

  /// Executes [task], transitioning [state] to [AsyncLoading] (preserving any
  /// prior [AsyncData.value] in [AsyncLoading.previous]) and then to
  /// [AsyncData] or [AsyncError] upon completion.
  ///
  /// If [run] is called again before an earlier invocation completes, the
  /// stale result is silently discarded. If this slot is disposed mid-flight,
  /// completion is ignored.
  Future<void> run(Future<T> Function() task) async {
    if (disposed) return;
    final id = ++_callId;
    final previous = switch (_state) {
      AsyncData(:final value) => value,
      AsyncLoading(:final previous) => previous,
      AsyncError() => null,
    };

    final alreadyMatchingLoading =
        _state is AsyncLoading<T> && previous == null;
    if (!alreadyMatchingLoading) {
      _state = AsyncLoading<T>(previous: previous);
      Future<void>.microtask(() {
        if (!disposed && id == _callId && _state is AsyncLoading<T>) {
          notifyListeners();
        }
      });
    }

    try {
      final result = await task();
      if (disposed || id != _callId) return;
      setState(() => _state = AsyncData<T>(result));
    } catch (error, stackTrace) {
      if (disposed || id != _callId) return;
      setState(() => _state = AsyncError<T>(error, stackTrace));
    }
  }
}
