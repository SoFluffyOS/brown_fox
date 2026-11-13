import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// An <object> that shows no picture and holds no fallback content (nothing
// but white space and <param> elements) is a replaced box of 300 by 150, its
// width and height attributes sizing it, as headless Chrome lays out an
// object it has no plugin for. Fallback content keeps it an inline box of
// that content.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument();
    document.extraSheets.add('body { margin: 0; font: 16px/20px sans-serif }');
    document.loadString('<!DOCTYPE html><div style="width:400px">$body</div>');
    document.pump(800, 600);
    return document;
  }

  (double, double) size(FluffyDocument document, String id) {
    final node = document.byId(id);
    return (document.layout.width(node), document.layout.height(node));
  }

  test('an empty object is 300 by 150, sized by its attributes', () {
    final document = page(
      'x<object id="a" width="40" height="20"></object>'
      '<object id="b"></object><object id="c" width="40"> </object>'
      '<object id="d" height="20" type="application/x-shockwave-flash">'
      '<param name="p" value="1"></object>',
    );
    expect(size(document, 'a'), (40, 20));
    expect(size(document, 'b'), (300, 150));
    expect(size(document, 'c'), (40, 150));
    expect(size(document, 'd'), (300, 20));
  });

  test('padding and border go around that box, all of it in the line', () {
    final document = page(
      'x<object id="a" width="40" height="20" '
      'style="padding:5px;border:2px solid"></object>',
    );
    final node = document.byId('a');
    expect(size(document, 'a'), (54, 34));
    expect(document.layout.y(node), greaterThanOrEqualTo(0));
  });

  test('its attributes keep a column item from stretching', () {
    final document = page(
      '<div style="display:flex;flex-direction:column">'
      '<object id="a" width="40" height="20"></object>'
      '<object id="b"></object></div>',
    );
    expect(size(document, 'a'), (40, 20));
    expect(size(document, 'b'), (400, 150));
  });

  test('fallback content keeps it an inline box', () {
    final document = page(
      '<object id="a" width="40" height="20"><span></span></object>',
    );
    expect(document.layout.width(document.byId('a')), 0);
  });
}
