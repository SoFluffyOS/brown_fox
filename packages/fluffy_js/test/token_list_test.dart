import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/dom/token_list.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('splitTokens skips runs of ASCII whitespace', () {
    expect(splitTokens('  a  b\tc\nd\r\fe '), ['a', 'b', 'c', 'd', 'e']);
    expect(splitTokens(''), isEmpty);
    expect(splitTokens(' \t '), isEmpty);
  });

  test('hasToken matches whole tokens only', () {
    expect(hasToken('btn btn-primary', 'btn'), isTrue);
    expect(hasToken('btn btn-primary', 'primary'), isFalse);
    expect(hasToken('btn-primary btn', 'btn'), isTrue);
    expect(hasToken('a  b', 'b'), isTrue);
    expect(hasToken('abc', 'abc'), isTrue);
    expect(hasToken('abc', ''), isFalse);
    expect(hasToken('', 'a'), isFalse);
  });

  test('declarations parse, quote and nest like before', () {
    expect(parseDeclarations('color: red; width : 10px;'), [
      ('color', 'red'),
      ('width', '10px'),
    ]);
    expect(
      parseDeclarations('background: url("a;b.png"); --x: (1;2)'),
      [('background', 'url("a;b.png")'), ('--x', '(1;2)')],
    );
    expect(parseDeclarations('junk; color:red'), [('color', 'red')]);
    expect(parseDeclarations(''), isEmpty);
    expect(serializeDeclarations([('a', 'b'), ('c', 'd')]), 'a: b; c: d;');
  });

  test('style properties keep their priority', () {
    final dom = DomHarness('<html><body><div id="d"></div></body></html>');
    dom.run('''
      const s = document.getElementById('d').style;
      s.setProperty('color', 'red', 'important');
      s.width = '3px';
      globalThis.out = [
        s.getPropertyValue('color'), s.getPropertyPriority('color'),
        s.getPropertyPriority('width'), s.cssText,
        s.removeProperty('color'), s.cssText,
      ].join('|');
    ''');
    expect(
      dom.run('result = out;'),
      'red|important||color: red !important; width: 3px;|red|width: 3px;',
    );
  });

  test('classList works with the new token scan', () {
    final dom = DomHarness(
      '<html><body><div id="d" class=" a  b\tc "></div></body></html>',
    );
    dom.run('''
      const c = document.getElementById('d').classList;
      c.add('d'); c.remove('a'); c.toggle('b'); c.toggle('e');
      globalThis.out = [c.contains('c'), c.contains('b'), c.length, c.value, c[0]].join('|');
    ''');
    expect(dom.run('result = out;'), 'true|false|3|c d e|c');
  });
}
