import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _CounterState extends YieldState {
  int count = 0;

  void increment() => setState(() => count++);

  void ping() => setState();

  void mutate(void Function() fn) => setState(fn);
}

void main() {
  group('YieldState', () {
    test('setState executes mutation callback and notifies listeners', () {
      final state = _CounterState();
      var notifications = 0;
      state.addListener(() => notifications++);

      state.increment();
      expect(state.count, 1);
      expect(notifications, 1);

      state.increment();
      expect(state.count, 2);
      expect(notifications, 2);

      state.dispose();
    });

    test('setState with no callback still notifies listeners', () {
      final state = _CounterState();
      var notifications = 0;
      state.addListener(() => notifications++);

      state.ping();
      expect(notifications, 1);

      state.dispose();
    });

    test('disposed flag flips from false to true on dispose', () {
      final state = _CounterState();
      expect(state.disposed, isFalse);

      state.dispose();
      expect(state.disposed, isTrue);
    });

    test('setState after dispose is a safe no-op', () {
      final state = _CounterState();
      var notifications = 0;
      var callbackRan = false;
      state.addListener(() => notifications++);

      state.dispose();

      expect(
        () => state.mutate(() => callbackRan = true),
        returnsNormally,
      );
      expect(callbackRan, isFalse);
      expect(notifications, 0);
    });
  });
}
