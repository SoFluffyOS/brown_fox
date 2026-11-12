import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A child with column-span: all cuts its multi-column container into rows
// of columns, each balanced on its own, and stands across the whole content
// box between them, as Chrome lays it out. The row before keeps no bottom
// margin; the spanner's own margins stand between it and the rows; the next
// row's first child keeps its top margin. 3 columns of 20px lines.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String lines(int count) => [
    for (var line = 0; line < count; line++) 'line',
  ].join('<br>');

  FluffyDocument layout(String inner) => layoutHtml(
    '<!DOCTYPE html><div id="c">$inner</div>',
    css:
        'body { margin: 0 } #c { columns: 3; column-gap: 20px; '
        'width: 620px; font: 10px/20px Ahem } p { margin: 0 } '
        'h3 { column-span: all; margin: 0; font: inherit }',
  );

  test('a spanner stands across between balanced rows', () {
    final doc = layout(
      '<p>${lines(6)}</p><h3 id="s">span</h3><p id="p">${lines(3)}</p>',
    );
    expect(doc.boxOf('s').y, 40);
    expect(doc.boxOf('s').width, 620);
    expect(doc.boxOf('p').y, 60);
    expect(doc.boxOf('c').height, 100);
  });

  test('the spanner keeps its margins, the next row its top one', () {
    final doc = layout(
      '<p style="margin-bottom:15px">${lines(6)}</p>'
      '<h3 id="s" style="margin:10px 0 25px">span</h3>'
      '<p id="p" style="margin-top:12px">${lines(2)}</p>',
    );
    expect(doc.boxOf('s').y, 50);
    expect(doc.boxOf('p').y, 107);
    expect(doc.boxOf('c').height, 147);
  });

  test('a spanner first or last', () {
    final first = layout('<h3 id="s">span</h3><p id="p">${lines(6)}</p>');
    expect(first.boxOf('s').y, 0);
    expect(first.boxOf('p').y, 20);
    expect(first.boxOf('c').height, 60);
    final last = layout('<p>${lines(6)}</p><h3 id="s">span</h3>');
    expect(last.boxOf('s').y, 40);
    expect(last.boxOf('c').height, 60);
  });
}
