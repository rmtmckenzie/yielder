import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/avoid_watch_in_yield_state.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_avoid_watch_in_yield_state', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(AvoidWatchInYieldStateRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags watch() inside YieldState.setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(BuildContext context) sync* {
    final other = context.read<ChangeNotifier>();
    yield watch(other);
  }
}
''',
        [harness.lint(238, 19)],
      );
    });

    test('allows listen() inside YieldState.setup()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(BuildContext context) sync* {
    final other = context.read<ChangeNotifier>();
    yield listen(other, () => setState());
  }
}
''',
      );
    });

    test('allows watch() inside YieldWidget.setup()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final notifier = context.read<ChangeNotifier>();
    yield watch(notifier);
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });
  });
}
