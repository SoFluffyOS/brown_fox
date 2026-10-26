import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Margins and paddings are cut to sixty-fourths of a pixel toward zero, as
/// Chrome keeps lengths in layout, so fractional ones do not drift down a
/// page.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a fractional margin is cut to a sixty-fourth', () {
    final document = layoutHtml(
      '<div id="a" style="margin-top:10.7px;height:10px"></div>'
      '<div id="b" style="margin-top:10.99px;height:10px"></div>'
      '<div id="c" style="margin-top:0.67em;font-size:13px;height:10px">'
      '</div>'
      '<div id="d" style="margin-top:-2.7px;margin-left:10.7px;height:10px">'
      '</div>',
    );
    expect(document.boxOf('a').y, 10.6875);
    expect(document.boxOf('b').y, 31.671875);
    expect(document.boxOf('c').y, 50.375);
    expect(document.boxOf('d').y, 57.6875);
    expect(document.boxOf('d').x, 10.6875);
  });

  test('a fractional padding is cut to a sixty-fourth', () {
    final document = layoutHtml(
      '<div id="a" style="padding-top:3.3px;height:10px"></div>'
      '<div id="b" style="padding-left:3.3px;width:20px;height:1px"></div>',
    );
    expect(document.boxOf('a').height, 13.296875);
    expect(document.boxOf('b').width, 23.296875);
  });
}
