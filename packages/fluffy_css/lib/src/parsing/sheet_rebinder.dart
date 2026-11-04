import 'package:fluffy_css/src/parsing/stylesheet.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

/// Copies a parsed sheet for another document: atoms through [atom], rule
/// order moved by [orderShift], layers through [layers]. What holds no atom
/// is shared with the original, and blocks and scopes shared by several
/// rules stay shared in the copy, as the parser made them.
final class SheetRebinder {
  SheetRebinder({
    required this.atom,
    required this.orderShift,
    required this.layers,
  });

  final int Function(int atom) atom;
  final int orderShift;
  final Map<int, int> layers;

  final Map<DeclarationBlock, DeclarationBlock> _blocks = Map.identity();
  final Map<ScopeRule, ScopeRule> _scopes = Map.identity();

  StyleSheet sheet(StyleSheet source) {
    final rules = [for (final rule in source.rules) _rule(rule)];
    final contexts = <ComplexSelector>[];
    final hasBases = <CompoundSelector>[];
    final siblingBases = <CompoundSelector>[];
    for (final rule in rules) {
      rule.selector.collectContexts(contexts);
      rule.selector.collectRelationalBases(hasBases, siblingBases);
    }
    return StyleSheet(
      rules: rules,
      imports: source.imports,
      importMedia: source.importMedia,
      hasSiblingCombinators: source.hasSiblingCombinators,
      hasRelational: source.hasRelational,
      contexts: contexts,
      hasBases: hasBases,
      siblingBases: siblingBases,
      relationalLooksAtSiblings: source.relationalLooksAtSiblings,
      stateMask: source.stateMask,
      fontFaces: source.fontFaces,
      propertyRules: source.propertyRules,
      keyframes: {
        for (final MapEntry(key: name, value: frames)
            in source.keyframes.entries)
          name: [
            for (final frame in frames)
              Keyframe(frame.offset, _declarations(frame.declarations)),
          ],
      },
      positionTry: {
        for (final MapEntry(key: name, value: declarations)
            in source.positionTry.entries)
          name: _declarations(declarations),
      },
      fontFeatureValues: source.fontFeatureValues,
      stopped: source.stopped,
    );
  }

  StyleRule _rule(StyleRule rule) => StyleRule(
    selector: _complex(rule.selector),
    block: _blocks[rule.block] ??= _block(rule.block),
    order: rule.order + orderShift,
    media: rule.media,
    layer: layers[rule.layer] ?? rule.layer,
    scope: switch (rule.scope) {
      final scope? => _scopes[scope] ??= ScopeRule(
        roots: _list(scope.roots),
        limits: _list(scope.limits),
      ),
      null => null,
    },
    container: rule.container,
  );

  DeclarationBlock _block(DeclarationBlock block) {
    final holdsAtom = block.declarations.any(
      (declaration) => declaration.value?.kind == ValueKind.atom,
    );
    if (!holdsAtom) return block;
    return DeclarationBlock(_declarations(block.declarations));
  }

  List<Declaration> _declarations(List<Declaration> declarations) => [
    for (final declaration in declarations)
      switch (declaration.value) {
        final CssValue value when value.kind == ValueKind.atom =>
          Declaration.longhand(
            declaration.prop,
            CssValue(ValueKind.atom, number: atom(value.number.toInt()) * 1.0),
            important: declaration.important,
            logical: declaration.logical,
          ),
        _ => declaration,
      },
  ];

  List<ComplexSelector> _list(List<ComplexSelector> selectors) => [
    for (final selector in selectors) _complex(selector),
  ];

  ComplexSelector _complex(ComplexSelector selector) {
    final compounds = [
      for (final compound in selector.compounds) _compound(compound),
    ];
    return ComplexSelector(
      compounds: compounds,
      combinators: selector.combinators,
      specificity: selector.specificity,
      ancestorSlots: ComplexSelector.ancestorSlotsOf(
        compounds,
        selector.combinators,
      ),
      pseudoElement: selector.pseudoElement,
      slotted: _list(selector.slotted),
      partNames: selector.partNames,
      partPseudos: _pseudos(selector.partPseudos),
    );
  }

  CompoundSelector _compound(CompoundSelector compound) => CompoundSelector(
    tag: switch (compound.tag >= 0) {
      true => atom(compound.tag),
      false => compound.tag,
    },
    id: switch (compound.id != 0) {
      true => atom(compound.id),
      false => 0,
    },
    classes: [for (final name in compound.classes) atom(name)],
    attributes: [
      for (final attribute in compound.attributes)
        AttributeSelector(
          name: atom(attribute.name),
          operator: attribute.operator,
          value: attribute.value,
          ignoreCase: attribute.ignoreCase,
        ),
    ],
    pseudos: _pseudos(compound.pseudos),
  );

  List<PseudoSelector> _pseudos(List<PseudoSelector> pseudos) => [
    for (final pseudo in pseudos)
      switch (pseudo.arguments.isEmpty) {
        true => pseudo,
        false => PseudoSelector(
          pseudo.kind,
          stepA: pseudo.stepA,
          offsetB: pseudo.offsetB,
          arguments: _list(pseudo.arguments),
          languages: pseudo.languages,
        ),
      },
  ];
}
