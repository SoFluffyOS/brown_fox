import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A column rule is drawn between two columns that both hold content,
// centred in the gap and as tall as their row, as Chrome draws it. 3
// columns 113.33px wide, 20px apart, from x 10: the gaps are centred on
// x 133.33 and 266.67. Lines are 20px.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String lines(int count) => [
    for (var line = 0; line < count; line++) 'line',
  ].join('<br>');

  Future<Pixels> render(String inner, {String rule = '2px solid red'}) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="c" style="column-rule: $rule">$inner</div>',
      css:
          'body { margin: 0 } #c { columns: 3; column-gap: 20px; '
          'width: 380px; margin: 10px; font: 10px/20px Ahem; '
          'color: transparent } p { margin: 0 } '
          'h3 { column-span: all; margin: 0; font: inherit }',
      width: 400,
      height: 200,
    );
    return renderPixels(doc, width: 400, height: 200);
  }

  const red = 0xFFFF0000;
  const white = 0xFFFFFFFF;

  test('a solid rule stands in the middle of each gap, row tall', () async {
    final px = await render('<p>${lines(6)}</p>');
    for (final x in [132, 133, 266, 267]) {
      expect(px.at(x, 10), red, reason: 'x $x top');
      expect(px.at(x, 49), red, reason: 'x $x bottom');
      expect(px.at(x, 50), white, reason: 'x $x below');
    }
    expect(px.at(131, 30), white);
    expect(px.at(134, 30), white);
  });

  test('no rule beside a column that holds nothing', () async {
    final px = await render(
      '<p style="break-inside:avoid">one</p>'
      '<p style="break-inside:avoid">two</p>',
    );
    expect(px.at(132, 15), red);
    expect(px.at(266, 15), white);
    final empty = await render('');
    expect(empty.at(132, 10), white);
  });

  test('each row of columns between spanners has its own rules', () async {
    final px = await render(
      '<p>${lines(6)}</p><h3>span</h3><p>${lines(6)}</p><h3>end</h3>',
    );
    expect(px.at(132, 30), red);
    expect(px.at(132, 55), white);
    expect(px.at(132, 75), red);
    expect(px.at(266, 109), red);
    expect(px.at(132, 115), white);
  });

  test('right to left, the columns used are counted from the right', () async {
    final px = await render(
      '<p style="break-inside:avoid">one</p>'
      '<p style="break-inside:avoid">two</p>',
      rule: '2px solid red; direction: rtl',
    );
    expect(px.at(266, 15), red);
    expect(px.at(132, 15), white);
  });

  test(
    'a dashed rule leaves gaps, a none or hidden one is not drawn',
    () async {
      final dashed = await render(
        '<p>${lines(12)}</p>',
        rule: '4px dashed red',
      );
      final column = [for (var y = 10; y < 90; y++) dashed.at(133, y)];
      expect(column, contains(red));
      expect(column, contains(white));
      for (final rule in ['2px none red', '2px hidden red']) {
        final px = await render('<p>${lines(6)}</p>', rule: rule);
        expect(px.at(133, 20), white, reason: rule);
      }
    },
  );
}
