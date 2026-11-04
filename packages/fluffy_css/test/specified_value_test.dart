import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// Every expectation here was recorded from Chrome 155 through `element.style`.
void main() {
  final specified = SpecifiedValue(AtomTable());

  String? read(String property, String value) =>
      specified.normalize(property, value);

  test('a value the property does not take is refused', () {
    expect(read('color', 'notacolor'), isNull);
    expect(read('color', '#GGG'), isNull);
    expect(read('width', '10'), isNull);
    expect(read('width', '-5px'), isNull);
    expect(read('display', 'foo'), isNull);
    expect(read('z-index', '3.5'), isNull);
    expect(read('margin', '10'), isNull);
    expect(read('opacity', 'abc'), isNull);
    expect(read('line-height', '-1'), isNull);
  });

  test('a function keeps no space inside its parentheses', () {
    expect(
      read('transform', 'translate( 10px , 20px ) scale( 2 )'),
      'translate(10px, 20px) scale(2)',
    );
  });

  test('colors are written as rgb() and keywords stay words', () {
    expect(read('color', '#F00'), 'rgb(255, 0, 0)');
    expect(read('color', 'RED'), 'red');
    expect(read('color', 'rgb(255,0,0)'), 'rgb(255, 0, 0)');
    expect(read('color', 'rgb(255 0 0 / 50%)'), 'rgba(255, 0, 0, 0.5)');
    expect(read('color', 'hsl(0,100%,50%)'), 'rgb(255, 0, 0)');
    expect(read('color', '#f008'), 'rgba(255, 0, 0, 0.533)');
    expect(read('color', 'CurrentColor'), 'currentcolor');
    expect(read('color', 'transparent'), 'transparent');
    expect(read('background-color', '#ff000080'), 'rgba(255, 0, 0, 0.5)');
  });

  test('keywords go to lower case and CSS-wide ones too', () {
    expect(read('display', 'BLOCK'), 'block');
    expect(read('width', 'MAX-CONTENT'), 'max-content');
    expect(read('color', 'INHERIT'), 'inherit');
    expect(read('visibility', 'HIDDEN'), 'hidden');
    expect(read('cursor', 'POINTER'), 'pointer');
  });

  test('numbers are written short and units in lower case', () {
    expect(read('width', '10PX'), '10px');
    expect(read('width', '1.50em'), '1.5em');
    expect(read('width', '.5em'), '0.5em');
    expect(read('width', '+5px'), '5px');
    expect(read('width', '1e2px'), '100px');
    expect(read('width', '00010px'), '10px');
    expect(read('width', '0'), '0px');
    expect(read('opacity', '0.50'), '0.5');
    expect(read('opacity', '50%'), '0.5');
    expect(read('opacity', '0.123456789'), '0.123457');
    expect(read('z-index', '0'), '0');
    expect(read('width', '1Q'), '1q');
  });

  test('url() is quoted and strings take double quotes', () {
    expect(read('background-image', 'url(a.png)'), 'url("a.png")');
    expect(read('background-image', "url('a.png')"), 'url("a.png")');
    expect(read('background-image', 'URL(a.png)'), 'url("a.png")');
    expect(read('content', "'a'"), '"a"');
    expect(read('cursor', 'url(a.png), auto'), 'url("a.png"), auto');
  });

  test('commas and slashes get their spaces, functions their names', () {
    expect(read('transform', 'translate(10px,20px)'), 'translate(10px, 20px)');
    expect(read('transform', 'TRANSLATEX(10PX)'), 'translateX(10px)');
    expect(read('transform', 'SCALE(2)'), 'scale(2)');
    expect(read('font', '12px/1.5 Arial'), '12px / 1.5 Arial');
    expect(read('aspect-ratio', '16/9'), '16 / 9');
    expect(read('grid-template-columns', 'REPEAT(2,1FR)'), 'repeat(2, 1fr)');
  });

  test('font families keep their case and many-word names get quotes', () {
    expect(read('font-family', 'Arial, SERIF'), 'Arial, serif');
    expect(
      read('font-family', 'Helvetica Neue, sans-serif'),
      '"Helvetica Neue", sans-serif',
    );
    expect(read('font-family', "'Foo Bar'"), '"Foo Bar"');
    expect(read('font-family', 'ARIAL'), 'ARIAL');
  });

  test('a box shorthand drops the sides that repeat', () {
    expect(read('margin', '1px  2px'), '1px 2px');
    expect(read('margin', '1px 2px 1px 2px'), '1px 2px');
    expect(read('margin', '1px 2px 3px 2px'), '1px 2px 3px');
    expect(read('margin', '1px 1px 1px 1px'), '1px');
    expect(read('overflow', 'auto auto'), 'auto');
    expect(read('overflow', 'hidden auto'), 'hidden auto');
  });

  test('touch-action takes the words browsers write, in their order', () {
    expect(read('touch-action', 'PAN-X pan-y'), 'pan-x pan-y');
    expect(read('touch-action', 'pan-y pan-x'), 'pan-x pan-y');
    expect(read('touch-action', 'pinch-zoom pan-x'), 'pan-x pinch-zoom');
    expect(read('touch-action', 'pan-up pan-left'), 'pan-left pan-up');
    expect(
      read('touch-action', 'pan-x pan-y pinch-zoom'),
      'pan-x pan-y pinch-zoom',
    );
    expect(read('touch-action', 'manipulation'), 'manipulation');
    expect(read('touch-action', 'none pan-x'), isNull);
    expect(read('touch-action', 'pan-x pan-x'), isNull);
    expect(read('touch-action', 'manipulation pan-x'), isNull);
    expect(read('touch-action', 'foo'), isNull);
    expect(read('touch-action', 'INHERIT'), 'inherit');
  });

  test('a custom property and a substitution stay as written', () {
    expect(read('--x', '  4PX  '), '4PX');
    expect(read('width', 'var(--w)'), 'var(--w)');
    expect(read('width', 'VAR(--w)'), 'VAR(--w)');
  });

  test('a calc() of pixels is worked out and the rest of it is kept', () {
    expect(read('width', 'calc(1px + 2px)'), 'calc(3px)');
    expect(read('width', 'CALC(1PX + 2PX)'), 'calc(3px)');
    expect(read('width', 'calc(10px*2)'), 'calc(20px)');
    expect(read('width', 'calc(100% - 10px)'), 'calc(100% - 10px)');
    expect(read('width', 'calc(1px+2px)'), isNull);
  });

  test('a property the engine does not read is only put in lower case', () {
    expect(read('resize', 'BOTH'), 'both');
    expect(read('caret-color', '#F00'), 'rgb(255, 0, 0)');
  });

  test('flex and aspect-ratio and transition are written in full', () {
    expect(read('flex', '1'), '1 1 0%');
    expect(read('flex', 'none'), '0 0 auto');
    expect(read('flex', '2 3'), '2 3 0%');
    expect(read('aspect-ratio', '16/9'), '16 / 9');
    expect(read('aspect-ratio', '1.5'), '1.5 / 1');
    expect(read('transition', 'all 0.5s'), '0.5s');
    expect(read('transition', 'OPACITY 1S ease-IN'), 'opacity 1s ease-in');
    expect(read('transition', 'opacity 1s,color 2s'), 'opacity 1s, color 2s');
  });
}
