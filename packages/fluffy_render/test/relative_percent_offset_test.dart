import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The hero of uni-heidelberg.de centres its text with `position: relative;
// top: 50%; transform: translateY(-50%)` in a box of `height: 100%`; Chrome
// takes the half from that box's height whatever the height of the text.
void main() {
  const css = '.fill { height: 40px }';

  test('a percentage top of an auto-height box is of its parent height', () {
    final doc = layoutHtml(
      '<div style="height: 200px"><div id="g" style="position: relative; '
      'top: 50%"><div class="fill"></div></div></div>',
      css: css,
    );
    expect(doc.layout.store.offsetY[doc.byId('g')], 100);
  });

  test('a percentage bottom moves the box up by that share', () {
    final doc = layoutHtml(
      '<div style="height: 200px"><div id="g" style="position: relative; '
      'bottom: 25%"><div class="fill"></div></div></div>',
      css: css,
    );
    expect(doc.layout.store.offsetY[doc.byId('g')], -50);
  });

  test('the parent height may itself be a percentage of a definite one', () {
    final doc = layoutHtml(
      '<div style="height: 300px"><div style="height: 100%">'
      '<div id="g" style="position: relative; top: 50%">'
      '<div class="fill"></div></div></div></div>',
      css: css,
    );
    expect(doc.layout.store.offsetY[doc.byId('g')], 150);
  });

  test('against a parent of content height the percentage is auto', () {
    final doc = layoutHtml(
      '<div><div id="g" style="position: relative; top: 50%; '
      'bottom: 10px"><div class="fill"></div></div></div>',
      css: css,
    );
    expect(doc.layout.store.offsetY[doc.byId('g')], -10);
  });
}
