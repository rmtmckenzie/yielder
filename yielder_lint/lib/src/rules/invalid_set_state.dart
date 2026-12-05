import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports calling `setState()` in invalid synchronous lifecycle positions:
/// - directly inside `yield* build(...)` / `yield* render(...)` (throws during build)
/// - directly inside `yield onDispose(...)` (no-op / dead code on unmount)
/// - directly at the top level of `setup()` (redundant before first build)
class InvalidSetStateRule extends MultiAnalysisRule {
  static const LintCode inBuildCode = LintCode(
    'yielder_set_state_in_build',
    'Avoid calling setState() synchronously inside build() or render(); '
        'markNeedsBuild() is ignored while building so state mutates without '
        'scheduling a rebuild.',
    correctionMessage:
        'Call setState() from event handlers, listeners, or async callbacks '
        'instead.',
  );

  static const LintCode inOnDisposeCode = LintCode(
    'yielder_set_state_in_on_dispose',
    'Avoid calling setState() inside onDispose().',
    correctionMessage:
        'The element is already unmounting during onDispose(), so calling its '
        'own setState() is a no-op.',
  );

  static const LintCode inSetupCode = LintCode(
    'yielder_set_state_in_setup',
    'Avoid calling setState() synchronously inside setup().',
    correctionMessage:
        'Mutate local state directly during setup(); build() has not run yet.',
  );

  InvalidSetStateRule()
      : super(
          name: 'yielder_invalid_set_state',
          description:
              'Avoid calling setState() synchronously in setup(), build(), '
              'render(), or onDispose().',
        );

  @override
  List<LintCode> get diagnosticCodes => [
        inBuildCode,
        inOnDisposeCode,
        inSetupCode,
      ];

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    final visitor = _Visitor(this);
    registry.addMethodDeclaration(this, visitor);
    registry.addFunctionExpression(this, visitor);
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final InvalidSetStateRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    final setStateElement = _secondParamElement(node.parameters);
    if (setStateElement == null) return;
    _checkBody(node.body, setStateElement);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node)) return;
    final setStateElement = _secondParamElement(node.parameters);
    if (setStateElement == null) return;
    _checkBody(node.body, setStateElement);
  }

  Element? _secondParamElement(FormalParameterList? params) {
    if (params == null || params.parameters.length < 2) return null;
    return params.parameters[1].declaredFragment?.element;
  }

  void _checkBody(FunctionBody body, Element setStateElement) {
    if (body is! BlockFunctionBody) return;
    body.block.accept(_SetupSetStateVisitor(rule, setStateElement));
  }
}

class _SetupSetStateVisitor extends RecursiveAstVisitor<void> {
  _SetupSetStateVisitor(this.rule, this.setStateElement);

  final InvalidSetStateRule rule;
  final Element setStateElement;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Closures (e.g. Timer.periodic, stream.listen, future.then) execute
    // asynchronously after setup(), so calling setState() inside them is valid.
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (_invokesSetState(node.function)) {
      rule.reportAtNode(node, diagnosticCode: InvalidSetStateRule.inSetupCode);
    }
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null && node.methodName.element == setStateElement) {
      rule.reportAtNode(node, diagnosticCode: InvalidSetStateRule.inSetupCode);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldBuildStatement(node)) {
      final expr = node.expression;
      if (expr is MethodInvocation &&
          expr.argumentList.arguments.isNotEmpty) {
        final arg = expr.argumentList.arguments.first.argumentExpression;
        if (arg is FunctionExpression) {
          arg.body.accept(
            _DirectSetStateCallVisitor(
              rule,
              setStateElement,
              InvalidSetStateRule.inBuildCode,
            ),
          );
        }
      }
      return;
    }

    if (isYieldOnDisposeStatement(node)) {
      final expr = node.expression;
      if (expr is MethodInvocation &&
          expr.argumentList.arguments.isNotEmpty) {
        final arg = expr.argumentList.arguments.first.argumentExpression;
        if (arg is FunctionExpression) {
          arg.body.accept(
            _DirectSetStateCallVisitor(
              rule,
              setStateElement,
              InvalidSetStateRule.inOnDisposeCode,
            ),
          );
        } else if (arg is SimpleIdentifier && arg.element == setStateElement) {
          rule.reportAtNode(
            arg,
            diagnosticCode: InvalidSetStateRule.inOnDisposeCode,
          );
        }
      }
      return;
    }

    super.visitYieldStatement(node);
  }

  bool _invokesSetState(Expression function) {
    return function is SimpleIdentifier && function.element == setStateElement;
  }
}

class _DirectSetStateCallVisitor extends RecursiveAstVisitor<void> {
  _DirectSetStateCallVisitor(this.rule, this.setStateElement, this.code);

  final InvalidSetStateRule rule;
  final Element setStateElement;
  final LintCode code;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not flag setState() inside nested event callbacks (e.g. onTap: () => setState(...)).
  }

  @override
  void visitFunctionExpressionInvocation(FunctionExpressionInvocation node) {
    if (node.function is SimpleIdentifier &&
        (node.function as SimpleIdentifier).element == setStateElement) {
      rule.reportAtNode(node, diagnosticCode: code);
    }
    super.visitFunctionExpressionInvocation(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null && node.methodName.element == setStateElement) {
      rule.reportAtNode(node, diagnosticCode: code);
    }
    super.visitMethodInvocation(node);
  }
}
