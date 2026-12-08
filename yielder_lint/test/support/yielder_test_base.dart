import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/diagnostic/diagnostic.dart';
import 'package:analyzer_plugin/protocol/protocol_common.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';

/// Test harness for `yielder_lint` rules and quick fixes that registers
/// lightweight stub definitions for `package:flutter` and `package:yielder`.
class YielderRuleHarness extends AnalysisRuleTest {
  YielderRuleHarness(AbstractAnalysisRule ruleToTest) {
    rule = ruleToTest;
  }

  @override
  void setUp() {
    newPackage('flutter')
      ..addFile('lib/scheduler.dart', r'''
typedef TickerCallback = void Function(Duration elapsed);

abstract class TickerProvider {
  Ticker createTicker(TickerCallback onTick);
}

class Ticker {
  Ticker(TickerCallback onTick);
  void dispose() {}
}
''')
      ..addFile('lib/widgets.dart', r'''
export 'scheduler.dart';

typedef VoidCallback = void Function();

abstract class Listenable {
  const Listenable();
  void addListener(VoidCallback listener);
  void removeListener(VoidCallback listener);
}

class ChangeNotifier implements Listenable {
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
  void dispose() {}
}

abstract class ValueListenable<T> extends Listenable {
  const ValueListenable();
  T get value;
}

class ValueNotifier<T> extends ChangeNotifier implements ValueListenable<T> {
  ValueNotifier(this.value);
  @override
  T value;
}

class TextEditingController extends ChangeNotifier {
  TextEditingController({String? text});
}

class ScrollController extends ChangeNotifier {
  ScrollController();
}

class FocusNode extends ChangeNotifier {
  FocusNode();
}

class Animation<T> implements Listenable {
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

class AnimationController extends Animation<double> {
  AnimationController({required Object vsync, Duration? duration});
  void dispose() {}
}

class OverlayEntry {
  OverlayEntry({required Widget Function(BuildContext) builder});
  bool get mounted => true;
  void remove() {}
  void dispose() {}
}

class Navigator {
  static Object of(BuildContext context) => Object();
}

class Form {
  static Object of(BuildContext context) => Object();
}

abstract class StatelessWidget extends Widget {
  const StatelessWidget({super.key});
  Widget build(BuildContext context);
}

abstract class StatefulWidget extends Widget {
  const StatefulWidget({super.key});
}

abstract class State<T extends StatefulWidget> {
  T get widget => throw UnimplementedError();
  Widget build(BuildContext context);
}

abstract class BuildContext {
  T? dependOnInheritedWidgetOfExactType<T extends InheritedWidget>({Object? aspect});
}

abstract class Widget {
  const Widget({this.key});
  final Object? key;
}

abstract class InheritedWidget extends Widget {
  const InheritedWidget({super.key});
}

class SizedBox extends Widget {
  const SizedBox({super.key});
  const SizedBox.shrink({super.key});
}

class Text extends Widget {
  const Text(String data, {super.key});
}

class Size {
  const Size(this.width, this.height);
  final double width;
  final double height;
}

class MediaQueryData {
  const MediaQueryData({this.size = const Size(800, 600)});
  final Size size;
}

class MediaQuery extends InheritedWidget {
  const MediaQuery({super.key});
  static MediaQueryData of(BuildContext context) => const MediaQueryData();
  static Size sizeOf(BuildContext context) => const Size(800, 600);
}
''')
      ..addFile('lib/material.dart', r'''
export 'widgets.dart';

import 'widgets.dart';

class ThemeData {
  const ThemeData();
}

class Theme {
  static ThemeData of(BuildContext context) => const ThemeData();
}
''');

    newPackage('yielder').addFile('lib/yielder.dart', r'''
import 'package:flutter/widgets.dart';

typedef YieldSetState = void Function([VoidCallback? fn]);

sealed class YieldItem {
  const YieldItem();
}

YieldItem onDispose(VoidCallback callback) => throw UnimplementedError();
YieldItem onDisposeAll(Iterable<VoidCallback> callbacks) => throw UnimplementedError();
YieldItem listen<R>(Listenable listenable, {R Function()? select, bool Function(R, R)? equals}) => throw UnimplementedError();
YieldItem sideEffect<R>(Listenable listenable, VoidCallback callback, {R Function()? select, bool Function(R, R)? equals}) => throw UnimplementedError();
YieldItem provide<T extends Object>(T value) => throw UnimplementedError();
YieldItem provideValue<T extends Object>(T value) => throw UnimplementedError();
Iterable<YieldItem> render(Widget Function(BuildContext context) builder) sync* {}

abstract class YieldWidget<W extends YieldWidget<W>> extends Widget {
  const YieldWidget({super.key});
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState);
  Iterable<YieldItem> build(Widget Function(BuildContext context, W widget) builder) sync* {}
  YieldItem onUpdate(void Function(W oldWidget, W newWidget) callback) => throw UnimplementedError();
  W widgetOf(BuildContext context) => throw UnimplementedError();
  YieldItem onDisposeWidget(void Function(W widget) callback) => throw UnimplementedError();
  YieldItem effect<R>(Listenable listenable, void Function(W widget) callback, {R Function()? select, bool Function(R, R)? equals}) => throw UnimplementedError();
}

class YieldBuilder extends YieldWidget<YieldBuilder> {
  const YieldBuilder({
    super.key,
    required Iterable<YieldItem> Function(BuildContext context, YieldSetState setState) setup,
  });

  const factory YieldBuilder.ticker({
    Object? key,
    required Iterable<YieldItem> Function(BuildContext context, YieldSetState setState) setup,
  }) = YieldBuilder;

  @override
  Iterable<YieldItem> setup(BuildContext context, YieldSetState setState) sync* {}
}

class YieldKey<T extends Object> {
  const YieldKey([this.debugLabel]);
  final String? debugLabel;
}

sealed class Provide<T extends Object> {
  const Provide._();
  static Provide<T> create<T extends Object>(T Function(BuildContext context) create, {Object? tag}) => throw UnimplementedError();
  static Provide<T> value<T extends Object>(T value, {Object? tag}) => throw UnimplementedError();
  static Provide<T> key<T extends Object>(YieldKey<T> key, T Function(BuildContext context) create) => throw UnimplementedError();
  static Provide<T> valueKey<T extends Object>(YieldKey<T> key, T value) => throw UnimplementedError();
}

abstract interface class YieldReader {
  T read<T extends Object>({Object? tag});
  T? maybeRead<T extends Object>({Object? tag});
  T readKey<T extends Object>(YieldKey<T> key);
  T? maybeReadKey<T extends Object>(YieldKey<T> key);
}

abstract class YieldState extends ChangeNotifier {
  Iterable<YieldItem> setup(YieldReader scope) sync* {}
  T own<T extends ChangeNotifier>(T resource) => resource;
  T ownWith<T>(T resource, void Function(T resource) dispose) => resource;
  YieldItem effect<R>(Listenable listenable, VoidCallback callback, {R Function()? select, bool Function(R, R)? equals}) => throw UnimplementedError();
  void setState([VoidCallback? fn, String? action]) {}
}

class AsyncSlot<T> extends YieldState implements ValueListenable<Object> {
  AsyncSlot();
  Object get state => Object();
  @override
  Object get value => Object();
}

class AsyncPool<K, T> extends YieldState {
  AsyncPool();
}

class YieldValue<T> extends ChangeNotifier implements ValueListenable<T> {
  YieldValue(this.value);
  @override
  T value;
}

class Computed<T> extends ChangeNotifier implements ValueListenable<T> {
  Computed(Iterable<Listenable> dependencies, T Function() compute);
  @override
  T get value => throw UnimplementedError();
}

extension ComputedValueExt<A> on ValueListenable<A> {
  Computed<R> computed<R>(R Function(A a) compute) => throw UnimplementedError();
}

mixin YieldTickerMixin<W extends YieldWidget<W>> on YieldWidget<W> {
  TickerProvider vsyncOf(BuildContext context) => throw UnimplementedError();
}

extension YieldContextExt on BuildContext {
  T read<T extends Object>({Object? tag}) => throw UnimplementedError();
  T? maybeRead<T extends Object>({Object? tag}) => null;
  T readKey<T extends Object>(YieldKey<T> key) => throw UnimplementedError();
  T? maybeReadKey<T extends Object>(YieldKey<T> key) => null;
  T watch<T extends Object>({Object? tag}) => throw UnimplementedError();
  T? maybeWatch<T extends Object>({Object? tag}) => null;
  T watchKey<T extends Object>(YieldKey<T> key) => throw UnimplementedError();
  T? maybeWatchKey<T extends Object>(YieldKey<T> key) => null;
  YieldReader get reader => throw UnimplementedError();
  TickerProvider get vsync => throw UnimplementedError();
}
''');

    super.setUp();
  }

  /// Runs [createProducer] on the first reported diagnostic matching [rule]
  /// in [code], applies its edits, and returns the resulting source code.
  Future<String> applyFixForFirstDiagnostic(
    String code,
    ResolvedCorrectionProducer Function({
      required CorrectionProducerContext context,
    }) createProducer,
  ) async {
    final testFile = newFile(testFilePath, code);
    final analysisContext = contextFor2(testFile);
    analysisContext.changeFile(testFile.path);
    await analysisContext.applyPendingFileChanges();
    final unitResult =
        await analysisContext.currentSession.getResolvedUnit(testFile.path)
            as ResolvedUnitResult;
    final diagnostics = unitResult.diagnostics
        .where((d) => rule.diagnosticCodes.contains(d.diagnosticCode))
        .toList();
    if (diagnostics.isEmpty) {
      throw StateError('Expected at least one diagnostic from ${rule.name}');
    }
    return _applyFix(code, unitResult, diagnostics.first, createProducer);
  }

  Future<String> _applyFix(
    String code,
    ResolvedUnitResult unitResult,
    Diagnostic diagnostic,
    ResolvedCorrectionProducer Function({
      required CorrectionProducerContext context,
    }) createProducer,
  ) async {
    final libraryResult = await unitResult.session.getResolvedLibraryByElement(
      unitResult.libraryElement,
    ) as ResolvedLibraryResult;

    final context = CorrectionProducerContext.createResolved(
      libraryResult: libraryResult,
      unitResult: unitResult,
      diagnostic: diagnostic,
      selectionOffset: diagnostic.problemMessage.offset,
      selectionLength: diagnostic.problemMessage.length,
    );

    final producer = createProducer(context: context);
    final builder = ChangeBuilder(session: unitResult.session);
    await producer.compute(builder);

    final edits = builder.sourceChange.edits;
    if (edits.isEmpty) return code;
    return SourceEdit.applySequence(code, edits.first.edits);
  }

  /// Runs an assist [createProducer] at the first occurrence of [marker] in
  /// [code] (without requiring a diagnostic) and returns the edited source.
  Future<String> applyAssistAt(
    String code,
    String marker,
    ResolvedCorrectionProducer Function({
      required CorrectionProducerContext context,
    }) createProducer,
  ) async {
    final offset = code.indexOf(marker);
    if (offset == -1) {
      throw StateError('Marker "$marker" not found in test source.');
    }
    final testFile = newFile(testFilePath, code);
    final analysisContext = contextFor2(testFile);
    analysisContext.changeFile(testFile.path);
    await analysisContext.applyPendingFileChanges();
    final unitResult =
        await analysisContext.currentSession.getResolvedUnit(testFile.path)
            as ResolvedUnitResult;
    final libraryResult = await unitResult.session.getResolvedLibraryByElement(
      unitResult.libraryElement,
    ) as ResolvedLibraryResult;

    final context = CorrectionProducerContext.createResolved(
      libraryResult: libraryResult,
      unitResult: unitResult,
      selectionOffset: offset,
      selectionLength: 0,
    );

    final producer = createProducer(context: context);
    final builder = ChangeBuilder(session: unitResult.session);
    await producer.compute(builder);

    final edits = builder.sourceChange.edits;
    if (edits.isEmpty) return code;
    return SourceEdit.applySequence(code, edits.first.edits);
  }
}
