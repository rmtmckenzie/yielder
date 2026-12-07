import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports `yield listen(...)` inside `YieldState.setup(...)`, where
/// `yield effect(other, () => ...)` is almost always intended instead.
class AvoidListenInYieldStateRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_avoid_listen_in_yield_state',
    'Avoid yielding listen() inside YieldState.setup().',
    correctionMessage:
        'Use yield effect(listenable, () => ...) to react to another '
        'Listenable without rebuilding the hosting YieldScope.',
  );

  AvoidListenInYieldStateRule()
      : super(
          name: 'yielder_avoid_listen_in_yield_state',
          description:
              'Avoid listen() inside YieldState.setup(); prefer effect().',
        );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addMethodDeclaration(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final AvoidListenInYieldStateRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldState) return;
    final body = node.body;
    if (body is! BlockFunctionBody) return;
    body.block.accept(_ListenFinder(rule));
  }
}

class _ListenFinder extends RecursiveAstVisitor<void> {
  _ListenFinder(this.rule);

  final AvoidListenInYieldStateRule rule;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Ignore nested closures.
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldListenStatement(node)) {
      rule.reportAtNode(node);
    }
    super.visitYieldStatement(node);
  }
}
