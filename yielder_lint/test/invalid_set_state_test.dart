import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/invalid_set_state.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_invalid_set_state', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(InvalidSetStateRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags synchronous setState() inside build()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    yield* build((context, props) {
      setState(() => count++);
      return const SizedBox.shrink();
    });
  }
}
''',
        [
          error(InvalidSetStateRule.inBuildCode, 302, 23),
        ],
      );
    });

    test('flags setState() inside onDispose()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(() => setState());
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          error(InvalidSetStateRule.inOnDisposeCode, 267, 10),
        ],
      );
    });

    test('flags passing setState tear-off directly to onDispose()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(setState);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          error(InvalidSetStateRule.inOnDisposeCode, 261, 8),
        ],
      );
    });

    test('flags synchronous setState() at top level of setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    setState(() => count = 1);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          error(InvalidSetStateRule.inSetupCode, 264, 25),
        ],
      );
    });

    test('allows setState() inside event handlers and async callbacks', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    Future<void>.value().then((_) => setState(() => count++));

    yield* build((context, props) {
      void onTap() => setState(() => count++);
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });
  });
}
