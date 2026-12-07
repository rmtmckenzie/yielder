import 'package:test/test.dart';
import 'package:yielder_lint/src/fixes/use_widget_param_fix.dart';
import 'package:yielder_lint/src/rules/prefer_widget_param.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_prefer_widget_param', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(PreferWidgetParamRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags bare widget field access inside build() and quick-fixes to widget.*', () async {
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
      await harness.assertDiagnostics(input, [harness.lint(349, 5)]);

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('final text = widget.label;'));
    });

    test('flags explicit this.field access and quick-fixes to widget.field', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, widget) {
      final text = this.label;
      return const SizedBox.shrink();
    });
  }
}
''';
      await harness.assertDiagnostics(input, [harness.lint(349, 10)]);

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('final text = widget.label;'));
    });

    test('quick-fixes unbraced string interpolation \$label to \${widget.label}', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CounterCard extends YieldWidget<CounterCard> {
  const CounterCard({required this.label});
  final String label;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, widget) {
      final text = 'Title: $label';
      return const SizedBox.shrink();
    });
  }
}
''';
      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains(r"final text = 'Title: ${widget.label}';"));
    });

    test('flags bare widget callback invocation inside nested closure in build()', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class ActionButton extends YieldWidget<ActionButton> {
  const ActionButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, widget) {
      void handler() {
        onTap();
      }
      final _ = handler;
      return const SizedBox.shrink();
    });
  }
}
''';
      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('widget.onTap();'));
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
    yield* build((context, w) {
      final text = label;
      return const SizedBox.shrink();
    });
  }
}
''';
      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('final text = w.label;'));
    });

    test('renames wildcard _ parameter to widget when applying quick fix', () async {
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
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('yield* build((context, widget) {'));
      expect(fixed, contains('final text = widget.label;'));
    });

    test('allows widget.field, local variables, and static fields', () async {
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
    yield* build((context, widget) {
      final text = '$prefix ${widget.label}: $count';
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });

    test('flags stale this access in setup() closures and quick-fixes to widgetOf(context)', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class TickerCard extends YieldWidget<TickerCard> {
  const TickerCard({required this.onTick});
  final VoidCallback onTick;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDispose(() {
      onTick();
    });
    yield* build((context, widget) => const SizedBox.shrink());
  }
}
''';
      await harness.assertDiagnostics(input, [harness.lint(329, 6)]);

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('widgetOf(context).onTick();'));
    });

    test('quick-fixes stale this inside onDisposeWidget and effect to widget parameter', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class WatcherCard extends YieldWidget<WatcherCard> {
  const WatcherCard({required this.onDone});
  final VoidCallback onDone;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield onDisposeWidget((widget) {
      onDone();
    });
    yield* build((context, widget) => const SizedBox.shrink());
  }
}
''';
      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        UseWidgetParamFix.new,
      );
      expect(fixed, contains('widget.onDone();'));
    });
  });
}
