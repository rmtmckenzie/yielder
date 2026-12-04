import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports creating an `AnimationController` inside a `YieldWidget` that does
/// not mix in `YieldTickerMixin`.
class MissingTickerMixinRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_missing_ticker_mixin',
    "'{0}' creates an AnimationController but does not mix in YieldTickerMixin.",
    correctionMessage: "Add 'with YieldTickerMixin<{0}>' to '{0}'.",
  );

  MissingTickerMixinRule()
      : super(
          name: 'yielder_missing_ticker_mixin',
          description:
              'Require YieldTickerMixin on YieldWidgets that create '
              'AnimationControllers.',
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

    final body = node.body;
    if (body is! BlockFunctionBody) return;

    final finder = _AnimationControllerFinder();
    body.block.accept(finder);
    for (final creation in finder.creations) {
      rule.reportAtNode(
        creation,
        arguments: [classElement.name ?? 'YieldWidget'],
      );
    }
  }
}

class _AnimationControllerFinder extends RecursiveAstVisitor<void> {
  final List<InstanceCreationExpression> creations = [];

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.staticType;
    if (type is InterfaceType &&
        hasSupertype(
          type.element,
          'AnimationController',
          uriPredicate: isFlutterUri,
        )) {
      creations.add(node);
    }
    super.visitInstanceCreationExpression(node);
  }
}
