import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

import '../yielder_utils.dart';

/// Refactoring assist that upgrades a plain mutable field on a `YieldState`
/// subclass (e.g. `int count = 0;`) into an owned reactive `YieldValue`
/// (`late final count = own(YieldValue<int>(0, debugLabel: 'count'));`) and
/// updates in-class references to `<field>.value`.
class ConvertFieldToOwnedYieldValueAssist extends ResolvedCorrectionProducer {
  static const _assistKind = AssistKind(
    'yielder.assist.convertFieldToOwnedYieldValue',
    30,
    'Convert field to owned YieldValue',
  );

  ConvertFieldToOwnedYieldValueAssist({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => _assistKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final fieldDecl = node.thisOrAncestorOfType<FieldDeclaration>();
    if (fieldDecl == null || fieldDecl.isStatic) return;
    if (fieldDecl.fields.variables.length != 1) return;

    final classDecl = fieldDecl.thisOrAncestorOfType<ClassDeclaration>();
    if (classDecl == null) return;
    final classElement = classDecl.declaredFragment?.element;
    if (classElement == null ||
        !hasSupertype(classElement, 'YieldState', uriPredicate: isYielderUri)) {
      return;
    }

    final variable = fieldDecl.fields.variables.first;
    final initializer = variable.initializer;
    if (initializer == null) return;

    final fieldElement = variable.declaredFragment?.element;
    if (fieldElement is! FieldElement) return;

    // Skip fields that are already Listenables (those use WrapFieldInOwnAssist).
    final fieldType = fieldElement.type;
    if (fieldType is InterfaceType &&
        hasSupertype(fieldType.element, 'Listenable', uriPredicate: isFlutterUri)) {
      return;
    }

    final fieldName = variable.name.lexeme;
    final explicitType = fieldDecl.fields.type?.toSource();
    final typeArg = explicitType == null ? '' : '<$explicitType>';
    final initSource = utils.getNodeText(initializer);

    final refCollector = _FieldRefCollector(fieldElement);
    classDecl.body.accept(refCollector);

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(fieldDecl.offset, fieldDecl.length),
        "late final $fieldName = own(YieldValue$typeArg($initSource, debugLabel: '$fieldName'));",
      );
      for (final r in refCollector.replacements) {
        builder.addSimpleReplacement(
          SourceRange(r.offset, r.length),
          r.text,
        );
      }
    });
  }
}

class _FieldRefCollector extends RecursiveAstVisitor<void> {
  _FieldRefCollector(this.fieldElement);

  final FieldElement fieldElement;
  final List<({int offset, int length, String text})> replacements = [];

  bool _matches(Element? element) {
    if (element == fieldElement) return true;
    if (element is PropertyAccessorElement && element.variable == fieldElement) {
      return true;
    }
    return false;
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    final resolved = node.element ??
        (parent is CompoundAssignmentExpression
            ? (parent.writeElement ?? parent.readElement)
            : null);
    if (!_matches(resolved)) return;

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
