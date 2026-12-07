import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';

/// Describes a disposable type and the tear-off method name used to release it.
final class DisposableInfo {
  const DisposableInfo({
    required this.typeName,
    required this.disposeMethod,
    this.isYieldState = false,
    this.isOverlayEntry = false,
  });

  final String typeName;
  final String disposeMethod;
  final bool isYieldState;
  final bool isOverlayEntry;
}

/// Which kind of `yielder` setup generator a function body belongs to.
enum SetupKind {
  yieldWidget,
  yieldState,
  yieldBuilder,
}

/// Returns `true` if [uri] belongs to `package:yielder`.
bool isYielderUri(Uri uri) =>
    uri.isScheme('package') &&
    uri.pathSegments.isNotEmpty &&
    uri.pathSegments.first == 'yielder';

/// Returns `true` if [uri] belongs to `package:flutter`.
bool isFlutterUri(Uri uri) =>
    uri.isScheme('package') &&
    uri.pathSegments.isNotEmpty &&
    uri.pathSegments.first == 'flutter';

/// Returns `true` if [element] or any of its supertypes matches [name] and
/// optional [uriPredicate].
bool hasSupertype(
  InterfaceElement element,
  String name, {
  bool Function(Uri uri)? uriPredicate,
}) {
  if (element.name == name &&
      (uriPredicate == null || uriPredicate(element.library.uri))) {
    return true;
  }
  for (final supertype in element.allSupertypes) {
    final sup = supertype.element;
    if (sup.name == name &&
        (uriPredicate == null || uriPredicate(sup.library.uri))) {
      return true;
    }
  }
  return false;
}

/// Classifies a [MethodDeclaration] if it is `YieldWidget.setup` or
/// `YieldState.setup`, returning `null` otherwise.
SetupKind? classifySetupMethod(MethodDeclaration node) {
  if (node.name.lexeme != 'setup') return null;
  final enclosingClass = node.thisOrAncestorOfType<ClassDeclaration>();
  final classElement = enclosingClass?.declaredFragment?.element;
  if (classElement == null) return null;

  if (hasSupertype(classElement, 'YieldWidget', uriPredicate: isYielderUri)) {
    return SetupKind.yieldWidget;
  }
  if (hasSupertype(classElement, 'YieldState', uriPredicate: isYielderUri)) {
    return SetupKind.yieldState;
  }
  return null;
}

/// Returns `true` if [node] is the `setup:` callback argument of `YieldBuilder`
/// (including `YieldBuilder.ticker`).
bool isYieldBuilderSetup(FunctionExpression node) {
  final parent = node.parent;
  if (parent is! NamedArgument) return false;
  if (parent.name.lexeme != 'setup') return false;

  final argList = parent.parent;
  if (argList is! ArgumentList) return false;

  final creation = argList.parent;
  if (creation is! InstanceCreationExpression) return false;
  final type = creation.staticType;
  if (type is! InterfaceType) return false;
  return hasSupertype(type.element, 'YieldBuilder', uriPredicate: isYielderUri);
}

/// Returns `true` if [node] is the `setup:` callback argument of a plain
/// `YieldBuilder(...)` (excluding `YieldBuilder.ticker(...)`).
bool isNonTickerYieldBuilderSetup(FunctionExpression node) {
  if (!isYieldBuilderSetup(node)) return false;
  final creation = node.parent!.parent!.parent as InstanceCreationExpression;
  return creation.constructorName.name?.name != 'ticker';
}

/// Returns `true` if [node] is the factory callback passed to `Provide.create`
/// (including dot-shorthand `.create(...)`).
bool isProvideCreateCallback(FunctionExpression node) {
  final argList = node.parent;
  if (argList is! ArgumentList) return false;
  final invocation = argList.parent;

  Element? element;
  if (invocation is MethodInvocation) {
    element = invocation.methodName.element;
  } else if (invocation is DotShorthandInvocation) {
    element = invocation.memberName.element;
  }

  if (element is MethodElement &&
      (element.name == 'create' || element.name == 'key') &&
      isYielderUri(element.library.uri)) {
    final enclosing = element.enclosingElement;
    return enclosing is InterfaceElement && enclosing.name == 'Provide';
  }
  return false;
}

/// Returns `true` if [element] is a top-level directive function or
/// `YieldWidget` instance directive method from `package:yielder` with the
/// given [name].
bool isYielderDirective(Element? element, String name) {
  if (element is TopLevelFunctionElement) {
    return element.name == name && isYielderUri(element.library.uri);
  }
  if (element is MethodElement) {
    return element.name == name && isYielderUri(element.library.uri);
  }
  return false;
}

/// Returns `true` if [node] is a `yield* build(...)` or `yield* render(...)`
/// statement.
bool isYieldBuildStatement(YieldStatement node) {
  if (node.star == null) return false;
  final expr = node.expression;
  if (expr is! MethodInvocation) return false;
  final element = expr.methodName.element;
  return isYielderDirective(element, 'build') ||
      isYielderDirective(element, 'render');
}

/// Returns `true` if [node] is specifically a `yield* build(...)` statement
/// (not `yield* render(...)`).
bool isYieldWidgetBuildStatement(YieldStatement node) {
  if (node.star == null) return false;
  final expr = node.expression;
  if (expr is! MethodInvocation) return false;
  return isYielderDirective(expr.methodName.element, 'build');
}

/// Returns `true` if [node] is a `yield onDispose(...)`,
/// `yield onDisposeAll(...)`, or `yield onDisposeWidget(...)` statement.
bool isYieldOnDisposeStatement(YieldStatement node) {
  if (node.star != null) return false;
  final expr = node.expression;
  if (expr is! MethodInvocation) return false;
  return isYielderDirective(expr.methodName.element, 'onDispose') ||
      isYielderDirective(expr.methodName.element, 'onDisposeAll') ||
      isYielderDirective(expr.methodName.element, 'onDisposeWidget');
}

/// Returns `true` if [node] is a `yield provide(...)` statement.
bool isYieldProvideStatement(YieldStatement node) {
  if (node.star != null) return false;
  final expr = node.expression;
  if (expr is! MethodInvocation) return false;
  return isYielderDirective(expr.methodName.element, 'provide');
}

/// Returns `true` if [node] is a `yield listen(...)` statement.
bool isYieldListenStatement(YieldStatement node) {
  if (node.star != null) return false;
  final expr = node.expression;
  if (expr is! MethodInvocation) return false;
  return isYielderDirective(expr.methodName.element, 'listen');
}

/// Classifies [type] as a disposable resource that should be cleaned up when
/// freshly allocated inside `setup()`, returning `null` if not disposable.
DisposableInfo? classifyDisposableType(DartType? type) {
  if (type is! InterfaceType) return null;
  final element = type.element;
  final displayName = element.name ?? 'resource';

  // Computed attaches and detaches lazily; it does not require manual disposal.
  if (hasSupertype(element, 'Computed', uriPredicate: isYielderUri)) {
    return null;
  }

  // YieldState (and AsyncSlot) extend ChangeNotifier, so check first.
  if (hasSupertype(element, 'YieldState', uriPredicate: isYielderUri)) {
    return DisposableInfo(
      typeName: displayName,
      disposeMethod: 'dispose',
      isYieldState: true,
    );
  }

  // AnimationController extends Animation<double> (not ChangeNotifier).
  if (hasSupertype(
    element,
    'AnimationController',
    uriPredicate: isFlutterUri,
  )) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'dispose');
  }

  // All Flutter controllers, FocusNode, ValueNotifier, etc. extend ChangeNotifier.
  if (hasSupertype(element, 'ChangeNotifier', uriPredicate: isFlutterUri)) {
    return DisposableInfo(
      typeName: displayName,
      disposeMethod: 'dispose',
    );
  }

  // Non-ChangeNotifier Flutter/Dart disposables.
  if (hasSupertype(element, 'Ticker', uriPredicate: isFlutterUri)) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'dispose');
  }
  if (hasSupertype(element, 'OverlayEntry', uriPredicate: isFlutterUri)) {
    return DisposableInfo(
      typeName: displayName,
      disposeMethod: 'dispose',
      isOverlayEntry: true,
    );
  }
  if (hasSupertype(
    element,
    'StreamSubscription',
    uriPredicate: (uri) => uri.isScheme('dart') && uri.path == 'async',
  )) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'cancel');
  }
  if (hasSupertype(
    element,
    'StreamController',
    uriPredicate: (uri) => uri.isScheme('dart') && uri.path == 'async',
  )) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'close');
  }
  if (hasSupertype(
    element,
    'Sink',
    uriPredicate: (uri) => uri.isScheme('dart') && uri.path == 'core',
  )) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'close');
  }
  if (hasSupertype(
    element,
    'Timer',
    uriPredicate: (uri) => uri.isScheme('dart') && uri.path == 'async',
  )) {
    return DisposableInfo(typeName: displayName, disposeMethod: 'cancel');
  }

  return null;
}

/// Returns `true` if [initializer] represents a fresh allocation owned by the
/// current `setup()` scope (as opposed to reading an existing instance from
/// `context.read<T>()`, a widget field, or a parameter).
bool isFreshResourceAllocation(Expression? initializer) {
  if (initializer == null) return false;
  if (initializer is CascadeExpression) {
    return isFreshResourceAllocation(initializer.target);
  }
  if (initializer is InstanceCreationExpression) {
    return true;
  }
  if (initializer is MethodInvocation) {
    final name = initializer.methodName.name;
    if (name == 'listen' || name == 'createTicker' || name == 'periodic') {
      return true;
    }
  }
  return false;
}
