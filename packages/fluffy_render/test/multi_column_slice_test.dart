import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A block with no lines or children to break between, or of a set height,
// is sliced where a column ends and goes on at the top of the next, as
// Chrome fragments it, balanced or filled; what it holds goes with the
// slice it starts in and is never cut. It was kept whole, its column as
// tall as it is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a tall empty block is sliced between balanced columns', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="m" style="columns:2;column-gap:0;width:400px">'
      '<div style="height:30px"></div>'
      '<div id="a" style="height:150px;background:#ccc"></div>'
      '<div id="b" style="height:20px"></div></div></body>',
    );
    expect(doc.boxOf('m').height, closeTo(100, 0.5));
    expect(doc.boxOf('b').x, 200);
    expect(doc.boxOf('b').y, closeTo(80, 0.5));
  });

  test('a block of a set height takes its text with its first slice', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div id="m" style="columns:2;column-gap:0;width:400px">'
      '<div id="a" style="height:90px"><span id="t" '
      'style="display:inline-block">x</span></div>'
      '<div id="b" style="height:30px"></div></div></body>',
    );
    expect(doc.boxOf('m').height, closeTo(60, 0.5));
    expect(doc.boxOf('t').x, 0);
    expect(doc.boxOf('b').x, 200);
    expect(doc.boxOf('b').y, closeTo(30, 0.5));
  });

  test('a filled column slices a block at its height', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div style="columns:3;column-gap:0;width:300px;height:100px;'
      'column-fill:auto"><div style="height:80px"></div>'
      '<div style="height:80px"></div>'
      '<div id="c" style="height:20px"></div></div></body>',
    );
    expect(doc.boxOf('c').x, 100);
    expect(doc.boxOf('c').y, closeTo(60, 0.5));
  });
}
