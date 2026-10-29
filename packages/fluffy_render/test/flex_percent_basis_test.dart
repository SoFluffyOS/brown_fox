import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The heights were measured in Chrome 155. The basis of a flex item that is
// a percentage is a percentage of the height of its column, and where the
// column sets none it is the item's content, even when a min-height
// stretches the column.
String _item(String id, String style, int inner) =>
    '<div id="$id" style="$style"><div style="height:${inner}px"></div></div>';

String _column(String id, String style, List<String> items) =>
    '<div id="$id" style="display:flex;flex-direction:column;width:200px;'
    '$style">${items.join()}</div>';

void main() {
  test('a percentage basis resolves against a column that sets its height', () {
    final doc = layoutHtml(
      _column('c', 'height:400px', [
        _item('a', 'flex-basis:50%', 10),
        _item('b', 'flex:1 1 25%', 10),
      ]),
    );
    expect(doc.boxOf('a').height, 200);
    expect(doc.boxOf('b').height, 200);
  });

  test('a column that sets no height takes the content as the basis', () {
    final doc = layoutHtml(
      _column('c', '', [
        _item('a', 'flex-basis:50%', 40),
        _item('b', 'flex:2', 20),
      ]),
    );
    expect(doc.boxOf('a').height, 40);
    expect(doc.boxOf('b').height, 20);
    expect(doc.boxOf('c').height, 60);
  });

  test('a min-height shares what is left on top of the contents', () {
    final doc = layoutHtml(
      _column('c', 'min-height:300px', [
        _item('a', 'flex:1', 60),
        _item('b', 'flex:1', 20),
      ]),
    );
    expect(doc.boxOf('a').height, 170);
    expect(doc.boxOf('b').height, 130);
    expect(doc.boxOf('c').height, 300);
  });

  test('a column that sets its height shares it from a zero basis', () {
    final doc = layoutHtml(
      _column('c', 'height:300px', [
        _item('a', 'flex:1', 60),
        _item('b', 'flex:1', 20),
      ]),
    );
    expect(doc.boxOf('a').height, 150);
    expect(doc.boxOf('b').height, 150);
  });
}
