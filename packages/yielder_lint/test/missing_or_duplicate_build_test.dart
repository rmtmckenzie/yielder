import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/missing_or_duplicate_build.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_missing_or_duplicate_build', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(MissingOrDuplicateBuildRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags missing yield* build(...)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(() {});
  }
}
''',
        [
          error(MissingOrDuplicateBuildRule.missingBuildCode, 181, 5),
        ],
      );
    });

    test('flags duplicate yield* build(...)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          error(MissingOrDuplicateBuildRule.duplicateBuildCode, 318, 68),
        ],
      );
    });

    test('allows single yield* build(...)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('allows YieldState.setup without build', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(BuildContext context) sync* {
    yield onDispose(() {});
  }
}
''',
      );
    });
  });
}
