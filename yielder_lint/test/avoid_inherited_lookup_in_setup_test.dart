import 'package:test/test.dart';
import 'package:yielder_lint/src/rules/avoid_inherited_lookup_in_setup.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_avoid_inherited_lookup_in_setup', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(AvoidInheritedLookupInSetupRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags Theme.of(context) in setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/material.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final theme = Theme.of(context);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(260, 17)],
      );
    });

    test('flags MediaQuery.sizeOf(context) in setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final size = MediaQuery.sizeOf(context);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(258, 26)],
      );
    });

    test('flags context.dependOnInheritedWidgetOfExactType in setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    context.dependOnInheritedWidgetOfExactType<MediaQuery>();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(245, 56)],
      );
    });

    test('allows inherited lookups inside yield* build(...)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/material.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, props) {
      Theme.of(context);
      MediaQuery.sizeOf(context);
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });

    test('allows Navigator.of(context) in setup() (#8)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    Navigator.of(context);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('flags prefixed import m.Theme.of(context) and Provide.create (#8)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/material.dart' as m;
import 'package:yielder/yielder.dart';

final p = Provide.create((ctx) => m.Theme.of(ctx));
''',
        [harness.lint(119, 15)],
      );
    });

    test('flags Form.of(context) in setup() (#5)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    Form.of(context);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(245, 16)],
      );
    });

    test('flags dot-shorthand .create((ctx) => Theme.of(ctx)) (#4)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/material.dart';
import 'package:yielder/yielder.dart';

final List<Provide<Object>> providers = [
  .create((ctx) => Theme.of(ctx)),
];
''',
        [harness.lint(141, 13)],
      );
    });

    test('flags context.watch() and context.maybeWatch() in setup()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    context.watch<String>();
    context.maybeWatch<int>();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [
          harness.lint(245, 23),
          harness.lint(274, 25),
        ],
      );
    });

    test('allows context.watch() inside yield* build(...)', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    yield* build((context, props) {
      context.watch<String>();
      context.maybeWatch<int>();
      return const SizedBox.shrink();
    });
  }
}
''',
      );
    });

    test('flags context.watchKey(), maybeWatchKey(), and Provide.key()', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/material.dart';
import 'package:yielder/yielder.dart';

const k = YieldKey<String>('k');
final p = Provide.key(k, (ctx) => Theme.of(ctx).toString());

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    context.watchKey(k);
    context.maybeWatchKey(k);
    yield* build((context, widget) => const SizedBox.shrink());
  }
}
''',
        [
          harness.lint(147, 13),
          harness.lint(341, 19),
          harness.lint(366, 24),
        ],
      );
    });
  });
}
