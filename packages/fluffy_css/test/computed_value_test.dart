import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

// Every expectation was recorded from Chrome 155 through `getComputedStyle`.
void main() {
  const red = 0xFFFF0000;

  test('a shadow has its color first and every length written', () {
    String shadow(String text, {bool inText = false, double size = 16}) =>
        ComputedValue.shadows(
          text,
          currentColor: 0xFF008000,
          fontSize: size,
          text: inText,
        );
    expect(
      shadow('1px 2px 3px 4px rgba(0,0,0,.5)'),
      'rgba(0, 0, 0, 0.5) 1px 2px 3px 4px',
    );
    expect(shadow('0 0 5px red'), 'rgb(255, 0, 0) 0px 0px 5px 0px');
    expect(
      shadow('inset 0 0 1px #000, 2px 2px blue'),
      'rgb(0, 0, 0) 0px 0px 1px 0px inset, rgb(0, 0, 255) 2px 2px 0px 0px',
    );
    expect(shadow('1px 1px red', inText: true), 'rgb(255, 0, 0) 1px 1px 0px');
    expect(
      shadow('1px 1px 2px #000, 2px 2px currentColor', inText: true),
      'rgb(0, 0, 0) 1px 1px 2px, rgb(0, 128, 0) 2px 2px 0px',
    );
    expect(
      shadow('1em 2px 0 teal', size: 10),
      'rgb(0, 128, 128) 10px 2px 0px 0px',
    );
  });

  test('a transform is its matrix', () {
    String? matrix(String text, {double size = 16}) =>
        ComputedValue.transform(text, fontSize: size);
    expect(
      matrix('rotate(10deg) translateX(5px)'),
      'matrix(0.984808, 0.173648, -0.173648, 0.984808, 4.92404, 0.868241)',
    );
    expect(matrix('scale(2)'), 'matrix(2, 0, 0, 2, 0, 0)');
    expect(matrix('translateX(1em)', size: 10), 'matrix(1, 0, 0, 1, 10, 0)');
    expect(matrix('rotate(90deg)'), 'matrix(0, 1, -1, 0, 0, 0)');
    expect(
      matrix('skew(10deg,20deg)'),
      'matrix(1, 0.36397, 0.176327, 1, 0, 0)',
    );
    expect(matrix('rotate(1turn) scale(.5, 2)'), 'matrix(0.5, 0, 0, 2, 0, 0)');
    expect(
      matrix('translate3d(1px,2px,3px)'),
      'matrix3d(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 2, 3, 1)',
    );
    expect(
      matrix('rotateX(45deg)'),
      'matrix3d(1, 0, 0, 0, 0, 0.707107, 0.707107, 0, 0, -0.707107, 0.707107, '
      '0, 0, 0, 0, 1)',
    );
    expect(
      matrix('perspective(100px) rotateY(30deg)'),
      'matrix3d(0.866025, 0, -0.5, 0.005, 0, 1, 0, 0, 0.5, 0, 0.866025, '
      '-0.00866025, 0, 0, 0, 1)',
    );
    expect(matrix('none'), 'none');
    expect(matrix('translate(50%, 0)'), isNull);
  });

  test('colors in a gradient are rgb() and its commas have a space', () {
    expect(
      ComputedValue.colors('linear-gradient(red,blue)', currentColor: red),
      'linear-gradient(rgb(255, 0, 0), rgb(0, 0, 255))',
    );
    expect(
      ComputedValue.colors(
        'linear-gradient(to right, rgba(0,0,0,.5), #fff 50%, transparent)',
        currentColor: red,
      ),
      'linear-gradient(to right, rgba(0, 0, 0, 0.5), rgb(255, 255, 255) 50%, '
      'rgba(0, 0, 0, 0))',
    );
  });

  test('a family list is written with its names quoted when they need it', () {
    expect(ComputedValue.families('Arial , sans-serif'), 'Arial, sans-serif');
    expect(
      ComputedValue.families("'Foo Bar', monospace"),
      '"Foo Bar", monospace',
    );
    expect(
      ComputedValue.families('Helvetica Neue,Arial'),
      '"Helvetica Neue", Arial',
    );
  });

  test('a url is absolute and in double quotes', () {
    expect(
      ComputedValue.urls('url(a.png)', Uri.parse('https://x.test/dir/page')),
      'url("https://x.test/dir/a.png")',
    );
  });
}
