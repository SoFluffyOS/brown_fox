import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('content overflowing a height:100% root extends the document', () {
    final doc = layoutHtml(
      '<div style="height:3000px"></div>',
      css: 'html, body { height: 100%; margin: 0 }',
    );
    expect(doc.pump(400, 600), 3000);
  });

  test('an absolutely positioned box below the root extends the document', () {
    final doc = layoutHtml(
      '<div style="position:absolute;top:2500px;height:100px;width:10px"></div>',
      css: 'body { margin: 0 }',
    );
    expect(doc.pump(400, 600), 2600);
  });

  test('a stretched absolute box shrinks the document with its container', () {
    final doc = layoutHtml(
      '<div style="position:relative"><div id="c" style="height:3000px"></div>'
      '<div style="position:absolute;top:0;bottom:0;width:10px"></div></div>',
      css: 'body { margin: 0 }',
    );
    expect(doc.pump(400, 600), 3000);
    doc.arena.setAttribute(
      doc.byId('c'),
      doc.arena.atoms.intern('style'),
      'height:1000px',
    );
    expect(doc.pump(400, 600), 1000);
  });

  test('a clipped body keeps the document at the viewport', () {
    final doc = layoutHtml(
      '<div style="height:3000px"></div>',
      css: 'html, body { height: 100%; margin: 0; overflow: hidden }',
    );
    expect(doc.pump(400, 600), 600);
  });

  test('a normal page keeps its own height', () {
    final doc = layoutHtml(
      '<div style="height:900px"></div>',
      css: 'body { margin: 0 }',
    );
    expect(doc.pump(400, 600), 900);
  });
}
