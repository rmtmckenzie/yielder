import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/avoid_outer_capture_in_yield_builder.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_avoid_outer_capture_in_yield_builder', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(AvoidOuterCaptureInYieldBuilderRule())
        ..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags outer parameter captured inside YieldBuilder.setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

Widget make(String label) {
  return YieldBuilder(
    setup: (context, setState) sync* {
      yield* render((_) {
        label;
        return const SizedBox.shrink();
      });
    },
  );
}
''',
        [harness.lint(203, 5)],
      );
    });

    test('allows local variables declared inside YieldBuilder.setup() and const locals', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

Widget make() {
  const tag = 'ok';
  return YieldBuilder(
    setup: (context, setState) sync* {
      var count = 0;
      yield* render((_) {
        tag;
        count;
        return const SizedBox.shrink();
      });
    },
  );
}
''',
      );
    });

    test('allows State instance members and enclosing YieldWidget.setup locals (#6)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class Host extends StatefulWidget {
  const Host(this.title);
  final String title;
}

class HostState extends State<Host> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return YieldBuilder(
      setup: (context, setState) sync* {
        yield* render((_) {
          count;
          widget.title;
          return const SizedBox.shrink();
        });
      },
    );
  }
}

class OuterYield extends YieldWidget<OuterYield> {
  const OuterYield();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final notifier = context.read<ChangeNotifier>();
    yield* build((context, props) {
      return YieldBuilder(
        setup: (c, s) sync* {
          yield listen(notifier);
          yield* render((_) => const SizedBox.shrink());
        },
      );
    });
  }
}
''',
      );
    });
  });
}
