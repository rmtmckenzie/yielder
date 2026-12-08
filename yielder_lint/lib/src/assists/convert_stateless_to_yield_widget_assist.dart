import 'package:analysis_server_plugin/edit/dart/correction_producer.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:analyzer/source/source_range.dart';
import 'package:analyzer_plugin/utilities/assist/assist.dart';
import 'package:analyzer_plugin/utilities/change_builder/change_builder_core.dart';

import '../yielder_utils.dart';

/// Refactoring assist that converts a `StatelessWidget` into a `YieldWidget<W>`,
/// wrapping its `build(BuildContext context)` method in `setup()` +
/// `yield* build((context, widget) ...)` and updating bare instance field
/// references to `widget.<member>`.
class ConvertStatelessToYieldWidgetAssist extends ResolvedCorrectionProducer {
  static const _assistKind = AssistKind(
    'yielder.assist.convertStatelessToYieldWidget',
    30,
    'Convert to YieldWidget',
  );

  ConvertStatelessToYieldWidgetAssist({required super.context});

  @override
  CorrectionApplicability get applicability =>
      CorrectionApplicability.singleLocation;

  @override
  AssistKind get assistKind => _assistKind;

  @override
  Future<void> compute(ChangeBuilder builder) async {
    final classDecl = node.thisOrAncestorOfType<ClassDeclaration>();
    if (classDecl == null) return;

    // Only trigger when cursor is on the class header / extends clause.
    final body = classDecl.body;
    if (body is BlockClassBody && selectionOffset >= body.leftBracket.offset) {
      return;
    }

    final extendsClause = classDecl.extendsClause;
    if (extendsClause == null) return;

    final superType = extendsClause.superclass.type;
    if (superType is! InterfaceType ||
        superType.element.name != 'StatelessWidget' ||
        !isFlutterUri(superType.element.library.uri)) {
      return;
    }

    if (body is! BlockClassBody) return;

    MethodDeclaration? buildMethod;
    for (final member in body.members) {
      if (member is MethodDeclaration && member.name.lexeme == 'build') {
        buildMethod = member;
        break;
      }
    }
    if (buildMethod == null) return;

    final classElement = classDecl.declaredFragment?.element;
    if (classElement == null) return;

    final className = classDecl.namePart.typeName.lexeme;
    final typeParams = classDecl.namePart.typeParameters?.toSource() ?? '';
    final fullSelfType = '$className$typeParams';

    final contextParamName =
        buildMethod.parameters?.parameters.firstOrNull?.name?.lexeme ??
            'context';
    final methodIndent = utils.getLinePrefix(buildMethod.offset);
    final bodyIndent = '$methodIndent  ';
    final eol = utils.endOfLine;

    // Collect bare instance member references inside build() to rewrite to `widget.<name>`.
    final memberCollector = _InstanceMemberCollector(classElement);
    buildMethod.body.accept(memberCollector);

    final rawBody = _rewriteBody(
      utils.getNodeText(buildMethod.body),
      buildMethod.body.offset,
      memberCollector.replacements,
    );

    final String setupBody;
    if (buildMethod.body is ExpressionFunctionBody) {
      final arrowExpr = rawBody.replaceFirst(RegExp(r'^\s*=>\s*'), '');
      final trimmed = arrowExpr.endsWith(';')
          ? arrowExpr.substring(0, arrowExpr.length - 1)
          : arrowExpr;
      setupBody = 'yield* build(($contextParamName, widget) => $trimmed);';
    } else {
      // BlockFunctionBody `{ ... }`
      final indentedBlock = rawBody.replaceAll(eol, '$eol  ');
      setupBody = 'yield* build(($contextParamName, widget) $indentedBlock);';
    }

    final replacementMethod =
        'Iterable<YieldItem> setup(BuildContext $contextParamName, YieldSetState setState) sync* {$eol'
        '$bodyIndent$setupBody$eol'
        '$methodIndent}';

    final methodStart = buildMethod.returnType?.offset ?? buildMethod.name.offset;

    await builder.addDartFileEdit(file, (builder) {
      builder.addSimpleReplacement(
        SourceRange(
          extendsClause.superclass.offset,
          extendsClause.superclass.length,
        ),
        'YieldWidget<$fullSelfType>',
      );
      builder.addSimpleReplacement(
        SourceRange(methodStart, buildMethod!.end - methodStart),
        replacementMethod,
      );
    });
  }

  static String _rewriteBody(
    String source,
    int baseOffset,
    List<({int offset, int length, String text})> replacements,
  ) {
    if (replacements.isEmpty) return source;
    final sorted = List.of(replacements)
      ..sort((a, b) => b.offset.compareTo(a.offset));
    var result = source;
    for (final r in sorted) {
      final start = r.offset - baseOffset;
      final end = start + r.length;
      if (start >= 0 && end <= result.length) {
        result = result.replaceRange(start, end, r.text);
      }
    }
    return result;
  }
}

class _InstanceMemberCollector extends RecursiveAstVisitor<void> {
  _InstanceMemberCollector(this.classElement);

  final InterfaceElement classElement;
  final List<({int offset, int length, String text})> replacements = [];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (node.inDeclarationContext()) return;
    final parent = node.parent;
    if (parent is PropertyAccess && parent.propertyName == node) return;
    if (parent is PrefixedIdentifier && parent.identifier == node) return;
    if (parent is Label) return;

    final element = node.element;
    if (element == null) return;
    final enclosing = element.enclosingElement;
    if (enclosing != classElement) return;
    if (element is PropertyAccessorElement && element.isStatic) return;
    if (element is MethodElement && element.isStatic) return;

    final name = node.name;
    if (parent is InterpolationExpression && parent.leftBracket.lexeme == r'$') {
      replacements.add((
        offset: parent.offset,
        length: parent.length,
        text: '\${widget.$name}',
      ));
    } else {
      replacements.add((
        offset: node.offset,
        length: node.length,
        text: 'widget.$name',
      ));
    }
  }
}
