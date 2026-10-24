import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart' as harness;
import 'package:flutter_test/flutter_test.dart';

FluffyDocument layoutHtml(String html, {String css = ''}) =>
    harness.layoutHtml('<!doctype html>$html', css: css);

void main() {
  test('a declarative shadow root lays out in place of its host children', () {
    final doc = layoutHtml(
      '<div id="host"><template shadowrootmode="open">'
      '<style>.box { display: block; width: 40px; height: 10px }</style>'
      '<div id="inner" class="box"></div><slot></slot>'
      '</template><span id="light" style="display:inline-block">abc</span></div>',
    );
    expect(doc.boxOf('inner').width, 40);
    expect(doc.boxOf('inner').y, 0);
    // The slotted span flows after the shadow tree's block.
    expect(doc.boxOf('light').y, closeTo(10, 1));
    expect(doc.boxOf('light').width, 30);
  });

  test('light nodes without a slot are not rendered', () {
    final doc = layoutHtml(
      '<div id="host"><template shadowrootmode="open"><p id="p">x</p>'
      '</template><span id="lost">abcdef</span></div>',
    );
    expect(doc.boxOf('host').height, 10);
  });

  test('shadow styles do not leak out, document styles do not leak in', () {
    final doc = layoutHtml(
      '<div id="host"><template shadowrootmode="open">'
      '<style>p { width: 20px; height: 10px }</style>'
      '<p id="in">x</p><slot></slot></template>'
      '<p id="out">y</p></div>',
      css: 'p { background: red; width: 70px } #in { display: block }',
    );
    expect(doc.boxOf('in').width, 20);
    expect(doc.boxOf('out').width, 70);
  });

  test('named slots place light children', () {
    final doc = layoutHtml(
      '<div id="host"><template shadowrootmode="open">'
      '<style>div { display: block }</style>'
      '<div id="d1"><slot name="b"></slot></div>'
      '<div id="d2"><slot name="a"></slot></div>'
      '</template>'
      '<i id="a" slot="a" style="display:block;height:5px"></i>'
      '<i id="b" slot="b" style="display:block;height:15px"></i></div>',
    );
    expect(doc.boxOf('d1').height, 15);
    expect(doc.boxOf('d2').height, 5);
    expect(doc.boxOf('d2').y, 15);
  });

  test('fallback content shows when nothing is slotted', () {
    final doc = layoutHtml(
      '<div id="host"><template shadowrootmode="open">'
      '<slot><b id="fb" style="display:inline-block">fallback</b></slot></template></div>',
    );
    expect(doc.boxOf('fb').width, 80);
  });
}
