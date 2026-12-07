import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports `YieldWidget.setup()` / `YieldBuilder(setup: ...)` generators that
/// omit `yield* build(...)` / `yield* render(...)`, yield it more than once on
/// the same execution path, or yield it inside a loop.
class MissingOrDuplicateBuildRule extends MultiAnalysisRule {
  static const LintCode missingBuildCode = LintCode(
    'yielder_missing_build',
    'YieldWidget.setup() must yield a build(...) closure.',
    correctionMessage: "Add 'yield* build((context, widget) => ...);'.",
  );

  static const LintCode duplicateBuildCode = LintCode(
    'yielder_duplicate_build',
    'YieldWidget.setup() must not yield build(...) more than once.',
    correctionMessage:
        'Ensure yield* build(...) is reached at most once per setup().',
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

    // Report any build inside a loop.
    for (final inLoop in collector.buildsInLoops) {
      rule.reportAtNode(
        inLoop,
        diagnosticCode: MissingOrDuplicateBuildRule.duplicateBuildCode,
      );
    }

    // Report duplicates that can both execute on the same control-flow path
    // (i.e. not separated into mutually exclusive branches of an if/switch).
    final reported = <YieldStatement>{...collector.buildsInLoops};
    for (var i = 0; i < collector.buildYields.length; i++) {
      final first = collector.buildYields[i];
      for (var j = i + 1; j < collector.buildYields.length; j++) {
        final second = collector.buildYields[j];
        if (reported.contains(second)) continue;
        if (!_areMutuallyExclusive(first, second, body.block)) {
          reported.add(second);
          rule.reportAtNode(
            second,
            diagnosticCode: MissingOrDuplicateBuildRule.duplicateBuildCode,
          );
        }
      }
    }
  }

  bool _areMutuallyExclusive(
    YieldStatement a,
    YieldStatement b,
    Block rootBlock,
  ) {
    final ancestorsA = _ancestorsUpTo(a, rootBlock);
    final ancestorsB = _ancestorsUpTo(b, rootBlock);

    for (final node in ancestorsA) {
      if (!ancestorsB.contains(node)) continue;
      if (node is IfStatement) {
        final aInThen = _isDescendantOf(a, node.thenStatement);
        final bInThen = _isDescendantOf(b, node.thenStatement);
        final elseStmt = node.elseStatement;
        if (elseStmt != null) {
          final aInElse = _isDescendantOf(a, elseStmt);
          final bInElse = _isDescendantOf(b, elseStmt);
          if ((aInThen && bInElse) || (aInElse && bInThen)) {
            return true;
          }
        }
      } else if (node is SwitchStatement) {
        final memberA = _enclosingSwitchMember(a, node);
        final memberB = _enclosingSwitchMember(b, node);
        if (memberA != null && memberB != null && memberA != memberB) {
          return true;
        }
      }
    }

    // Also treat `a` as exclusive with `b` if `a` is inside a branch that
    // terminates with `return` (or `throw`) before `b` is reached.
    if (_branchTerminatesBefore(a, b, rootBlock)) {
      return true;
    }
    return false;
  }

  bool _branchTerminatesBefore(
    YieldStatement first,
    YieldStatement second,
    Block rootBlock,
  ) {
    AstNode? current = first.parent;
    while (current != null && current != rootBlock) {
      if (current is Block &&
          !_isDescendantOf(second, current) &&
          _blockEndsWithTerminator(current)) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  bool _blockEndsWithTerminator(Block block) {
    if (block.statements.isEmpty) return false;
    final last = block.statements.last;
    if (last is ReturnStatement) return true;
    if (last is ExpressionStatement && last.expression is ThrowExpression) {
      return true;
    }
    return false;
  }

  List<AstNode> _ancestorsUpTo(AstNode node, AstNode stop) {
    final result = <AstNode>[];
    AstNode? current = node.parent;
    while (current != null && current != stop) {
      result.add(current);
      current = current.parent;
    }
    return result;
  }

  bool _isDescendantOf(AstNode node, AstNode ancestor) {
    AstNode? current = node;
    while (current != null) {
      if (current == ancestor) return true;
      current = current.parent;
    }
    return false;
  }

  SwitchMember? _enclosingSwitchMember(AstNode node, SwitchStatement sw) {
    AstNode? current = node;
    while (current != null && current != sw) {
      if (current is SwitchMember && current.parent == sw) return current;
      current = current.parent;
    }
    return null;
  }
}

class _BuildYieldCollector extends RecursiveAstVisitor<void> {
  final List<YieldStatement> buildYields = [];
  final List<YieldStatement> buildsInLoops = [];
  bool hasOtherYieldStar = false;
  int _loopDepth = 0;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Ignore nested generators.
  }

  @override
  void visitForStatement(ForStatement node) {
    _loopDepth++;
    super.visitForStatement(node);
    _loopDepth--;
  }

  @override
  void visitWhileStatement(WhileStatement node) {
    _loopDepth++;
    super.visitWhileStatement(node);
    _loopDepth--;
  }

  @override
  void visitDoStatement(DoStatement node) {
    _loopDepth++;
    super.visitDoStatement(node);
    _loopDepth--;
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldBuildStatement(node)) {
      buildYields.add(node);
      if (_loopDepth > 0) {
        buildsInLoops.add(node);
      }
    } else if (node.star != null && !isYieldProvideStatement(node)) {
      hasOtherYieldStar = true;
    }
    super.visitYieldStatement(node);
  }
}
