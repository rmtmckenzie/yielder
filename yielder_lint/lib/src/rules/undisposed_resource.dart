import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports disposable resources (controllers, `AnimationController`s,
/// `ChangeNotifier`s, `StreamSubscription`s, `StreamController`s, `Timer`s,
/// `Ticker`s, `OverlayEntry`s) allocated inside `setup()` without a matching
/// `onDispose` (or `provide` for `YieldState`).
class UndisposedResourceRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_undisposed_resource',
    "The '{0}' '{1}' is created in setup() but never disposed.",
    correctionMessage: "Try adding 'yield onDispose({1}.{2});'.",
  );

  UndisposedResourceRule()
      : super(
          name: 'yielder_undisposed_resource',
          description:
              'Dispose controllers, notifiers, timers, and subscriptions '
              'allocated in yielder setup().',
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

  final UndisposedResourceRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) == null) return;
    _checkBody(node.body);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node)) return;
    _checkBody(node.body);
  }

  void _checkBody(FunctionBody body) {
    if (body is! BlockFunctionBody) return;

    final collector = _SetupResourceCollector();
    body.block.accept(collector);

    for (final entry in collector.allocated) {
      if (collector.disposedElements.contains(entry.element)) continue;
      if (entry.info.isYieldState &&
          collector.providedElements.contains(entry.element)) {
        continue;
      }
      rule.reportAtToken(
        entry.declaration.name,
        arguments: [
          entry.info.typeName,
          entry.declaration.name.lexeme,
          entry.info.disposeMethod,
        ],
      );
    }
  }
}

final class _AllocatedResource {
  const _AllocatedResource({
    required this.declaration,
    required this.element,
    required this.info,
  });

  final VariableDeclaration declaration;
  final Element element;
  final DisposableInfo info;
}

class _SetupResourceCollector extends RecursiveAstVisitor<void> {
  final List<_AllocatedResource> allocated = [];
  final Set<Element> disposedElements = {};
  final Set<Element> providedElements = {};

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not descend into nested closures (e.g. build(...) or event handlers);
    // resources allocated inside setup() are tracked at setup scope, while
    // references inside onDispose(() => ...) are inspected directly below.
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    final element = node.declaredFragment?.element;
    final initializer = node.initializer;
    if (element != null && isFreshResourceAllocation(initializer)) {
      final info = classifyDisposableType(element.type);
      if (info != null) {
        allocated.add(
          _AllocatedResource(
            declaration: node,
            element: element,
            info: info,
          ),
        );
      }
    }
    super.visitVariableDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final element = node.methodName.element;
    if (isYielderDirective(element, 'own') ||
        isYielderDirective(element, 'ownWith')) {
      final refCollector = _IdentifierElementCollector();
      node.argumentList.accept(refCollector);
      disposedElements.addAll(refCollector.elements);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldOnDisposeStatement(node) ||
        (node.star != null && !isYieldBuildStatement(node))) {
      // Variables referenced in `yield onDispose(...)` or a custom `yield*`
      // helper (excluding `yield* build(...)` / `yield* render(...)`) are
      // treated as disposed.
      final refCollector = _IdentifierElementCollector();
      node.expression.accept(refCollector);
      disposedElements.addAll(refCollector.elements);
    } else if (isYieldProvideStatement(node)) {
      // `yield provide(x)` automatically disposes `x` only if `x` is a
      // YieldState; non-YieldState disposables still need `onDispose`.
      final refCollector = _IdentifierElementCollector();
      node.expression.accept(refCollector);
      providedElements.addAll(refCollector.elements);
    }
    super.visitYieldStatement(node);
  }
}

class _IdentifierElementCollector extends RecursiveAstVisitor<void> {
  final Set<Element> elements = {};

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final element = node.element;
    if (element != null) {
      elements.add(element);
    }
    super.visitSimpleIdentifier(node);
  }
}
