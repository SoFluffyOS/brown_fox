import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome.
String _run(String source) {
  final dom = DomHarness('<div id="d"></div>');
  final shown = dom.run(source);
  if (dom.reports.isNotEmpty) return dom.reports.first;
  return '$shown';
}

void main() {
  test('style properties the engine does not lay out still reflect', () {
    expect(
      _run(r'''
        const el = document.getElementById('d');
        const cases = [['direction', 'rtl'], ['fontVariant', 'small-caps'],
          ['webkitLineClamp', '3'], ['tabSize', '4'], ['scrollBehavior', 'smooth'],
          ['translate', '10px 20px'], ['gridArea', 'a'], ['accentColor', 'red'],
          ['webkitUserSelect', 'none'], ['columnCount', '2']];
        for (const [key, value] of cases) el.style[key] = value;
        const attribute = el.getAttribute('style');
        result = cases.map(([key]) => el.style[key]).join('|') + ' ' +
          ['direction: rtl', 'tab-size: 4', '-webkit-line-clamp: 3'].every((part) => attribute.includes(part));
      '''),
      'rtl|small-caps|3|4|smooth|10px 20px|a|red|none|2 true',
    );
  });

  test('a priority inside the value is no valid value', () {
    expect(
      _run(r'''
        const el = document.getElementById('d');
        el.style.setProperty('margin-top', '1px !important');
        el.style.marginLeft = '2px !important';
        const set = '[' + el.style.marginTop + el.style.marginLeft + ']';
        el.style.cssText = 'margin-top: 3px !important';
        result = set + ' ' + el.style.marginTop + ' ' + el.style.getPropertyPriority('margin-top');
      '''),
      '[] 3px important',
    );
  });

  test('values the parser used to drop apply to the computed style', () {
    expect(
      _run(r'''
        const el = document.getElementById('d');
        el.style.display = 'flow-root';
        const flowRoot = getComputedStyle(el).display;
        el.style.display = 'inline flex';
        const twoWord = getComputedStyle(el).display;
        el.style.verticalAlign = '-2px';
        el.style.columnGap = 'normal';
        el.style.width = 'calc(1px + abs(-9px))';
        const cs = getComputedStyle(el);
        result = [flowRoot, twoWord, cs.verticalAlign, cs.columnGap, cs.width].join(' ');
      '''),
      'flow-root inline-flex -2px normal 10px',
    );
  });
}
