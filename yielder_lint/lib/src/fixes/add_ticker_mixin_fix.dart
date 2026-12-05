import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';

import '../yielder_utils.dart';

/// Quick fix for `yielder_missing_ticker_mixin` that either:
/// - rewrites `YieldBuilder(` → `YieldBuilder.ticker(`, or
/// - adds `with YieldTickerMixin<W>` (using the exact `W` type argument from
///   the class's `YieldWidget<W>` supertype) to the enclosing class declaration.
class AddTickerMixinFix extends ResolvedCorrectionProducer {
  static const _mixinFixKind = FixKind(
    'yielder.fix.addTickerMixin',
    DartFixKindPriority.standard,
    "Add 'with YieldTickerMixin<{0}>'",
  );

  static const _builderFixKind = FixKind(
    'yielder.fix.useYieldBuilderTicker',
    DartFixKindPriority.standard,
    "Switch to 'YieldBuilder.ticker'",
  );

  bool _isYieldBuilder = false;
  String _widgetTypeArg = '';

  AddTickerMixinFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _isYieldBuilder ? _builderFixKind : _mixinFixKind;

  @override
  List<String>? get fixArguments => _isYieldBuilder ? null : [_widgetTypeArg];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    // Check if we're inside a plain YieldBuilder(setup: ...).
    AstNode? current = node;
    while (current != null) {
      if (current is FunctionExpression &&
          isNonTickerYieldBuilderSetup(current)) {
        final creation =
            current.parent!.parent!.parent as InstanceCreationExpression;
        _isYieldBuilder = true;
        await builder.addDartFileEdit(file, (builder) {
          builder.addSimpleInsertion(
            creation.constructorName.type.end,
            '.ticker',
          );
        });
        return;
      }
      current = current.parent;
    }

    final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
    final classElement = classDecl?.declaredFragment?.element;
    if (classDecl == null || classElement == null) return;

    _widgetTypeArg = _resolveYieldWidgetTypeArg(classElement) ??
        classDecl.namePart.typeName.lexeme;

    final withClause = classDecl.withClause;
    final extendsClause = classDecl.extendsClause;

    if (withClause != null) {
      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleInsertion(
          withClause.end,
          ', YieldTickerMixin<$_widgetTypeArg>',
        );
      });
    } else if (extendsClause != null) {
      await builder.addDartFileEdit(file, (builder) {
        builder.addSimpleInsertion(
          extendsClause.end,
          ' with YieldTickerMixin<$_widgetTypeArg>',
        );
      });
    }
  }

  String? _resolveYieldWidgetTypeArg(dynamic classElement) {
    for (final InterfaceType supertype in classElement.allSupertypes) {
      final elem = supertype.element;
      if (elem.name == 'YieldWidget' &&
          isYielderUri(elem.library.uri) &&
          supertype.typeArguments.isNotEmpty) {
        return supertype.typeArguments.first.getDisplayString();
      }
    }
    return null;
  }
}
