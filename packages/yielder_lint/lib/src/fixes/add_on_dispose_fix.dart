import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import '../yielder_utils.dart';

/// Quick fix for `yielder_undisposed_resource` that inserts
/// `yield onDispose(<variable>.<disposeMethod>);` right after the variable
/// declaration statement.
class AddOnDisposeFix extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'yielder.fix.addOnDispose',
    DartFixKindPriority.standard,
    "Add 'yield onDispose({0}.{1});'",
  );

  String _variableName = '';
  String _disposeMethod = 'dispose';

  AddOnDisposeFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  List<String> get fixArguments => [_variableName, _disposeMethod];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final variable = node.thisOrAncestorOfType<VariableDeclaration>();
    if (variable == null) return;

    final statement = variable.thisOrAncestorOfType<VariableDeclarationStatement>();
    if (statement == null) return;

    final element = variable.declaredFragment?.element;
    final info = classifyDisposableType(element?.type);
    if (info == null) return;

    _variableName = variable.name.lexeme;
    _disposeMethod = info.disposeMethod;

    final indent = utils.getLinePrefix(statement.offset);
    final eol = utils.endOfLine;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleInsertion(
        statement.end,
        '$eol${indent}yield onDispose($_variableName.$_disposeMethod);',
      );
    });
  }
}
