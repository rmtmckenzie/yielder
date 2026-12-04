import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';

import '../yielder_utils.dart';

/// Quick fix for `yielder_prefer_props_in_build` that rewrites implicit or
/// explicit `this` widget member accesses inside `build(...)` to use the
/// `props` parameter (including wrapping `$field` as `${props.field}` and
/// renaming a wildcard `_` parameter to `props` when needed).
class UsePropsInBuildFix extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'yielder.fix.usePropsInBuild',
    DartFixKindPriority.standard,
    "Replace with '{0}.{1}'",
  );

  String _propsName = 'props';
  String _memberName = '';

  UsePropsInBuildFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.acrossSingleFile;

  @override
  FixKind get fixKind => _fixKind;

  @override
  List<String> get fixArguments => [_propsName, _memberName];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final buildFn = _findEnclosingBuildClosure(node);
    if (buildFn == null) return;

    final params = buildFn.parameters?.parameters;
    if (params == null || params.length < 2) return;
    final propsParam = params[1];
    final paramNameToken = propsParam.name;
    final renameWildcard =
        paramNameToken != null && paramNameToken.lexeme == '_';
    _propsName = renameWildcard ? 'props' : (paramNameToken?.lexeme ?? 'props');

    final target = node;
    if (target is PropertyAccess && target.target is ThisExpression) {
      final thisExpr = target.target!;
      _memberName = target.propertyName.name;
      await builder.addDartFileEdit(file, (builder) {
        if (renameWildcard) {
          builder.addSimpleReplacement(range.token(paramNameToken), _propsName);
        }
        builder.addSimpleReplacement(range.node(thisExpr), _propsName);
      });
      return;
    }

    if (target is MethodInvocation && target.target is ThisExpression) {
      final thisExpr = target.target!;
      _memberName = target.methodName.name;
      await builder.addDartFileEdit(file, (builder) {
        if (renameWildcard) {
          builder.addSimpleReplacement(range.token(paramNameToken), _propsName);
        }
        builder.addSimpleReplacement(range.node(thisExpr), _propsName);
      });
      return;
    }

    if (target is SimpleIdentifier) {
      _memberName = target.name;
      final parent = target.parent;
      final isUnbracedInterpolation = parent is InterpolationExpression &&
          parent.leftBracket.lexeme == r'$';

      await builder.addDartFileEdit(file, (builder) {
        if (renameWildcard) {
          builder.addSimpleReplacement(range.token(paramNameToken), _propsName);
        }
        if (isUnbracedInterpolation) {
          builder.addSimpleReplacement(
            range.node(parent),
            '\${$_propsName.$_memberName}',
          );
        } else {
          builder.addSimpleInsertion(target.offset, '$_propsName.');
        }
      });
    }
  }

  FunctionExpression? _findEnclosingBuildClosure(AstNode start) {
    AstNode? current = start;
    while (current != null) {
      if (current is YieldStatement && isYieldBuildStatement(current)) {
        final expr = current.expression;
        if (expr is MethodInvocation &&
            expr.argumentList.arguments.isNotEmpty) {
          final arg = expr.argumentList.arguments.first.argumentExpression;
          if (arg is FunctionExpression) return arg;
        }
      }
      current = current.parent;
    }
    return null;
  }
}
