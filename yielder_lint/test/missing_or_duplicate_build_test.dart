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
    yield* build((context, props) => const SizedBox.shrink());
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          error(MissingOrDuplicateBuildRule.duplicateBuildCode, 308, 58),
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
    yield* build((context, props) => const SizedBox.shrink());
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

    test('allows mutually exclusive if/else build branches (#9)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget(this.compact);
  final bool compact;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    if (compact) {
      yield* build((context, props) => const SizedBox.shrink());
    } else {
      yield* build((context, props) => const SizedBox());
    }
  }
}
''',
      );
    });

    test('flags build inside a loop (#9)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    for (var i = 0; i < 2; i++) {
      yield* build((context, props) => const SizedBox.shrink());
    }
  }
}
''',
        [
          error(MissingOrDuplicateBuildRule.duplicateBuildCode, 281, 58),
        ],
      );
    });

    test('allows early-return branch before fallback build (#10)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget(this.compact);
  final bool compact;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    if (compact) {
      yield* build((context, props) => const SizedBox.shrink());
      return;
    }
    yield* build((context, props) => const SizedBox());
  }
}
''',
      );
    });
  });
}
