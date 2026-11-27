import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

/// The rules of [svgUserAgentCss] as [StyleSheetParser.svg] reads them, its
/// names interned in [atoms], made without reading the text: the first
/// picture of a process would otherwise be the first to run the selector
/// and declaration parsers, which costs it a fifth of a millisecond.
StyleSheet svgUserAgentSheet(AtomTable atoms) {
  final rules = <StyleRule>[];
  void add(List<ComplexSelector> selectors, DeclarationBlock block) {
    for (final selector in selectors) {
      rules.add(
        StyleRule(
          selector: selector,
          block: block,
          order: rules.length,
          media: const [],
        ),
      );
    }
  }

  ComplexSelector tag(String name) => ComplexSelector(
    compounds: [CompoundSelector(tag: atoms.intern(name))],
    combinators: const [],
    specificity: 1,
    ancestorSlots: const [],
  );

  final link = CompoundSelector(
    tag: atoms.intern('a'),
    pseudos: const [PseudoSelector(PseudoKind.link)],
  );
  final svg = CompoundSelector(tag: atoms.intern('svg'));
  add(
    [
      for (final name in const [
        'head',
        'link',
        'meta',
        'script',
        'style',
        'title',
        'base',
        'template',
        'noscript',
        'area',
        'datalist',
        'param',
      ])
        tag(name),
      ComplexSelector(
        compounds: [
          CompoundSelector(
            attributes: [
              AttributeSelector(
                name: atoms.intern('hidden'),
                operator: AttributeOperator.exists,
              ),
            ],
          ),
        ],
        combinators: const [],
        specificity: 1 << 10,
        ancestorSlots: const [],
      ),
    ],
    DeclarationBlock(const [
      Declaration.longhand(Prop.display, CssValue.keyword(Kw.none)),
    ]),
  );
  add(
    [
      ComplexSelector(
        compounds: [link],
        combinators: const [],
        specificity: (1 << 10) + 1,
        ancestorSlots: const [],
      ),
    ],
    DeclarationBlock(const [
      Declaration.longhand(
        Prop.color,
        CssValue.schemeColor(0xFF0000EE, 0xFF9E9EFF),
      ),
      Declaration.longhand(
        Prop.textDecorationLine,
        CssValue.flags(DecorationLine.underline),
      ),
      Declaration.longhand(Prop.cursor, CssValue.keyword(Kw.pointer)),
    ]),
  );
  final within = [svg, link];
  const descendant = [Combinator.descendant];
  add(
    [
      ComplexSelector(
        compounds: within,
        combinators: descendant,
        specificity: (1 << 10) + 2,
        ancestorSlots: ComplexSelector.ancestorSlotsOf(within, descendant),
      ),
    ],
    DeclarationBlock(const [
      Declaration.longhand(Prop.color, CssValue.inherit),
      Declaration.longhand(Prop.textDecorationLine, CssValue.flags(0)),
    ]),
  );
  add(
    [
      for (final name in const ['svg', 'canvas', 'video', 'audio', 'iframe'])
        tag(name),
    ],
    DeclarationBlock(const [
      Declaration.longhand(Prop.display, CssValue.keyword(Kw.inlineBlock)),
    ]),
  );
  return StyleSheet(
    rules: rules,
    imports: const [],
    hasSiblingCombinators: false,
  );
}
