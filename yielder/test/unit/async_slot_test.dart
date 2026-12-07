import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

void main() {
  group('AsyncSlot', () {
    test('initial state is AsyncLoading with null previous', () {
      final slot = AsyncSlot<int>();
      expect(slot.state, isA<AsyncLoading<int>>());
      expect(slot.value, same(slot.state));
      expect((slot.state as AsyncLoading<int>).previous, isNull);
      slot.dispose();
    });

    test('initial run transitions AsyncLoading -> AsyncData without redundant loading notification', () async {
      final slot = AsyncSlot<String>();
      final observed = <AsyncState<String>>[];
      slot.addListener(() => observed.add(slot.state));

      await slot.run((_) async => 'hello');

      expect(observed.length, 1);
      expect(observed[0], isA<AsyncData<String>>());
      expect((slot.state as AsyncData<String>).value, 'hello');

      slot.dispose();
    });

    test('refresh preserves previous value in AsyncLoading.previous', () async {
      final slot = AsyncSlot<String>();
      await slot.run((_) async => 'v1');

      final observed = <AsyncState<String>>[];
      slot.addListener(() => observed.add(slot.state));

      final completer = Completer<String>();
      final future = slot.run((_) => completer.future);

      expect(slot.state, isA<AsyncLoading<String>>());
      expect((slot.state as AsyncLoading<String>).previous, 'v1');
      await Future<void>.microtask(() {});
      expect(observed.length, 1);
      expect(observed[0], isA<AsyncLoading<String>>());
      expect((observed[0] as AsyncLoading<String>).previous, 'v1');

      completer.complete('v2');
      await future;

      expect(observed.length, 2);
      expect((observed[1] as AsyncData<String>).value, 'v2');

      slot.dispose();
    });

    test('failing run transitions AsyncLoading -> AsyncError', () async {
      final slot = AsyncSlot<int>();
      final observed = <AsyncState<int>>[];
      slot.addListener(() => observed.add(slot.state));

      final failure = StateError('boom');
      await slot.run((_) async => throw failure);

      expect(observed.length, 1);
      expect(observed[0], isA<AsyncError<int>>());
      final errState = slot.state as AsyncError<int>;
      expect(errState.error, same(failure));
      expect(errState.stackTrace, isNotNull);

      slot.dispose();
    });

    test('restartable cancels prior CancelToken and discards late resolution', () async {
      final slot = AsyncSlot<String>();
      final completerA = Completer<String>();
      final completerB = Completer<String>();
      late CancelToken tokenA;
      late CancelToken tokenB;
      var cancelCallbackFired = false;
      var notifications = 0;
      slot.addListener(() => notifications++);

      final futureA = slot.run((token) {
        tokenA = token;
        token.onCancel(() => cancelCallbackFired = true);
        return completerA.future;
      });
      final futureB = slot.run((token) {
        tokenB = token;
        return completerB.future;
      });

      expect(tokenA.isCancelled, isTrue);
      expect(cancelCallbackFired, isTrue);
      await expectLater(tokenA.whenCancelled, completes);
      expect(tokenB.isCancelled, isFalse);

      completerB.complete('B');
      await futureB;

      expect(notifications, 1);
      expect((slot.state as AsyncData<String>).value, 'B');

      completerA.complete('A');
      await futureA;

      expect(notifications, 1);
      expect((slot.state as AsyncData<String>).value, 'B');

      slot.dispose();
    });

    test('cancel() cancels active token and ignores late completion', () async {
      final slot = AsyncSlot<String>();
      final completer = Completer<String>();
      late CancelToken activeToken;

      final future = slot.run((token) {
        activeToken = token;
        return completer.future;
      });
      expect(slot.isRunning, isTrue);

      slot.cancel();
      expect(activeToken.isCancelled, isTrue);
      expect(slot.isRunning, isFalse);

      completer.complete('ignored');
      await future;
      expect(slot.state, isA<AsyncLoading<String>>());

      slot.dispose();
    });

    test('droppable concurrency ignores overlapping runs while in-flight', () async {
      final slot = AsyncSlot<String>(concurrency: AsyncConcurrency.droppable);
      final completer = Completer<String>();
      var secondRan = false;

      final first = slot.run((_) => completer.future);
      await slot.run((_) async {
        secondRan = true;
        return 'second';
      });

      expect(secondRan, isFalse);
      completer.complete('first');
      await first;
      expect((slot.state as AsyncData<String>).value, 'first');

      slot.dispose();
    });

    test('coalesce concurrency runs at most one latest queued task after active finishes', () async {
      final slot = AsyncSlot<String>(concurrency: AsyncConcurrency.coalesce);
      final completer = Completer<String>();
      final ran = <String>[];

      final first = slot.run((_) {
        ran.add('first');
        return completer.future;
      });
      // Queue two overlapping calls; only the latest ('third') should run.
      unawaited(slot.run((_) async {
        ran.add('second');
        return 'second';
      }));
      unawaited(slot.run((_) async {
        ran.add('third');
        return 'third';
      }));

      completer.complete('first');
      await first;

      expect(ran, ['first', 'third']);
      expect((slot.state as AsyncData<String>).value, 'third');

      slot.dispose();
    });

    test('bindStream updates AsyncData/AsyncError, preserves previous on re-bind, and cancels on dispose', () async {
      final slot = AsyncSlot<String>();
      final controllerA = StreamController<String>();
      final controllerB = StreamController<String>();

      slot.bindStream(controllerA.stream);
      controllerA.add('a1');
      await Future<void>.delayed(Duration.zero);
      expect((slot.state as AsyncData<String>).value, 'a1');

      // Re-bind to stream B: cancels A and preserves 'a1' in AsyncLoading.previous.
      slot.bindStream(controllerB.stream);
      expect(slot.state, isA<AsyncLoading<String>>());
      expect((slot.state as AsyncLoading<String>).previous, 'a1');
      expect(controllerA.hasListener, isFalse);

      controllerB.add('b1');
      await Future<void>.delayed(Duration.zero);
      expect((slot.state as AsyncData<String>).value, 'b1');

      controllerB.addError(StateError('stream fail'));
      await Future<void>.delayed(Duration.zero);
      expect(slot.state, isA<AsyncError<String>>());

      slot.dispose();
      expect(controllerB.hasListener, isFalse);

      await controllerA.close();
      await controllerB.close();
    });

    test('implements ValueListenable for Dart 3 Record .computed(...) interop', () async {
      final usd = YieldValue<double>(10.0);
      final rate = AsyncSlot<double>();
      final display = (usd, rate).computed<AsyncState<double>>(
        (amount, rateState) => switch (rateState) {
          AsyncData(:final value) => AsyncData(amount * value),
          AsyncLoading(:final previous) =>
            AsyncLoading(previous: previous != null ? amount * previous : null),
          AsyncError(:final error, :final stackTrace) =>
            AsyncError(error, stackTrace),
        },
      );

      var notifications = 0;
      display.addListener(() => notifications++);
      expect(display.value, isA<AsyncLoading<double>>());

      await rate.run((_) async => 2.0);
      expect((display.value as AsyncData<double>).value, 20.0);
      expect(notifications, 1);

      usd.value = 15.0;
      expect((display.value as AsyncData<double>).value, 30.0);
      expect(notifications, 2);

      usd.dispose();
      rate.dispose();
    });

    test('disposal mid-flight cancels token and ignores late completion/error', () async {
      final slot = AsyncSlot<String>();
      final completer = Completer<String>();
      late CancelToken token;
      var notifications = 0;
      slot.addListener(() => notifications++);

      final future = slot.run((t) {
        token = t;
        return completer.future;
      });
      slot.dispose();

      expect(token.isCancelled, isTrue);
      completer.complete('late');
      await future;
      expect(notifications, 0);
      expect(slot.state, isA<AsyncLoading<String>>());
    });

    test('run after dispose is a safe no-op', () async {
      final slot = AsyncSlot<int>();
      var ran = false;
      slot.dispose();

      await slot.run((_) async {
        ran = true;
        return 42;
      });

      expect(ran, isFalse);
    });
  });

  group('AsyncPool', () {
    test('manages concurrent keyed slots, per-key cancel, evict, clear, and dispose', () async {
      final pool = AsyncPool<String, String>();
      final completerA = Completer<String>();
      final completerB = Completer<String>();
      late CancelToken tokenA;
      var poolChanges = 0;
      pool.addListener(() => poolChanges++);

      final runA = pool.run('a', (t) {
        tokenA = t;
        return completerA.future;
      });
      final runB = pool.run('b', (_) => completerB.future);

      expect(pool.keys, containsAll(['a', 'b']));
      expect(poolChanges, 2);

      // Cancel 'a' while 'b' succeeds.
      pool.cancel('a');
      expect(tokenA.isCancelled, isTrue);

      completerB.complete('done-b');
      await runB;
      expect((pool.stateOf('b') as AsyncData<String>).value, 'done-b');

      completerA.complete('late-a');
      await runA;
      expect(pool.stateOf('a'), isA<AsyncLoading<String>>());

      // Evict 'a' disposes its slot and removes key.
      final slotA = pool.slot('a');
      pool.evict('a');
      expect(slotA.disposed, isTrue);
      expect(pool.containsKey('a'), isFalse);
      expect(pool.stateOf('a'), isNull);

      // Clear disposes remaining slots.
      final slotB = pool.slot('b');
      pool.clear();
      expect(slotB.disposed, isTrue);
      expect(pool.keys, isEmpty);

      // bindStream works per-key too.
      final sc = StreamController<String>();
      pool.bindStream('s1', sc.stream);
      sc.add('live');
      await Future<void>.delayed(Duration.zero);
      expect((pool.stateOf('s1') as AsyncData<String>).value, 'live');

      pool.dispose();
      expect(sc.hasListener, isFalse);
      await sc.close();
    });
  });
}
