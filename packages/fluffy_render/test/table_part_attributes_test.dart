import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The old table attributes as Chrome maps them (probe pages t1235 / t1239):
// `height` on a row or a row group sets its height, `align="left"` or
// `"right"` floats the table, and a relative `width="2*"` on a column sets
// nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const block = '<div style="width:20px;height:10px"></div>';

  test('height on rows and row groups', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<table cellspacing="0" cellpadding="0">'
      '<tr id="a" height="40"><td>$block</td></tr>'
      '<tr id="b" height="30px"><td>$block</td></tr>'
      '<tr id="c" height="abc"><td>$block</td></tr></table>'
      '<table cellspacing="0" cellpadding="0"><tbody id="d" height="60">'
      '<tr id="e"><td>$block</td></tr><tr id="f"><td>$block</td></tr>'
      '</tbody></table>'
      '<table cellspacing="0" cellpadding="0" height="200">'
      '<tr id="g" height="25%"><td>$block</td></tr>'
      '<tr id="h"><td>$block</td></tr></table>'
      '<table cellspacing="0" cellpadding="0"><thead height="40">'
      '<tr id="k"><td>$block</td></tr></thead>'
      '<tbody><tr id="m"><td>$block</td></tr></tbody></table></body>',
    );
    expect(doc.boxOf('k').height, 40);
    expect(doc.boxOf('m').height, 10);
    expect(doc.boxOf('a').height, 40);
    expect(doc.boxOf('b').height, 30);
    expect(doc.boxOf('c').height, 10);
    expect(doc.boxOf('e').height, 30);
    expect(doc.boxOf('f').height, 30);
    expect(doc.boxOf('g').height, 50);
    expect(doc.boxOf('h').height, 150);
  });

  test('align left or right floats the table', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<div id="l" style="width:400px"><table id="lt" align="left" '
      'cellspacing="0" cellpadding="0"><tr><td>'
      '<div style="width:100px;height:10px"></div></td></tr></table>'
      '<div id="ls" style="display:inline-block;width:50px;height:10px">'
      '</div></div>'
      '<div id="r" style="width:400px;clear:both"><table id="rt" '
      'align="right" cellspacing="0" cellpadding="0"><tr><td>'
      '<div style="width:100px;height:10px"></div></td></tr></table>'
      '<div id="rb" style="height:5px"></div></div>'
      '<table id="j" align="justify" cellspacing="0" cellpadding="0">'
      '<tr><td>$block</td></tr></table></body>',
    );
    expect(doc.boxOf('lt').x, 0);
    expect(doc.boxOf('ls').x, 100);
    expect(doc.boxOf('rt').x, 300);
    expect(doc.boxOf('rb').y, doc.boxOf('rt').y);
    expect(doc.boxOf('j').x, 0);
  });

  test('a relative column width sets nothing', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<table cellspacing="0" cellpadding="0" width="300">'
      '<col width="50*"><col width="100"><col>'
      '<tr><td id="a">$block</td><td id="b">$block</td>'
      '<td id="c">$block</td></tr></table></body>',
    );
    expect(doc.boxOf('a').width, 100);
    expect(doc.boxOf('b').width, 100);
    expect(doc.boxOf('c').width, 100);
  });
}
