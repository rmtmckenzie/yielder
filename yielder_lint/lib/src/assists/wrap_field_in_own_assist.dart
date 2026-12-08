import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

import '../yielder_utils.dart';

/// Refactoring assist that wraps a `ChangeNotifier` field (such as a
/// `YieldValue`, `AsyncSlot`, `AsyncPool`, or controller) on a `YieldState`
/// subclass in `late final <name> = own(<initializer>);`.
class WrapFieldInOwnAssist extends ResolvedCorrectionProducer {
  static const _assistKind = AssistKind(
    'yielder.assist.wrapFieldInOwn',
    30,
    'Wrap field in own(...)',
  );

  WrapFieldInOwnAssist({required super.context});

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

    // Don't offer if already wrapped in `own(...)` or `ownWith(...)`.
    if (initializer is MethodInvocation) {
      final el = initializer.methodName.element;
      if (isYielderDirective(el, 'own') || isYielderDirective(el, 'ownWith')) {
        return;
      }
    }

    final initType = initializer.staticType;
    if (initType is! InterfaceType ||
        !hasSupertype(
          initType.element,
          'ChangeNotifier',
          uriPredicate: isFlutterUri,
        )) {
      return;
    }

    final fieldName = variable.name.lexeme;
    final initSource = utils.getNodeText(initializer);

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(fieldDecl.offset, fieldDecl.length),
        'late final $fieldName = own($initSource);',
      );
    });
  }
}
