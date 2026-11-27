import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_css/src/cascade/svg_user_agent_sheet.dart';
import 'package:test/test.dart';

/// A rule as the cascade reads it, its names spelled out.
String _describe(StyleRule rule, AtomTable atoms) {
  String name(int atom) => switch (atom < 0) {
    true => '*',
    false => atoms.resolve(atom),
  };
  final selector = rule.selector;
  final compounds = [
    for (final compound in selector.compounds)
      '${name(compound.tag)} id=${compound.id} classes=${compound.classes} '
          'attributes=${[for (final attribute in compound.attributes) '${name(attribute.name)} ${attribute.operator} "${attribute.value}" ${attribute.ignoreCase}']} '
          'pseudos=${[for (final pseudo in compound.pseudos) '${pseudo.kind} ${pseudo.stepA} ${pseudo.offsetB} ${pseudo.arguments.length} ${pseudo.languages} ${pseudo.name}']}',
  ];
  final declarations = [
    for (final declaration in rule.block.declarations)
      '${declaration.kind} ${declaration.prop} ${declaration.important} '
          '${declaration.logical} "${declaration.name}" "${declaration.raw}" '
          '${declaration.value}',
  ];
  return 'order=${rule.order} layer=${rule.layer} media=${rule.media.length} '
      'scope=${rule.scope} container=${rule.container.length} '
      'specificity=${selector.specificity} slots=${selector.ancestorSlots} '
      'combinators=${selector.combinators} '
      'pseudoElement=${selector.pseudoElement} slotted=${selector.slotted} '
      'parts=${selector.partNames} ${selector.partPseudos.length} '
      '$compounds $declarations';
}

void main() {
  test('the SVG user-agent sheet made without reading it is the one '
      'its text reads as', () {
    final atoms = AtomTable();
    final parsed = StyleSheetParser.svg(atoms).parse(svgUserAgentCss);
    final built = svgUserAgentSheet(atoms);
    expect(
      [for (final rule in built.rules) _describe(rule, atoms)],
      [for (final rule in parsed.rules) _describe(rule, atoms)],
    );
    // The rules of one selector list share their block, as parsed.
    for (var index = 1; index < parsed.rules.length; index++) {
      expect(
        identical(built.rules[index].block, built.rules[index - 1].block),
        identical(parsed.rules[index].block, parsed.rules[index - 1].block),
      );
    }
    expect(built.imports, parsed.imports);
    expect(built.importMedia, parsed.importMedia);
    expect(built.hasSiblingCombinators, parsed.hasSiblingCombinators);
    expect(built.hasRelational, parsed.hasRelational);
    expect(built.contexts, parsed.contexts);
    expect(built.hasBases, parsed.hasBases);
    expect(built.siblingBases, parsed.siblingBases);
    expect(built.relationalLooksAtSiblings, parsed.relationalLooksAtSiblings);
    expect(built.stateMask, parsed.stateMask);
    expect(built.fontFaces, parsed.fontFaces);
    expect(built.propertyRules, parsed.propertyRules);
    expect(built.keyframes, parsed.keyframes);
    expect(built.positionTry, parsed.positionTry);
    expect(built.fontFeatureValues, parsed.fontFeatureValues);
    expect(built.stopped, parsed.stopped);
    expect(
      StyleSheetParser.svg(atoms).parse('').rules,
      isEmpty,
      reason: 'the SVG sheets have no quirks',
    );
  });
}
