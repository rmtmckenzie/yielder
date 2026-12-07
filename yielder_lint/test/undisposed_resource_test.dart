import 'package:test/test.dart';
import 'package:yielder_lint/src/fixes/add_on_dispose_fix.dart';
import 'package:yielder_lint/src/rules/undisposed_resource.dart';

import 'support/yielder_test_base.dart';

void main() {
  group('yielder_undisposed_resource', () {
    late YielderRuleHarness harness;

    setUp(() {
      harness = YielderRuleHarness(UndisposedResourceRule())..setUp();
    });

    tearDown(() => harness.tearDown());

    test('flags undisposed TextEditingController', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(251, 10)],
      );
    });

    test('allows disposed TextEditingController', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    yield onDispose(controller.dispose);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('flags undisposed custom ChangeNotifier', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class CustomController extends ChangeNotifier {}

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final custom = CustomController();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(301, 6)],
      );
    });

    test('flags undisposed Timer and StreamSubscription', () async {
      await harness.assertDiagnostics(
        r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget(this.stream);
  final Stream<int> stream;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final timer = Timer(Duration.zero, () {});
    final sub = stream.listen((_) {});
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(311, 5), harness.lint(358, 3)],
      );
    });

    test('allows YieldState handled by provide()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = AsyncSlot<int>();
    yield provide(slot);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('does not flag controllers obtained via context.read()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = context.read<TextEditingController>();
    yield listen(controller);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('quick fix inserts yield onDispose(controller.dispose)', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(
        fixed,
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    yield onDispose(controller.dispose);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('quick fix uses .cancel for StreamSubscription', () async {
      const input = r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget(this.stream);
  final Stream<int> stream;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final sub = stream.listen((_) {});
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(
        fixed,
        r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget(this.stream);
  final Stream<int> stream;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final sub = stream.listen((_) {});
    yield onDispose(sub.cancel);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
      );
    });

    test('quick fix uses .close for Sink', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MySink implements Sink<int> {
  @override
  void add(int data) {}
  @override
  void close() {}
}

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final events = MySink();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(fixed, contains('yield onDispose(events.close);'));
    });

    test('quick fix uses safe mounted + remove + dispose for OverlayEntry', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final entry = OverlayEntry(builder: (_) => const SizedBox.shrink());
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(
        fixed,
        contains(
          'yield onDispose(() { if (entry.mounted) entry.remove(); entry.dispose(); });',
        ),
      );
    });

    test('flags controller used inside build() when not disposed (#1)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final controller = TextEditingController();
    yield* build((context, props) {
      controller;
      return const SizedBox.shrink();
    });
  }
}
''',
        [harness.lint(251, 10)],
      );
    });

    test('flags undisposed AnimationController (#2)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> with YieldTickerMixin<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final anim = AnimationController(vsync: vsyncOf(context));
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(283, 4)],
      );
    });

    test('flags non-YieldState disposable passed to provide() (#10)', () async {
      await harness.assertDiagnostics(
        r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final scroll = ScrollController();
    yield provide(scroll);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''',
        [harness.lint(251, 6)],
      );
    });

    test('quick fix inserts yield provide(s) for YieldState (#17)', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = AsyncSlot<int>();
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(fixed, contains('yield provide(slot);'));
    });

    test('quick fix converts existing provideValue(s) to provide(s) for YieldState (#11)', () async {
      const input = r'''
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyWidget extends YieldWidget<MyWidget> {
  const MyWidget();

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {
    final slot = AsyncSlot<int>();
    yield provideValue(slot);
    yield* build((context, props) => const SizedBox.shrink());
  }
}
''';

      final fixed = await harness.applyFixForFirstDiagnostic(
        input,
        AddOnDisposeFix.new,
      );

      expect(fixed, contains('yield provide(slot);'));
      expect(fixed, isNot(contains('provideValue')));
    });

    test('allows YieldState resources registered with own() and ownWith()', () async {
      await harness.assertNoDiagnostics(
        r'''
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:yielder/yielder.dart';

class MyState extends YieldState {
  @override
  Iterable<YieldItem> setup(YieldReader scope) sync* {
    final c = own(TextEditingController());
    final f = FocusNode();
    own(f);
    final t = Timer(Duration.zero, () {});
    ownWith(t, (timer) {});
  }
}
''',
      );
    });
  });
}
