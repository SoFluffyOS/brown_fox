import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

// A textarea scrolls its text whatever its overflow computes to, so a flex or
// grid container gives it no content-based minimum and shrinks it to the
// room there is, as headless Chrome lays it out; a text field keeps its
// width.
void main() {
  FluffyDocument page(String body) {
    final document = FluffyDocument();
    document.extraSheets.add('body { margin: 0; font: 16px/20px sans-serif }');
    document.loadString('<!DOCTYPE html>$body');
    document.pump(800, 600);
    return document;
  }

  double width(FluffyDocument document, String id) =>
      document.layout.width(document.byId(id));

  test('a flex row shrinks a textarea to its room', () {
    final document = page(
      '<div style="display:flex;width:100px"><textarea id="a"></textarea></div>'
      '<div style="display:flex;width:100px">'
      '<textarea id="b" style="overflow:visible"></textarea></div>',
    );
    expect(width(document, 'a'), 100);
    expect(width(document, 'b'), 100);
  });

  test('shrunk past its padding and border, it keeps them', () {
    final document = page(
      '<div style="display:flex;width:300px">'
      '<div style="width:300px;flex-shrink:0"></div>'
      '<textarea id="b"></textarea><span id="c">x</span></div>',
    );
    final textarea = document.byId('b');
    expect(document.layout.width(textarea), 6);
    expect(
      document.layout.x(document.byId('c')),
      document.layout.x(textarea) + 6,
    );
  });

  test('a flex column shrinks a textarea to its height', () {
    final document = page(
      '<div style="display:flex;flex-direction:column;height:20px">'
      '<textarea id="a"></textarea></div>',
    );
    expect(document.layout.height(document.byId('a')), 20);
  });

  test('a grid fr track shrinks a textarea to its room', () {
    final document = page(
      '<div style="display:grid;grid-template-columns:1fr;width:100px">'
      '<textarea id="a"></textarea></div>',
    );
    expect(width(document, 'a'), 100);
  });

  test('a text field keeps its width in a flex row', () {
    final document = page(
      '<div style="display:flex;width:100px"><input id="a"></div>',
    );
    expect(width(document, 'a'), greaterThan(100));
  });
}
