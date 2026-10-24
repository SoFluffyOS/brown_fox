import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

String _run(String source) {
  final dom = DomHarness(
    '<style id="st">.a { color: red; } #b { margin: 1px; }</style>'
    '<div id="box"></div>',
  );
  final shown = dom.show(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return shown;
}

void main() {
  test('a shorthand answers for its longhands', () {
    expect(
      _run('''
        const style = document.getElementById('box').style;
        style.margin = '1px 2px 3px';
        style.border = '2px solid red';
        style.overflow = 'hidden auto';
        result = [style.marginTop, style.marginRight, style.marginBottom, style.marginLeft,
          style.borderTopWidth, style.borderLeftStyle, style.borderBottomColor,
          style.overflowY, style.length, style[0], style.item(4)].join();
      '''),
      "'1px,2px,3px,2px,2px,solid,red,auto,18,margin-top,border-top-width'",
    );
  });

  test('cssText is serialized and parentRule tells rules from elements', () {
    expect(
      _run('''
        const box = document.getElementById('box');
        box.setAttribute('style', 'color: red');
        const rule = document.getElementById('st').sheet.cssRules[0];
        result = [box.style.cssText, box.style.parentRule, rule.style.parentRule === rule,
          rule.cssText].join(' | ');
      '''),
      "'color: red; |  | true | .a { color: red; }'",
    );
  });

  test('cssRules and styleSheets are live lists', () {
    expect(
      _run('''
        const sheet = document.getElementById('st').sheet;
        const rules = sheet.cssRules;
        sheet.insertRule('.z { top: 0 }', 0);
        const sheets = document.styleSheets;
        result = [rules === sheet.cssRules, rules.length, rules[0].selectorText,
          rules.item(9), Object.prototype.toString.call(rules),
          Object.prototype.toString.call(sheets), sheets.length, sheets[0] === sheet,
          [...rules].length].join();
      '''),
      "'true,3,.z,,[object CSSRuleList],[object StyleSheetList],1,true,3'",
    );
  });
}
