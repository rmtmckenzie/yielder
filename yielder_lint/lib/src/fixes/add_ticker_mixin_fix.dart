import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

/// Quick fix for `yielder_missing_ticker_mixin` that adds
/// `with YieldTickerMixin<ClassName>` to the enclosing `YieldWidget` class.
class AddTickerMixinFix extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'yielder.fix.addTickerMixin',
    DartFixKindPriority.standard,
    "Add 'with YieldTickerMixin<{0}>'",
  );

  String _className = '';

  AddTickerMixinFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _fixKind;

  @override
  List<String> get fixArguments => [_className];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
    if (classDecl == null) return;

    final className = classDecl.namePart.typeName.lexeme;
    _className = className;

    final withClause = classDecl.withClause;
    final extendsClause = classDecl.extendsClause;

    if (withClause != null) {
      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleInsertion(
          withClause.end,
          ', YieldTickerMixin<$className>',
        );
      });
    } else if (extendsClause != null) {
      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleInsertion(
          extendsClause.end,
          ' with YieldTickerMixin<$className>',
        );
      });
    }
  }
}
