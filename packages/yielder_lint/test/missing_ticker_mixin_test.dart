import 'package:test/test.dart';
import 'package:yielder_lint/src/fixes/add_ticker_mixin_fix.dart';
import 'package:yielder_lint/src/rules/missing_ticker_mixin.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_missing_ticker_mixin', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(MissingTickerMixinRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags AnimationController in YieldWidget without YieldTickerMixin', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(vsync: context);
    yield onDispose(controller.dispose);
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(264, 35)],
      );
    });

    test('allows AnimationController when YieldTickerMixin is mixed in', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> with YieldTickerMixin<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(vsync: vsyncOf(context));
    yield onDispose(controller.dispose);
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('quick fix adds with YieldTickerMixin<W>', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = AnimationController(vsync: context);
    yield onDispose(controller.dispose);
    yield* build<MyWidget>((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddTickerMixinFix.new,
      );

      expect(
        fixed,
        contains(
          'class MyWidget extends YieldWidget<MyWidget> '
          'with YieldTickerMixin<MyWidget> {',
        ),
      );
    });
  });
}
