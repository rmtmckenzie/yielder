import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports accessing `this` (explicitly or implicitly) for widget properties
/// inside `yield* build((context, widget) => ...)` or nested closures in
/// `YieldWidget.setup()` instead of reading from `widget` or `widgetOf(context)`.
///
/// Because `setup()` runs only once on mount, `this` remains bound to the
/// initial widget instance; reading from `widget` / `widgetOf(context)` ensures
/// rebuilds and callbacks always see the latest widget after parent updates.
class PreferWidgetParamRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_prefer_widget_param',
    "Avoid accessing '{0}' via 'this' inside build() or setup() closures; "
        'it captures the initial widget instance.',
    correctionMessage: "Use '{1}.{0}' instead so parent updates are reflected.",
  );

  PreferWidgetParamRule()
      : super(
          name: 'yielder_prefer_widget_param',
          description:
              "Prefer reading widget properties from 'widget' or "
              "'widgetOf(context)' instead of 'this' inside YieldWidget.",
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

  final PreferWidgetParamRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    final enclosingClass = node.thisOrAncestorOfType<ClassDeclaration>();
    final classElement = enclosingClass?.declaredFragment?.element;
    if (classElement == null) return;

    final body = node.body;
    if (body is! BlockFunctionBody) return;

    final setupParams = node.parameters?.parameters;
    final contextName = (setupParams != null && setupParams.isNotEmpty)
        ? (setupParams.first.name?.lexeme ?? 'context')
        : 'context';

    body.block.accept(_BuildClosureFinder(rule, classElement, contextName));
  }
}

class _BuildClosureFinder extends RecursiveAstVisitor<void> {
  _BuildClosureFinder(this.rule, this.widgetClass, this.contextName);

  final PreferWidgetParamRule rule;
  final ClassElement widgetClass;
  final String contextName;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    final replacementTarget = _replacementTargetForClosure(node);
    node.body.accept(
      _StaleThisAccessVisitor(rule, widgetClass, replacementTarget),
    );
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldWidgetBuildStatement(node)) {
      final expr = node.expression;
      if (expr is MethodInvocation &&
          expr.argumentList.arguments.isNotEmpty) {
        final argExpr = expr.argumentList.arguments.first.argumentExpression;
        if (argExpr is FunctionExpression) {
          final widgetName = _paramNameAt(argExpr, 1) ?? 'widget';
          argExpr.body.accept(
            _StaleThisAccessVisitor(rule, widgetClass, widgetName),
          );
        }
      }
      return;
    }
    super.visitYieldStatement(node);
  }

  String _replacementTargetForClosure(FunctionExpression fn) {
    final parent = fn.parent;
    if (parent is ArgumentList) {
      final invocation = parent.parent;
      if (invocation is MethodInvocation) {
        final element = invocation.methodName.element;
        if (isYielderDirective(element, 'onDisposeWidget')) {
          return _paramNameAt(fn, 0) ?? 'widget';
        }
        if (isYielderDirective(element, 'effect') &&
            parent.arguments.length >= 2 &&
            parent.arguments[1].argumentExpression == fn) {
          return _paramNameAt(fn, 0) ?? 'widget';
        }
        if (isYielderDirective(element, 'onUpdate')) {
          return _paramNameAt(fn, 1) ?? 'newWidget';
        }
      }
    }
    return 'widgetOf($contextName)';
  }

  String? _paramNameAt(FunctionExpression fn, int index) {
    final params = fn.parameters?.parameters;
    if (params == null || params.length <= index) return null;
    final name = params[index].name?.lexeme;
    if (name == null || name == '_') return null;
    return name;
  }
}

class _StaleThisAccessVisitor extends RecursiveAstVisitor<void> {
  _StaleThisAccessVisitor(this.rule, this.widgetClass, this.targetName);

  final PreferWidgetParamRule rule;
  final ClassElement widgetClass;
  final String targetName;

  static const _ignoredMethods = <String>{
    'setup',
    'build',
    'onUpdate',
    'onDisposeWidget',
    'effect',
    'widgetOf',
    'createElement',
    'vsyncOf',
    'key',
    'runtimeType',
    'hashCode',
    'toString',
    'toStringShort',
    'toDiagnosticsNode',
    'debugFillProperties',
  };

  bool _isStaleWidgetMember(Element? element) {
    if (element == null) return false;
    final name = element.name;
    if (name == null || _ignoredMethods.contains(name)) return false;

    final Element? enclosing;
    if (element is PropertyAccessorElement) {
      if (element.isStatic) return false;
      enclosing = element.enclosingElement;
    } else if (element is MethodElement) {
      if (element.isStatic) return false;
      enclosing = element.enclosingElement;
    } else {
      return false;
    }

    if (enclosing is! InterfaceElement) return false;
    if (enclosing == widgetClass) return true;
    return widgetClass.allSupertypes.any((s) => s.element == enclosing);
  }

  @override
  void visitPropertyAccess(PropertyAccess node) {
    if (node.target is ThisExpression) {
      final element = node.propertyName.element;
      if (_isStaleWidgetMember(element)) {
        rule.reportAtNode(
          node,
          arguments: [node.propertyName.name, targetName],
        );
        return;
      }
    }
    super.visitPropertyAccess(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (target is ThisExpression) {
      final element = node.methodName.element;
      if (_isStaleWidgetMember(element)) {
        rule.reportAtNode(
          node,
          arguments: [node.methodName.name, targetName],
        );
        node.argumentList.accept(this);
        return;
      }
    } else if (target == null) {
      final element = node.methodName.element;
      if (_isStaleWidgetMember(element)) {
        rule.reportAtNode(
          node.methodName,
          arguments: [node.methodName.name, targetName],
        );
        node.argumentList.accept(this);
        return;
      }
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;

    if (parent is PrefixedIdentifier && parent.identifier == node) return;
    if (parent is PropertyAccess && parent.propertyName == node) return;
    if (parent is MethodInvocation && parent.methodName == node) return;

    final element = node.element;
    if (_isStaleWidgetMember(element)) {
      rule.reportAtNode(
        node,
        arguments: [node.name, targetName],
      );
    }
  }
}
