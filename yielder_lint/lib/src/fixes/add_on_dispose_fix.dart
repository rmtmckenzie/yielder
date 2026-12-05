import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';

import '../yielder_utils.dart';

/// Quick fix for `yielder_undisposed_resource` that inserts the appropriate
/// lifecycle directive right after the variable declaration statement:
/// - converts `yield provideValue(<var>)` → `yield provide(<var>)` or inserts
///   `yield provide(<var>);` for `YieldState`
/// - `yield onDispose(() { if (<var>.mounted) <var>.remove(); <var>.dispose(); });`
///   for `OverlayEntry`
/// - `yield onDispose(() => <var>?.<disposeMethod>());` for nullable variables
/// - `yield onDispose(<var>.<disposeMethod>);` for all other disposables
class AddOnDisposeFix extends ResolvedCorrectionProducer {
  static const _disposeKind = FixKind(
    'yielder.fix.addOnDispose',
    DartFixKindPriority.standard,
    "Add '{0}'",
  );

  String _insertedStatement = '';

  AddOnDisposeFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _disposeKind;

  @override
  List<String> get fixArguments => [_insertedStatement];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final variable = node.thisOrAncestorOfType<VariableDeclaration>();
    if (variable == null) return;

    final statement =
        variable.thisOrAncestorOfType<VariableDeclarationStatement>();
    if (statement == null) return;

    final element = variable.declaredFragment?.element;
    final type = element?.type;
    final info = classifyDisposableType(type);
    if (info == null) return;

    final name = variable.name.lexeme;
    final isNullable = type?.nullabilitySuffix == NullabilitySuffix.question;

    if (info.isYieldState && !isNullable && element != null) {
      final existingProvideValue = _findProvideValueFor(statement, element);
      if (existingProvideValue != null) {
        _insertedStatement = 'yield provide($name);';
        await builder.addDartFileEdit(file, (builder) {
          builder.addSimpleReplacement(
            range.node(existingProvideValue.methodName),
            'provide',
          );
        });
        return;
      }
      _insertedStatement = 'yield provide($name);';
    } else if (info.isOverlayEntry) {
      _insertedStatement = isNullable
          ? 'yield onDispose(() { if ($name?.mounted ?? false) $name?.remove(); $name?.dispose(); });'
          : 'yield onDispose(() { if ($name.mounted) $name.remove(); $name.dispose(); });';
    } else if (isNullable) {
      _insertedStatement =
          'yield onDispose(() => $name?.${info.disposeMethod}());';
    } else {
      _insertedStatement = 'yield onDispose($name.${info.disposeMethod});';
    }

    final indent = utils.getLinePrefix(statement.offset);
    final eol = utils.endOfLine;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleInsertion(
        statement.end,
        '$eol$indent$_insertedStatement',
      );
    });
  }

  MethodInvocation? _findProvideValueFor(
    VariableDeclarationStatement statement,
    Element targetElement,
  ) {
    final block = statement.thisOrAncestorOfType<Block>();
    if (block == null) return null;
    final finder = _ProvideValueFinder(targetElement);
    block.accept(finder);
    return finder.match;
  }
}

class _ProvideValueFinder extends RecursiveAstVisitor<void> {
  _ProvideValueFinder(this.targetElement);

  final Element targetElement;
  MethodInvocation? match;

  @override
  void visitFunctionExpression(FunctionExpression node) {}

  @override
  void visitYieldStatement(YieldStatement node) {
    if (match != null || node.star != null) return;
    final expr = node.expression;
    if (expr is MethodInvocation &&
        isYielderDirective(expr.methodName.element, 'provideValue') &&
        expr.argumentList.arguments.isNotEmpty) {
      final firstArg = expr.argumentList.arguments.first.argumentExpression;
      if (firstArg is SimpleIdentifier && firstArg.element == targetElement) {
        match = expr;
      }
    }
    super.visitYieldStatement(node);
  }
}
