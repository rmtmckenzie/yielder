import 'package:test/test.dart';
import 'package:yielder_lint/src/assists/convert_field_to_owned_yield_value_assist.dart';
import 'package:yielder_lint/src/assists/convert_local_to_yield_value_assist.dart';
import 'package:yielder_lint/src/assists/convert_stateless_to_yield_widget_assist.dart';
import 'package:yielder_lint/src/assists/wrap_field_in_own_assist.dart';
import 'package:yielder_lint/src/rules/undisposed_resource.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_lint assists', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(UndisposedResourceRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('ConvertStatelessToYieldWidgetAssist converts StatelessWidget and rewrites field refs',
        () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class GreetingCard extends StatelessWidget {
  const GreetingCard({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Text('Hello, $name!');
  }
}
''';

      final result = await harness.applyAssistAt(
        input,
        'GreetingCard extends',
        ConvertStatelessToYieldWidgetAssist.new,
      );

      expect(result, contains('class GreetingCard extends YieldWidget<GreetingCard>'));
      expect(
        result,
        contains(
          'Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync*',
        ),
      );
      expect(result, contains('yield* build((context, widget)'));
      expect(result, contains(r"Text('Hello, ${widget.name}!')"));
    });

    test('ConvertLocalToYieldValueAssist converts setup() local variable and rewrites refs',
        () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class Counter extends YieldWidget<Counter> {
  const Counter();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    var count = 0;

    yield* build((context, widget) {
      count++;
      return Text('Count: $count');
    });
  }
}
''';

      final result = await harness.applyAssistAt(
        input,
        'var count = 0;',
        ConvertLocalToYieldValueAssist.new,
      );

      expect(
        result,
        contains("final count = YieldValue(0, debugLabel: 'count');"),
      );
      expect(result, contains('yield onDispose(count.dispose);'));
      expect(result, contains('yield listen(count);'));
      expect(result, contains('count.value++;'));
      expect(result, contains(r"Text('Count: ${count.value}')"));
    });

    test('ConvertFieldToOwnedYieldValueAssist upgrades YieldState field and rewrites refs',
        () async {
      const input = r'''
import 'package:yielder/yielder.dart';

class CartState extends YieldState {
  int count = 0;

  void add() {
    count++;
  }

  String label() => 'Items: $count';
}
''';

      final result = await harness.applyAssistAt(
        input,
        'int count = 0;',
        ConvertFieldToOwnedYieldValueAssist.new,
      );

      expect(
        result,
        contains(
          "late final count = own(YieldValue<int>(0, debugLabel: 'count'));",
        ),
      );
      expect(result, contains('count.value++;'));
      expect(result, contains(r"'Items: ${count.value}'"));
    });

    test('WrapFieldInOwnAssist wraps ChangeNotifier field on YieldState in own(...)',
        () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class SearchState extends YieldState {
  final controller = TextEditingController();
}
''';

      final result = await harness.applyAssistAt(
        input,
        'final controller',
        WrapFieldInOwnAssist.new,
      );

      expect(
        result,
        contains('late final controller = own(TextEditingController());'),
      );
    });
  });
}
