import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports `YieldWidget.setup()` / `YieldBuilder(setup: ...)` generators that
/// omit `yield* build(...)` or yield `build(...)` more than once.
class MissingOrDuplicateBuildRule extends MultiAnalysisRule {
  static const LintCode missingBuildCode = LintCode(
    'yielder_missing_build',
    'YieldWidget.setup() must yield a build(...) closure.',
    correctionMessage: "Add 'yield* build((context, props) => ...);'.",
  );

  static const LintCode duplicateBuildCode = LintCode(
    'yielder_duplicate_build',
    'YieldWidget.setup() must not yield build(...) more than once.',
    correctionMessage: 'Remove the duplicate yield* build(...) statement.',
  );

  MissingOrDuplicateBuildRule()
      : super(
          name: 'yielder_missing_or_duplicate_build',
          description:
              'Ensure YieldWidget.setup() yields build(...) exactly once.',
        );

  @override
  List<LintCode> get diagnosticCodes => [missingBuildCode, duplicateBuildCode];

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

  final MissingOrDuplicateBuildRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    _checkBody(node.body, reportTarget: node.name);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node)) return;
    _checkBody(node.body, reportNode: node);
  }

  void _checkBody(
    FunctionBody body, {
    dynamic reportTarget,
    AstNode? reportNode,
  }) {
    if (body is! BlockFunctionBody) return;

    final collector = _BuildYieldCollector();
    body.block.accept(collector);

    if (collector.buildYields.isEmpty && !collector.hasOtherYieldStar) {
      if (reportTarget != null) {
        rule.reportAtToken(
          reportTarget,
          diagnosticCode: MissingOrDuplicateBuildRule.missingBuildCode,
        );
      } else if (reportNode != null) {
        rule.reportAtNode(
          reportNode,
          diagnosticCode: MissingOrDuplicateBuildRule.missingBuildCode,
        );
      }
      return;
    }

    if (collector.buildYields.length > 1) {
      for (final duplicate in collector.buildYields.skip(1)) {
        rule.reportAtNode(
          duplicate,
          diagnosticCode: MissingOrDuplicateBuildRule.duplicateBuildCode,
        );
      }
    }
  }
}

class _BuildYieldCollector extends RecursiveAstVisitor<void> {
  final List<YieldStatement> buildYields = [];
  bool hasOtherYieldStar = false;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Ignore nested generators.
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldBuildStatement(node)) {
      buildYields.add(node);
    } else if (node.star != null && !isYieldProvideStatement(node)) {
      // Delegating to a custom `yield*` helper might yield `build(...)`.
      hasOtherYieldStar = true;
    }
    super.visitYieldStatement(node);
  }
}
