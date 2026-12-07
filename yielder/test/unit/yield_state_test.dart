import 'package:flutter_test/flutter_test.dart';
import 'package:yielder/yielder.dart';

class _CounterState extends YieldState {
  int count = 0;
  String label = 'initial';

  void increment() => setState(() => count++);

  void setLabel(String value) => setState(() => label = value);

  void ping() => setState();

  void mutate(void Function() fn) => setState(fn);
}

class _DerivedCounterState extends YieldState {
  _DerivedCounterState({required this.log});

  final List<String> log;
  int doubled = 0;
  int effectCalls = 0;

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final counter = scope.read<_CounterState>();
    final prefix = scope.read<String>(tag: #prefix);
    doubled = counter.count * 2;

    yield effect(
      counter,
      () {
        effectCalls++;
        setState(() => doubled = counter.count * 2);
      },
      select: () => counter.count,
    );
    yield onDispose(() => log.add('$prefix:first'));
    yield onDispose(() => log.add('$prefix:second'));
  }

  @override
  void dispose() {
    log.add('derived:disposed');
    super.dispose();
  }
}

class _ThrowingState extends YieldState {
  _ThrowingState(this.log);

  final List<String> log;

  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    yield onDispose(() => log.add('rolled_back'));
    throw StateError('boom');
  }

  @override
  void dispose() {
    log.add('throwing_disposed');
    super.dispose();
  }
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

  group('YieldContainer', () {
    test('mounts YieldStates with cross-state select effect and LIFO disposal without widgets', () {
      final log = <String>[];
      final container = YieldContainer();
      container.provideValue<String>('tag', tag: #prefix);
      final counter = container.provide(_CounterState());
      final derived = container.provide(_DerivedCounterState(log: log));

      expect(derived.doubled, 0);
      expect(derived.effectCalls, 0);

      // Unrelated field mutation should be skipped by `select: () => counter.count`.
      counter.setLabel('changed');
      expect(derived.effectCalls, 0);

      // Selected field mutation triggers effect.
      counter.increment();
      expect(derived.effectCalls, 1);
      expect(derived.doubled, 2);

      container.dispose();
      expect(container.disposed, isTrue);
      expect(counter.disposed, isTrue);
      expect(derived.disposed, isTrue);
      expect(log, ['tag:second', 'tag:first', 'derived:disposed']);

      // Listeners were unsubscribed on dispose.
      counter.increment();
      expect(derived.effectCalls, 1);
    });

    test('supports parent container lookups and provideValue without disposing value', () {
      final external = _CounterState();
      final parent = YieldContainer();
      parent.provideValue<_CounterState>(external);
      final child = YieldContainer(parent: parent);

      expect(child.read<_CounterState>(), same(external));
      expect(child.maybeRead<int>(), isNull);
      expect(() => child.read<int>(), throwsStateError);

      child.dispose();
      parent.dispose();
      expect(external.disposed, isFalse);
      external.dispose();
    });

    test('rolls back disposers when YieldState.setup throws', () {
      final log = <String>[];
      final container = YieldContainer();
      expect(
        () => container.provide(_ThrowingState(log)),
        throwsStateError,
      );
      expect(log, ['rolled_back', 'throwing_disposed']);
      container.dispose();
    });
  });
}
