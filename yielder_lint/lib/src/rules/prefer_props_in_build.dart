import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports accessing `this` (explicitly or implicitly) for widget properties
/// inside `yield* build((context, props) => ...)` instead of reading from
/// `props`.
///
/// Because `setup()` runs only once on mount, `this` remains bound to the
/// initial widget instance; reading `props.*` ensures rebuilds always see the
/// latest widget properties after parent updates.
class PreferPropsInBuildRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_prefer_props_in_build',
    "Avoid accessing '{0}' via 'this' inside build(); it captures the initial "
        'widget instance.',
    correctionMessage: "Use '{1}.{0}' instead so parent updates are reflected.",
  );

  PreferPropsInBuildRule()
      : super(
          name: 'yielder_prefer_props_in_build',
          description:
              "Prefer reading widget properties from 'props' instead of 'this' "
              'inside YieldWidget.build().',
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

  final PreferPropsInBuildRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) != SetupKind.yieldWidget) return;
    final enclosingClass = node.thisOrAncestorOfType<ClassDeclaration>();
    final classElement = enclosingClass?.declaredFragment?.element;
    if (classElement == null) return;

    final body = node.body;
    if (body is! BlockFunctionBody) return;

    body.block.accept(_BuildClosureFinder(rule, classElement));
  }
}

class _BuildClosureFinder extends RecursiveAstVisitor<void> {
  _BuildClosureFinder(this.rule, this.widgetClass);

  final PreferPropsInBuildRule rule;
  final ClassElement widgetClass;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not descend into unrelated closures outside yield* build(...).
  }

  @override
  void visitYieldStatement(YieldStatement node) {
    if (isYieldWidgetBuildStatement(node)) {
      final expr = node.expression;
      if (expr is MethodInvocation &&
          expr.argumentList.arguments.isNotEmpty) {
        final argExpr = expr.argumentList.arguments.first.argumentExpression;
        if (argExpr is FunctionExpression) {
          final propsName = _propsParameterName(argExpr) ?? 'props';
          argExpr.body.accept(
            _StaleThisAccessVisitor(rule, widgetClass, propsName),
          );
        }
      }
      return;
    }
    super.visitYieldStatement(node);
  }

  String? _propsParameterName(FunctionExpression fn) {
    final params = fn.parameters?.parameters;
    if (params == null || params.length < 2) return null;
    final name = params[1].name?.lexeme;
    if (name == null || name == '_') return null;
    return name;
  }
}

class _StaleThisAccessVisitor extends RecursiveAstVisitor<void> {
  _StaleThisAccessVisitor(this.rule, this.widgetClass, this.propsName);

  final PreferPropsInBuildRule rule;
  final ClassElement widgetClass;
  final String propsName;

  static const _ignoredMethods = <String>{
    'setup',
    'build',
    'onUpdate',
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
          arguments: [node.propertyName.name, propsName],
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
          arguments: [node.methodName.name, propsName],
        );
        // Still inspect arguments for nested stale accesses.
        node.argumentList.accept(this);
        return;
      }
    } else if (target == null) {
      final element = node.methodName.element;
      if (_isStaleWidgetMember(element)) {
        rule.reportAtNode(
          node.methodName,
          arguments: [node.methodName.name, propsName],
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

    // Skip member names on explicit targets (handled above or not on `this`).
    if (parent is PrefixedIdentifier && parent.identifier == node) return;
    if (parent is PropertyAccess && parent.propertyName == node) return;
    if (parent is MethodInvocation && parent.methodName == node) return;

    final element = node.element;
    if (_isStaleWidgetMember(element)) {
      rule.reportAtNode(
        node,
        arguments: [node.name, propsName],
      );
    }
  }
}
