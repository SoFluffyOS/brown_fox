import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome's user-agent sheet hides neither <source> nor <track>: each is an
// empty inline box, 0 wide and as tall as its font, unless it is inside a
// media element, whose children are not rendered.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a source in a picture is an empty inline box', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:16px Ahem">'
      '<picture id="p" style="display:block"><source id="s" srcset="x.png">'
      '<img id="i" width="10" height="10"></picture>'
      '<div><track id="t">x</div>'
      '<video width="100" height="50"><source id="v" src="a.mp4"></video>'
      '</body>',
    );
    final rects = ClientRects(doc.layout);
    final source = rects.of(doc.byId('s'));
    expect(source.length, 1);
    expect(source.single.left, 0);
    expect(source.single.width, 0);
    expect(source.single.height, 16);
    expect(rects.of(doc.byId('t')).single.width, 0);
    expect(rects.of(doc.byId('v')), isEmpty);
  });
}
