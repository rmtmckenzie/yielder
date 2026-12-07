import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/avoid_listen_in_yield_state.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_avoid_listen_in_yield_state', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(AvoidListenInYieldStateRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags listen() inside YieldState.setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final other = scope.read<ChangeNotifier>();
    yield listen(other);
  }
}
''',
        [harness.lint(233, 20)],
      );
    });

    test('allows effect() inside YieldState.setup()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final other = scope.read<ChangeNotifier>();
    yield effect(other, () => setState());
  }
}
''',
      );
    });

    test('allows listen() inside YieldWidget.setup()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final notifier = context.read<ChangeNotifier>();
    yield listen(notifier);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });
  });
}
