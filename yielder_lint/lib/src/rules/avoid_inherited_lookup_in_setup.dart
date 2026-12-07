import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports calling `InheritedWidget` lookup methods (`Theme.of(context)`,
/// `MediaQuery.of(context)`, `MediaQuery.sizeOf(context)`, custom `X.of(ctx)`,
/// `context.dependOnInheritedWidgetOfExactType()`, etc.) directly inside
/// `setup()` or `Provide.create(...)` outside `yield* build(...)`.
class AvoidInheritedLookupInSetupRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_avoid_inherited_lookup_in_setup',
    "Avoid calling '{0}' directly inside setup().",
    correctionMessage:
        'Move inherited lookups inside yield* build((context, widget) => ...), '
        'or use context.read<T>() for YieldScope dependencies.',
  );

  AvoidInheritedLookupInSetupRule()
      : super(
          name: 'yielder_avoid_inherited_lookup_in_setup',
          description:
              'Avoid depending on InheritedWidgets directly inside setup().',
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

  final AvoidInheritedLookupInSetupRule rule;

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (classifySetupMethod(node) == null) return;
    _checkBody(node.body);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node) && !isProvideCreateCallback(node)) return;
    _checkBody(node.body);
  }

  void _checkBody(FunctionBody body) {
    if (body is BlockFunctionBody) {
      body.block.accept(_LookupVisitor(rule));
    } else if (body is ExpressionFunctionBody) {
      body.expression.accept(_LookupVisitor(rule));
    }
  }
}

class _LookupVisitor extends RecursiveAstVisitor<void> {
  _LookupVisitor(this.rule);

  final AvoidInheritedLookupInSetupRule rule;

  static const _contextDependMethods = <String>{
    'dependOnInheritedWidgetOfExactType',
    'dependOnInheritedElement',
    'watch',
    'maybeWatch',
    'watchKey',
    'maybeWatchKey',
  };

  /// Flutter `*.of(context)` APIs that use `findAncestorStateOfType` (non-
  /// listening) instead of `dependOnInheritedWidgetOfExactType`, so they are
  /// safe during `setup()`.
  static const _safeFindBasedTargets = <String>{
    'Navigator',
    'Scaffold',
    'Overlay',
    'AnimatedList',
    'SliverAnimatedList',
  };

  @override
  void visitFunctionExpression(FunctionExpression node) {
    // Do not flag calls inside `yield* build((context, widget) => ...)` or
    // event callbacks — those execute outside setup().
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final methodName = node.methodName.name;
    final target = node.target;

    // Case 1: context.dependOnInheritedWidgetOfExactType(...)
    if (_contextDependMethods.contains(methodName) && target != null) {
      final targetType = target.staticType;
      if (targetType is InterfaceType &&
          hasSupertype(
            targetType.element,
            'BuildContext',
            uriPredicate: isFlutterUri,
          )) {
        rule.reportAtNode(node, arguments: [methodName]);
        return;
      }
    }

    // Case 2: Any static `X.of(context)`, `X.maybeOf(context)`, `X.*Of(context)`
    // (including prefixed imports like `m.Theme.of(context)`), excluding known
    // `findAncestorStateOfType`-based APIs.
    final targetName = _staticClassTargetName(target);
    if (targetName != null &&
        !_safeFindBasedTargets.contains(targetName) &&
        _isOfLookupMethod(methodName) &&
        _takesBuildContextArgument(node.argumentList)) {
      rule.reportAtNode(node, arguments: ['$targetName.$methodName']);
      return;
    }

    super.visitMethodInvocation(node);
  }

  String? _staticClassTargetName(Expression? target) {
    if (target is SimpleIdentifier && target.element is InterfaceElement) {
      return target.name;
    }
    if (target is PrefixedIdentifier &&
        target.identifier.element is InterfaceElement) {
      return target.identifier.name;
    }
    return null;
  }

  bool _isOfLookupMethod(String name) =>
      name == 'of' || name == 'maybeOf' || name.endsWith('Of');

  bool _takesBuildContextArgument(ArgumentList args) {
    if (args.arguments.isEmpty) return false;
    final expr = args.arguments.first.argumentExpression;
    final type = expr.staticType;
    if (type is! InterfaceType) return false;
    return hasSupertype(
      type.element,
      'BuildContext',
      uriPredicate: isFlutterUri,
    );
  }
}
