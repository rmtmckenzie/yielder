import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analysis_server_plugin/edit/dart/dart_fix_kind_priority.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';
import 'package:analyzer_plugin/utilities/fixes/fixes.dart';
import 'package:analyzer_plugin/utilities/range_factory.dart';

import '../yielder_utils.dart';

/// Quick fix for `yielder_prefer_widget_param` that rewrites implicit or
/// explicit `this` widget member accesses inside `build(...)` or `setup()`
/// closures to use the `widget` parameter or `widgetOf(context)` (wrapping
/// `$field` as `${widget.field}` and renaming a wildcard `_` parameter to
/// `widget` when needed).
class UseWidgetParamFix extends ResolvedCorrectionProducer {
  static const _fixKind = FixKind(
    'yielder.fix.useWidgetParam',
    DartFixKindPriority.standard,
    "Replace with '{0}.{1}'",
  );

  String _targetName = 'widget';
  String _memberName = '';

  UseWidgetParamFix({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  FixKind get fixKind => _fixKind;

  @override
  List<String> get fixArguments => [_targetName, _memberName];

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final buildFn = _findEnclosingBuildClosure(node);
    Token? wildcardTokenToRename;
    if (buildFn != null) {
      final params = buildFn.parameters?.parameters;
      if (params == null || params.length < 2) return;
      final widgetParam = params[1];
      final paramNameToken = widgetParam.name;
      if (paramNameToken != null && paramNameToken.lexeme == '_') {
        wildcardTokenToRename = paramNameToken;
        _targetName = 'widget';
      } else {
        _targetName = paramNameToken?.lexeme ?? 'widget';
      }
    } else {
      final setupInfo = _findSetupClosureReplacement(node);
      if (setupInfo == null) return;
      _targetName = setupInfo.$1;
      wildcardTokenToRename = setupInfo.$2;
    }

    final target = node;
    if (target is PropertyAccess && target.target is ThisExpression) {
      final thisExpr = target.target!;
      _memberName = target.propertyName.name;
      await builder.addDartFileEdit(file, (builder) {
        if (wildcardTokenToRename != null) {
          builder.addSimpleReplacement(
            range.token(wildcardTokenToRename),
            _targetName,
          );
        }
        builder.addSimpleReplacement(range.node(thisExpr), _targetName);
      });
      return;
    }

    if (target is MethodInvocation && target.target is ThisExpression) {
      final thisExpr = target.target!;
      _memberName = target.methodName.name;
      await builder.addDartFileEdit(file, (builder) {
        if (wildcardTokenToRename != null) {
          builder.addSimpleReplacement(
            range.token(wildcardTokenToRename),
            _targetName,
          );
        }
        builder.addSimpleReplacement(range.node(thisExpr), _targetName);
      });
      return;
    }

    if (target is SimpleIdentifier) {
      _memberName = target.name;
      final parent = target.parent;
      final isUnbracedInterpolation = parent is InterpolationExpression &&
          parent.leftBracket.lexeme == r'$';

      await builder.addDartFileEdit(file, (builder) {
        if (wildcardTokenToRename != null) {
          builder.addSimpleReplacement(
            range.token(wildcardTokenToRename),
            _targetName,
          );
        }
        if (isUnbracedInterpolation) {
          builder.addSimpleReplacement(
            range.node(parent),
            '\${$_targetName.$_memberName}',
          );
        } else {
          builder.addSimpleInsertion(target.offset, '$_targetName.');
        }
      });
    }
  }

  (String, Token?)? _findSetupClosureReplacement(AstNode start) {
    final setupMethod = start.thisOrAncestorOfType<MethodDeclaration>();
    if (setupMethod == null ||
        classifySetupMethod(setupMethod) != SetupKind.yieldWidget) {
      return null;
    }

    AstNode? current = start;
    while (current != null && current != setupMethod) {
      if (current is FunctionExpression) {
        final parent = current.parent;
        if (parent is ArgumentList && parent.parent is MethodInvocation) {
          final inv = parent.parent as MethodInvocation;
          final element = inv.methodName.element;
          if (isYielderDirective(element, 'onDisposeWidget') ||
              (isYielderDirective(element, 'effect') &&
                  parent.arguments.length >= 2 &&
                  parent.arguments[1].argumentExpression == current)) {
            final params = current.parameters?.parameters;
            if (params != null && params.isNotEmpty) {
              final tok = params.first.name;
              if (tok != null && tok.lexeme == '_') {
                return ('widget', tok);
              }
              return (tok?.lexeme ?? 'widget', null);
            }
          }
          if (isYielderDirective(element, 'onUpdate')) {
            final params = current.parameters?.parameters;
            if (params != null && params.length >= 2) {
              final tok = params[1].name;
              if (tok != null && tok.lexeme == '_') {
                return ('newWidget', tok);
              }
              return (tok?.lexeme ?? 'newWidget', null);
            }
          }
        }
      }
      current = current.parent;
    }

    final setupParams = setupMethod.parameters?.parameters;
    final ctxName = (setupParams != null && setupParams.isNotEmpty)
        ? (setupParams.first.name?.lexeme ?? 'context')
        : 'context';
    return ('widgetOf($ctxName)', null);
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
