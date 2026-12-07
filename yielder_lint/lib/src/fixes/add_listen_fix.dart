import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

/// Quick fix for `yielder_unlistened_in_build` that inserts
/// `yield listen(<var>);` right after the variable declaration.
class AddListenFix extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'yielder.fix.addListen',
    DartFixKindPriority.standard,
    "Add 'yield listen({0});'",
  );

  String _varName = '';

  AddListenFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  List<String> get fixArguments => [_varName];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final variable = node.thisOrAncestorOfType<VariableDeclaration>();
    if (variable == null) return;

    final statement =
        variable.thisOrAncestorOfType<VariableDeclarationStatement>();
    if (statement == null) return;

    _varName = variable.name.lexeme;
    final indent = utils.getLinePrefix(statement.offset);
    final eol = utils.endOfLine;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleInsertion(
        statement.end,
        '$eol${indent}yield listen($_varName);',
      );
    });
  }
}
