import 'package:test/test.dart';
import 'package:yielder_lint/src/fixes/add_listen_fix.dart';
import 'package:yielder_lint/src/rules/unlistened_in_build.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_unlistened_in_build', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(UnlistenedInBuildRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags Computed read in build() without yield listen()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final source = context.read<YieldValue<int>>();
    final doubled = source.computed((v) => v * 2);
    yield* build((context, props) {
      final _ = doubled.value;
      return const SizedBox.shrink();
    });
  }
}
''',
        [harness.lint(303, 7)],
      );
    });

    test('allows Computed when yield listen() is present', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final source = context.read<YieldValue<int>>();
    final doubled = source.computed((v) => v * 2);
    yield listen(doubled);
    yield* build((context, props) {
      final _ = doubled.value;
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });

    test('does not flag Computed read only inside event callback in build()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final source = context.read<YieldValue<int>>();
    final doubled = source.computed((v) => v * 2);
    yield* build((context, props) {
      int readLater() => doubled.value;
      final _ = readLater;
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });

    test('quick fix inserts yield listen(<var>);', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final source = context.read<YieldValue<int>>();
    final doubled = source.computed((v) => v * 2);
    yield* build((context, props) {
      final _ = doubled.value;
      return const SizedBox.shrink();
    });
  }
}
''';
      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddListenFix.new,
      );
      expect(
        fixed,
        contains(
          '    final doubled = source.computed((v) => v * 2);\n'
          '    yield listen(doubled);',
        ),
      );
    });

    test('flags AsyncSlot read via .state in build() without yield listen()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = context.read<AsyncSlot<String>>();
    yield* build((context, widget) {
      final _ = slot.state;
      return const SizedBox.shrink();
    });
  }
}
''',
        [harness.lint(251, 4)],
      );
    });
  });
}
