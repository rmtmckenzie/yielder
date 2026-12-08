import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

import '../yielder_utils.dart';

/// Refactoring assist that converts a plain local variable inside
/// `YieldWidget.setup()` or `YieldBuilder.setup()` into a `YieldValue<T>` with
/// `yield onDispose(<var>.dispose);` and `yield listen(<var>);`, rewriting
/// references to `<var>.value`.
class ConvertLocalToYieldValueAssist extends ResolvedCorrectionProducer {
  static const _assistKind = AssistKind(
    'yielder.assist.convertLocalToYieldValue',
    30,
    'Convert to YieldValue',
  );

  ConvertLocalToYieldValueAssist({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => _assistKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final statement =
        node.thisOrAncestorOfType<VariableDeclarationStatement>();
    if (statement == null) return;
    if (statement.variables.variables.length != 1) return;

    final variable = statement.variables.variables.first;
    final initializer = variable.initializer;
    if (initializer == null) return;

    // Must live directly inside YieldWidget.setup() or YieldBuilder.setup().
    final setupBody = _enclosingWidgetSetupBody(statement);
    if (setupBody == null) return;

    final element = variable.declaredFragment?.element;
    if (element is! LocalVariableElement) return;

    // Skip variables that are already Listenables (e.g. YieldValue, controllers).
    final varType = element.type;
    if (varType is InterfaceType &&
        hasSupertype(varType.element, 'Listenable', uriPredicate: isFlutterUri)) {
      return;
    }

    final varName = variable.name.lexeme;
    final explicitType = statement.variables.type?.toSource();
    final typeArg = explicitType == null ? '' : '<$explicitType>';
    final initSource = utils.getNodeText(initializer);
    final indent = utils.getLinePrefix(statement.offset);
    final eol = utils.endOfLine;

    final refCollector = _LocalRefCollector(element);
    setupBody.accept(refCollector);

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(statement.offset, statement.length),
        "final $varName = YieldValue$typeArg($initSource, debugLabel: '$varName');$eol"
        '${indent}yield onDispose($varName.dispose);$eol'
        '${indent}yield listen($varName);',
      );
      for (final r in refCollector.replacements) {
        builder.addSimpleReplacement(
          SourceRange(r.offset, r.length),
          r.text,
        );
      }
    });
  }

  FunctionBody? _enclosingWidgetSetupBody(AstNode start) {
    AstNode? current = start.parent;
    while (current != null) {
      if (current is MethodDeclaration) {
        return classifySetupMethod(current) == SetupKind.yieldWidget
            ? current.body
            : null;
      }
      if (current is FunctionExpression) {
        if (isYieldBuilderSetup(current)) return current.body;
        // Stop if we're inside a nested closure like build(...) instead of
        // top-level setup().
        return null;
      }
      current = current.parent;
    }
    return null;
  }
}

class _LocalRefCollector extends RecursiveAstVisitor<void> {
  _LocalRefCollector(this.target);

  final LocalVariableElement target;
  final List<({int offset, int length, String text})> replacements = [];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    final resolved = node.element ??
        (parent is CompoundAssignmentExpression
            ? (parent.writeElement ?? parent.readElement)
            : null);
    if (resolved != target) return;

    if (parent is Label) return;

    final name = node.name;
    if (parent is InterpolationExpression && parent.leftBracket.lexeme == r'$') {
      replacements.add((
        offset: parent.offset,
        length: parent.length,
        text: '\${$name.value}',
      ));
    } else {
      replacements.add((
        offset: node.offset,
        length: node.length,
        text: '$name.value',
      ));
    }
  }
}
