import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports creating an `AnimationController` using `context` / `context.vsync` /
/// `vsyncOf(context)` inside a `YieldWidget` that does not mix in
/// `YieldTickerMixin`, or inside a plain `YieldBuilder(...)` instead of
/// `YieldBuilder.ticker(...)`.
class MissingTickerMixinRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_missing_ticker_mixin',
    "'{0}' creates an AnimationController using this widget's context but does "
        'not provide a TickerProvider.',
    correctionMessage:
        "Add 'with YieldTickerMixin<{0}>' or use 'YieldBuilder.ticker'.",
  );

  MissingTickerMixinRule()
      : super(
          name: 'yielder_missing_ticker_mixin',
          description:
              'Require YieldTickerMixin (or YieldBuilder.ticker) when creating '
              'AnimationControllers with the widget context.',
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

  final MissingTickerMixinRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    final enclosingClass = node.thisOrAncestorOfType<ClassDeclaration>();
    final classElement = enclosingClass?.declaredFragment?.element;
    if (enclosingClass == null || classElement == null) return;

    if (hasSupertype(
      classElement,
      'YieldTickerMixin',
      uriPredicate: isYielderUri,
    )) {
      return;
    }

    final contextParam =
        node.parameters?.parameters.firstOrNull?.declaredFragment?.element;
    final body = node.body;
    if (body is! BlockFunctionBody) return;

    final finder = _AnimationControllerFinder(contextParam);
    body.block.accept(finder);
    for (final creation in finder.creations) {
      rule.reportAtNode(
        creation,
        arguments: [classElement.name ?? 'YieldWidget'],
      );
    }
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isNonTickerYieldBuilderSetup(node)) return;
    final contextParam =
        node.parameters?.parameters.firstOrNull?.declaredFragment?.element;
    final body = node.body;
    if (body is! BlockFunctionBody) return;

    final finder = _AnimationControllerFinder(contextParam);
    body.block.accept(finder);
    for (final creation in finder.creations) {
      rule.reportAtNode(creation, arguments: ['YieldBuilder']);
    }
  }
}

class _AnimationControllerFinder extends RecursiveAstVisitor<void> {
  _AnimationControllerFinder(this.contextParam);

  final Element? contextParam;
  final List<InstanceCreationExpression> creations = [];

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.staticType;
    if (type is InterfaceType &&
        hasSupertype(
          type.element,
          'AnimationController',
          uriPredicate: isFlutterUri,
        ) &&
        _usesWidgetContextVsync(node)) {
      creations.add(node);
    }
    super.visitInstanceCreationExpression(node);
  }

  bool _usesWidgetContextVsync(InstanceCreationExpression node) {
    Expression? vsyncExpr;
    for (final arg in node.argumentList.arguments) {
      if (arg is NamedArgument && arg.name.lexeme == 'vsync') {
        vsyncExpr = arg.argumentExpression;
        break;
      }
    }
    if (vsyncExpr == null) return true;

    if (vsyncExpr is AsExpression) {
      vsyncExpr = vsyncExpr.expression;
    }

    // `vsync: context.vsync`
    if (vsyncExpr is PrefixedIdentifier &&
        vsyncExpr.identifier.name == 'vsync') {
      return true;
    }
    if (vsyncExpr is PropertyAccess && vsyncExpr.propertyName.name == 'vsync') {
      return true;
    }

    // `vsync: context`
    if (vsyncExpr is SimpleIdentifier) {
      if (contextParam != null && vsyncExpr.element == contextParam) {
        return true;
      }
      final t = vsyncExpr.staticType;
      if (t is InterfaceType &&
          hasSupertype(t.element, 'BuildContext', uriPredicate: isFlutterUri)) {
        return true;
      }
      return false;
    }

    // `vsync: vsyncOf(context)`
    if (vsyncExpr is MethodInvocation && vsyncExpr.methodName.name == 'vsyncOf') {
      return true;
    }

    return false;
  }
}
