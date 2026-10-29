import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// The values were read from Chrome 155: a math function wherever a number
// or an integer is accepted, in a style sheet and through `element.style`,
// and what `CSS.supports` says of it.
void main() {
  test('a stylesheet takes math functions as numbers', () {
    final dom = DomHarness(
      '<style>'
      '#a{opacity:min(1,.5);z-index:max(1,2);order:round(7.4);'
      'flex-grow:pow(2,3);font-weight:calc(100*3);column-count:calc(1 + 2)}'
      '#b{margin-left:calc(sin(90deg) * 10px);opacity:calc(1+2);'
      'width:hypot(30px,40px);flex-grow:calc(-1)}'
      '</style><div id="a"></div><div id="b"></div>',
    );
    final shown = dom.run('''
      const read = (id, names) => names.map(
        (name) => getComputedStyle(document.getElementById(id))[name]).join('|');
      result = read('a', ['opacity', 'zIndex', 'order', 'flexGrow',
        'fontWeight', 'columnCount']) + ' ' +
        read('b', ['marginLeft', 'opacity', 'width', 'flexGrow']);
    ''');
    expect(shown, '0.5|2|7|8|300|3 10px|1|50px|0');
  });

  test('CSS.supports checks the type of a math function', () {
    final dom = DomHarness('<div id="box"></div>');
    final shown = dom.run('''
      const pairs = [
        ['opacity', 'min(1, 2)'], ['opacity', 'min(1, 2px)'],
        ['opacity', 'calc(1+2)'], ['z-index', 'round(1.5)'],
        ['order', '1.5'], ['order', 'calc(1.5)'],
        ['width', 'calc(sin(1) * 1px)'], ['width', 'sqrt(4)'],
        ['flex-grow', 'pow(2)'], ['line-height', 'clamp(1, 1.5, 2)'],
      ];
      result = pairs.map(([p, v]) => CSS.supports(p, v) ? 1 : 0).join('');
    ''');
    expect(shown, '1001011001');
  });
}
