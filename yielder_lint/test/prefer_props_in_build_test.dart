import 'package:test/test.dart';
import 'package:yielder_lint/src/fixes/use_props_in_build_fix.dart';
import 'package:yielder_lint/src/rules/prefer_props_in_build.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_prefer_props_in_build', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(PreferPropsInBuildRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags bare widget field access inside build() and quick-fixes to props.*', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, props) {
      final text = label;
      return const SizedBox.shrink();
    });
  }
}
''';

      await harness.assertDiagnostics(input, [harness.lint(348, 5)]);

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains('final text = props.label;'));
    });

    test('flags explicit this.field access and quick-fixes to props.field', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, props) {
      final text = this.label;
      return const SizedBox.shrink();
    });
  }
}
''';

      await harness.assertDiagnostics(input, [harness.lint(348, 10)]);

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains('final text = props.label;'));
    });

    test('quick-fixes unbraced string interpolation \$label to \${props.label}', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    yield* build((context, props) {
      final text = '$label: $count';
      return const SizedBox.shrink();
    });
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains(r"final text = '${props.label}: $count';"));
    });

    test('flags bare widget callback invocation inside nested closure in build()', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class ActionCard extends YieldWidget<ActionCard> {
  const ActionCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, props) {
      void handle() => onTap();
      handle();
      return const SizedBox.shrink();
    });
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains('void handle() => props.onTap();'));
    });

    test('uses custom second parameter name in quick fix', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, widget) {
      final text = label;
      return const SizedBox.shrink();
    });
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains('final text = widget.label;'));
    });

    test('renames wildcard _ parameter to props when applying quick fix', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, _) {
      final text = label;
      return const SizedBox.shrink();
    });
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UsePropsInBuildFix.new,
      );
      expect(fixed, contains('yield* build((context, props) {'));
      expect(fixed, contains('final text = props.label;'));
    });

    test('allows props.field, local variables, and static fields', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;
  static const prefix = 'Count';

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;
    yield* build((context, props) {
      final text = '$prefix ${props.label}: $count';
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });
  });
}
