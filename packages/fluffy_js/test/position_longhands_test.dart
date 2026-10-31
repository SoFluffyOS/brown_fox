import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

// Expectations recorded from Chrome 155.
String eval(String source, {String html = '<html><body></body></html>'}) =>
    DomHarness(html).show(source);

void main() {
  test('a computed position is written with percentages and lengths', () {
    expect(
      eval(
        '''
        const out = [];
        for (const id of ['k', 'z', 'e', 'c']) {
          out.push(getComputedStyle(document.getElementById(id)).backgroundPosition);
        }
        result = out.join('|');
      ''',
        html:
            '<html><head><style>#k{background-position:left top}'
            '#z{background-position:0 0}'
            '#e{background-position:right 10px bottom 20px}'
            '#c{background-position:center}</style></head><body>'
            '<div id="k"></div><div id="z"></div><div id="e"></div>'
            '<div id="c"></div></body></html>',
      ),
      "'0% 0%|0px 0px|calc(100% - 10px) calc(100% - 20px)|50% 50%'",
    );
  });

  test('the axes read back as the longhands of each', () {
    expect(
      eval(
        '''
        const style = getComputedStyle(document.getElementById('a'));
        result = [style.backgroundPositionX, style.backgroundPositionY,
          style.getPropertyValue('background-position-x')].join('|');
      ''',
        html:
            '<html><head><style>#a{background-position:right 10px top}'
            '</style></head><body><div id="a"></div></body></html>',
      ),
      "'calc(100% - 10px)|0%|calc(100% - 10px)'",
    );
  });

  test('an axis in a style sheet sits on the position before it', () {
    expect(
      eval(
        '''
        const a = getComputedStyle(document.getElementById('a'));
        const b = getComputedStyle(document.getElementById('b'));
        result = [a.backgroundPosition, b.backgroundPosition, b.backgroundPositionY]
          .join('|');
      ''',
        html:
            '<html><head><style>#a{background-position:5px 7px}'
            '#a{background-position-x:20px}#b{background-position-y:30%}'
            '</style></head><body><div id="a"></div><div id="b"></div></body>'
            '</html>',
      ),
      "'20px 7px|0% 30%|30%'",
    );
  });

  test('script sets one axis of the inline style', () {
    expect(
      eval(
        '''
        const a = document.getElementById('a');
        a.style.backgroundPositionX = '10px';
        result = [a.style.backgroundPositionX, a.style.backgroundPositionY,
          getComputedStyle(a).backgroundPosition].join('|');
      ''',
        html:
            '<html><head><style>#a{background-position:5px 7px}</style>'
            '</head><body><div id="a"></div></body></html>',
      ),
      "'10px||10px 7px'",
    );
  });
}
