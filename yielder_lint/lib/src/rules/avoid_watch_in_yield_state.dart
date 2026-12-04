import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports `yield watch(...)` inside `YieldState.setup(BuildContext context)`,
/// where `yield listen(other, () => ...)` is almost always intended instead.
class AvoidWatchInYieldStateRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_avoid_watch_in_yield_state',
    'Avoid yielding watch() inside YieldState.setup().',
    correctionMessage:
        'Use yield listen(listenable, () => ...) to react to another '
        'Listenable without rebuilding the hosting YieldScope.',
  );

  AvoidWatchInYieldStateRule()
      : super(
          name: 'yielder_avoid_watch_in_yield_state',
          description:
              'Avoid watch() inside YieldState.setup(); prefer listen().',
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

  final AvoidWatchInYieldStateRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldState) return;
    final body = node.body;
    if (body is! BlockFunctionBody) return;
    body.block.accept(_WatchFinder(rule));
  }
}

class _WatchFinder extends RecursiveAstVisitor<void> {
  _WatchFinder(this.rule);

  final AvoidWatchInYieldStateRule rule;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Ignore nested closures.
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldWatchStatement(node)) {
      rule.reportAtNode(node);
    }
    super.visitYieldStatement(node);
  }
}
