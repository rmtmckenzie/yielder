import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

void main() {
  group('AsyncSlot', () {
    test('initial state is AsyncLoading', () {
      final slot = AsyncSlot<int>();
      expect(slot.state, isA<AsyncLoading<int>>());
      slot.dispose();
    });

    test('successful run transitions AsyncLoading -> AsyncData and notifies twice', () async {
      final slot = AsyncSlot<String>();
      final observed = <AsyncState<String>>[];
      slot.addListener(() => observed.add(slot.state));

      await slot.run(() async => 'hello');

      expect(observed.length, 2);
      expect(observed[0], isA<AsyncLoading<String>>());
      expect(observed[1], isA<AsyncData<String>>());
      expect((slot.state as AsyncData<String>).value, 'hello');

      slot.dispose();
    });

    test('failing run transitions AsyncLoading -> AsyncError', () async {
      final slot = AsyncSlot<int>();
      final observed = <AsyncState<int>>[];
      slot.addListener(() => observed.add(slot.state));

      final failure = StateError('boom');
      await slot.run(() async => throw failure);

      expect(observed.length, 2);
      expect(observed[0], isA<AsyncLoading<int>>());
      expect(observed[1], isA<AsyncError<int>>());
      final errState = slot.state as AsyncError<int>;
      expect(errState.error, same(failure));
      expect(errState.stackTrace, isNotNull);

      slot.dispose();
    });

    test('race condition: late resolution of earlier call is discarded', () async {
      final slot = AsyncSlot<String>();
      final completerA = Completer<String>();
      final completerB = Completer<String>();
      var notifications = 0;
      slot.addListener(() => notifications++);

      final futureA = slot.run(() => completerA.future);
      final futureB = slot.run(() => completerB.future);

      // Two AsyncLoading notifications so far.
      expect(notifications, 2);

      // B completes first.
      completerB.complete('B');
      await futureB;

      expect(notifications, 3);
      expect((slot.state as AsyncData<String>).value, 'B');

      // A completes later and must be silently ignored.
      completerA.complete('A');
      await futureA;

      expect(notifications, 3);
      expect((slot.state as AsyncData<String>).value, 'B');

      slot.dispose();
    });

    test('race condition: late error of earlier call is discarded', () async {
      final slot = AsyncSlot<String>();
      final completerA = Completer<String>();
      final completerB = Completer<String>();
      var notifications = 0;
      slot.addListener(() => notifications++);

      final futureA = slot.run(() => completerA.future);
      final futureB = slot.run(() => completerB.future);

      completerB.complete('B');
      await futureB;
      expect(notifications, 3);

      completerA.completeError(StateError('stale error'));
      await futureA;

      expect(notifications, 3);
      expect((slot.state as AsyncData<String>).value, 'B');

      slot.dispose();
    });

    test('disposal mid-flight ignores late completion without error', () async {
      final slot = AsyncSlot<String>();
      final completer = Completer<String>();
      var notifications = 0;
      slot.addListener(() => notifications++);

      final future = slot.run(() => completer.future);
      expect(notifications, 1);

      slot.dispose();
      completer.complete('late');
      await future;

      expect(notifications, 1);
      expect(slot.state, isA<AsyncLoading<String>>());
    });

    test('disposal mid-flight ignores late error without error', () async {
      final slot = AsyncSlot<String>();
      final completer = Completer<String>();
      var notifications = 0;
      slot.addListener(() => notifications++);

      final future = slot.run(() => completer.future);
      expect(notifications, 1);

      slot.dispose();
      completer.completeError(StateError('late error'));
      await future;

      expect(notifications, 1);
      expect(slot.state, isA<AsyncLoading<String>>());
    });

    test('run after dispose is a safe no-op', () async {
      final slot = AsyncSlot<int>();
      var ran = false;
      slot.dispose();

      await slot.run(() async {
        ran = true;
        return 42;
      });

      expect(ran, isFalse);
    });
  });
}
