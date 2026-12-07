import 'package:analyzer/analysis_rule/analysis_rule.dart';
import 'package:analyzer/analysis_rule/rule_context.dart';
import 'package:analyzer/analysis_rule/rule_visitor_registry.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/error/error.dart';

import '../yielder_utils.dart';

/// Reports capturing outer-scope variables, parameters, or enclosing `Widget`
/// instance fields inside `YieldBuilder(setup: ...)`.
///
/// Because `YieldBuilder.setup` runs once on mount and `render(...)` receives
/// no `widget` parameter, any outer value captured from a parent `Widget.build()` method
/// will remain frozen on subsequent parent rebuilds.
class AvoidOuterCaptureInYieldBuilderRule extends AnalysisRule {
  static const LintCode code = LintCode(
    'yielder_avoid_outer_capture_in_yield_builder',
    "Avoid capturing outer '{0}' inside YieldBuilder.setup(); it will remain "
        'frozen across parent rebuilds.',
    correctionMessage:
        'Extract a YieldWidget subclass and read updated values from `widget` '
        'inside yield* build((context, widget) => ...).',
  );

  AvoidOuterCaptureInYieldBuilderRule()
      : super(
          name: 'yielder_avoid_outer_capture_in_yield_builder',
          description:
              'Avoid capturing changing outer variables inside '
              'YieldBuilder.setup().',
        );

  @override
  LintCode get diagnosticCode => code;

  @override
  void registerNodeProcessors(
    RuleVisitorRegistry registry,
    RuleContext context,
  ) {
    registry.addFunctionExpression(this, _Visitor(this));
  }
}

class _Visitor extends SimpleAstVisitor<void> {
  _Visitor(this.rule);

  final AvoidOuterCaptureInYieldBuilderRule rule;

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!isYieldBuilderSetup(node)) return;

    final enclosingClass =
        node.thisOrAncestorOfType<ClassDeclaration>()?.declaredFragment?.element;
    // Only flag instance members when the enclosing class is a Widget (not a
    // persistent State object whose fields and `widget` getter stay current).
    final enclosingWidgetClass = enclosingClass != null &&
            hasSupertype(enclosingClass, 'Widget', uriPredicate: isFlutterUri)
        ? enclosingClass
        : null;

    // Locals declared inside an enclosing YieldWidget/YieldState setup() body
    // are stable for the element's lifetime (e.g. `final cart = context.read()`).
    final enclosingSetupMethod =
        node.thisOrAncestorOfType<MethodDeclaration>();
    final stableSetupRange = enclosingSetupMethod != null &&
            classifySetupMethod(enclosingSetupMethod) != null
        ? (enclosingSetupMethod.body.offset, enclosingSetupMethod.body.end)
        : null;

    node.body.accept(
      _OuterCaptureVisitor(
        rule: rule,
        enclosingWidgetClass: enclosingWidgetClass,
        setupOffset: node.offset,
        setupEnd: node.end,
        stableSetupRange: stableSetupRange,
      ),
    );
  }
}

class _OuterCaptureVisitor extends RecursiveAstVisitor<void> {
  _OuterCaptureVisitor({
    required this.rule,
    required this.enclosingWidgetClass,
    required this.setupOffset,
    required this.setupEnd,
    required this.stableSetupRange,
  });

  final AvoidOuterCaptureInYieldBuilderRule rule;
  final ClassElement? enclosingWidgetClass;
  final int setupOffset;
  final int setupEnd;
  final (int, int)? stableSetupRange;

  static const _ignoredMembers = <String>{
    'key',
    'runtimeType',
    'hashCode',
    'toString',
    'toStringShort',
    'toDiagnosticsNode',
    'debugFillProperties',
  };

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    if (parent is PrefixedIdentifier && parent.identifier == node) return;
    if (parent is PropertyAccess && parent.propertyName == node) return;
    if (parent is MethodInvocation &&
        parent.methodName == node &&
        parent.target != null) {
      return;
    }

    final element = node.element;
    if (element == null) return;

    // 1. Captured local variable or formal parameter declared outside setup().
    if (element is LocalVariableElement || element is FormalParameterElement) {
      if (element is LocalVariableElement && element.isConst) return;
      final declOffset = element.firstFragment.nameOffset;
      if (declOffset == null) return;
      if (declOffset >= setupOffset && declOffset <= setupEnd) return;

      // Allow locals declared directly in an enclosing setup() body (outside
      // its build closure), as they stay alive for the enclosing element's life.
      final stable = stableSetupRange;
      if (stable != null &&
          element is LocalVariableElement &&
          declOffset >= stable.$1 &&
          declOffset <= stable.$2 &&
          !_isDeclaredInsideBuildClosure(node, declOffset)) {
        return;
      }

      rule.reportAtNode(node, arguments: [node.name]);
      return;
    }

    // 2. Instance getter/field on the enclosing Widget class.
    if (enclosingWidgetClass != null &&
        element is PropertyAccessorElement &&
        !element.isStatic &&
        !_ignoredMembers.contains(element.name)) {
      final enclosing = element.enclosingElement;
      if (enclosing is InterfaceElement &&
          (enclosing == enclosingWidgetClass ||
              enclosingWidgetClass!.allSupertypes
                  .any((s) => s.element == enclosing))) {
        rule.reportAtNode(node, arguments: [node.name]);
      }
    }
  }

  bool _isDeclaredInsideBuildClosure(AstNode node, int declOffset) {
    AstNode? current = node.parent;
    while (current != null) {
      if (current is YieldStatement && isYieldBuildStatement(current)) {
        return declOffset >= current.offset && declOffset <= current.end;
      }
      current = current.parent;
    }
    return false;
  }
}
