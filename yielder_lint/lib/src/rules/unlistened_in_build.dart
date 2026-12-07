import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports local `YieldValue` or `Computed` variables declared in
/// `YieldWidget.setup()` / `YieldBuilder.setup()` whose `.value` is read
/// directly during `yield* build(...)` / `yield* render(...)` without being
/// subscribed via `yield listen(...)`.
class UnlistenedInBuildRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_unlistened_in_build',
    "'{0}' is read in build() without yielding listen({0}).",
    correctionMessage:
        'Add `yield listen({0});` in setup() so this widget rebuilds when '
        "'{0}' changes.",
  );

  UnlistenedInBuildRule()
      : super(
          name: 'yielder_unlistened_in_build',
          description:
              'Warn when a YieldValue or Computed is read in build() without '
              'yield listen(...).',
        );

  @override
  LintCode get diagnosticCode => code;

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

  final UnlistenedInBuildRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    _checkBody(node.body);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node)) return;
    _checkBody(node.body);
  }

  void _checkBody(FunctionBody body) {
    if (body is! BlockFunctionBody) return;
    final collector = _SetupReactiveCollector();
    body.block.accept(collector);

    if (collector.candidates.isEmpty || collector.buildCallbacks.isEmpty) return;

    final readInBuild = <Element>{};
    for (final cb in collector.buildCallbacks) {
      cb.body.accept(_BuildValueReadFinder(readInBuild));
    }

    for (final entry in collector.candidates.entries) {
      final element = entry.key;
      final decl = entry.value;
      if (readInBuild.contains(element) &&
          !collector.listenedOrProvided.contains(element)) {
        rule.reportAtToken(decl.name, arguments: [decl.name.lexeme]);
      }
    }
  }
}

bool _isReactiveValueType(DartType? type) {
  if (type is! InterfaceType) return false;
  final el = type.element;
  return hasSupertype(el, 'Computed', uriPredicate: isYielderUri) ||
      hasSupertype(el, 'YieldValue', uriPredicate: isYielderUri) ||
      hasSupertype(el, 'AsyncSlot', uriPredicate: isYielderUri);
}

class _SetupReactiveCollector extends RecursiveAstVisitor<void> {
  final Map<Element, VariableDeclaration> candidates = {};
  final Set<Element> listenedOrProvided = {};
  final List<FunctionExpression> buildCallbacks = [];

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Don't descend into nested closures while collecting top-level setup vars.
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final element = node.declaredFragment?.element;
    if (element != null && _isReactiveValueType(element.type)) {
      candidates[element] = node;
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldBuildStatement(node)) {
      final expr = node.expression as MethodInvocation;
      if (expr.argumentList.arguments.isNotEmpty) {
        final arg = expr.argumentList.arguments.first.argumentExpression;
        if (arg is FunctionExpression) {
          buildCallbacks.add(arg);
        }
      }
      return;
    }

    if (isYieldListenStatement(node) || isYieldProvideStatement(node)) {
      final expr = node.expression as MethodInvocation;
      if (expr.argumentList.arguments.isNotEmpty) {
        final firstArg = expr.argumentList.arguments.first.argumentExpression;
        if (firstArg is SimpleIdentifier && firstArg.element != null) {
          listenedOrProvided.add(firstArg.element!);
        }
      }
    }
    super.visitYieldStatement(node);
  }
}

class _BuildValueReadFinder extends RecursiveAstVisitor<void> {
  _BuildValueReadFinder(this.readElements);

  final Set<Element> readElements;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Ignore event-handler callbacks like `onPressed: () => topFive.value`.
  }

  @override
  void visitPrefixedIdentifier(PrefixedIdentifier node) {
    final name = node.identifier.name;
    if ((name == 'value' || name == 'state') && node.prefix.element != null) {
      readElements.add(node.prefix.element!);
    }
    super.visitPrefixedIdentifier(node);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    final name = node.propertyName.name;
    if (name == 'value' || name == 'state') {
      final target = node.target;
      if (target is SimpleIdentifier && target.element != null) {
        readElements.add(target.element!);
      }
    }
    super.visitPropertyAccess(node);
  }
}
