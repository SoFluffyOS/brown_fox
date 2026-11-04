import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

DomHarness page(String css) => DomHarness(
  '<html><head><style id="s">$css</style></head><body><div id="d"></div>'
  '</body></html>',
);

void main() {
  test('a style rule is written as Chrome writes it', () {
    expect(
      page(
        'A  >  B, [lang|=en i], :NOT( .d ) { margin-top: 1px; '
        'margin-right: 1px; margin-bottom: 1px; margin-left: 1px; '
        'color: RED; top: .5em; transform: translate( 1px , 2px ) }',
      ).show("result = document.getElementById('s').sheet.cssRules[0].cssText"),
      '\'a > b, [lang|="en" i], :not(.d) { margin: 1px; '
      'color: red; top: 0.5em; transform: translate(1px, 2px); }\'',
    );
  });

  test('grouping rules and keyframes are written over lines', () {
    expect(
      page(
        '@media (max-width:600px) { a { top: 0 } } '
        '@keyframes k { from { opacity: 0 } to { opacity: 1 } }',
      ).show('''
        result = JSON.stringify(Array.from(
          document.getElementById('s').sheet.cssRules, (r) => r.cssText));
      '''),
      '\'["@media (max-width: 600px) {\\\\n  a { top: 0px; }\\\\n}",'
      '"@keyframes k { \\\\n  0% { opacity: 0; }\\\\n  100% { opacity: 1; }'
      '\\\\n}"]\'',
    );
  });

  test('nested rules are rules of their rule and outlive a change to the '
      'sheet', () {
    final dom = page(
      '.a { color: red; &:hover { color: blue } > .c { top: 0 } }',
    );
    expect(
      dom.show('''
        const sheet = document.getElementById('s').sheet;
        const rule = sheet.cssRules[0];
        const nested = Array.from(rule.cssRules, (r) => r.selectorText);
        sheet.insertRule('p { top: 1px }', 1);
        rule.style.color = 'green';
        result = JSON.stringify([nested, rule.style.cssText]);
      '''),
      '\'[["&:hover","& > .c"],"color: green;"]\'',
    );
    expect(
      dom.show("result = document.getElementById('s').textContent"),
      "'.a { color: green; &:hover { color: blue; } > .c { top: 0; } }\\n"
      "p { top: 1px; }'",
    );
  });

  test('@import after another rule, and a custom property holding a block, '
      'are read as Chrome reads them', () {
    expect(
      page('a { --j: { b: c }; top: 1px } @import "x.css";').show('''
        const rules = document.getElementById('s').sheet.cssRules;
        result = [rules.length, rules[0].cssRules.length].join();
      '''),
      "'1,0'",
    );
  });

  test('an important longhand splits the shorthand set without one', () {
    expect(
      page('a { padding: 1px; padding-top: 2px !important }').show(
        "result = document.getElementById('s').sheet.cssRules[0].cssText",
      ),
      "'a { padding-right: 1px; padding-bottom: 1px; padding-left: 1px; "
      "padding-top: 2px !important; }'",
    );
  });
}
