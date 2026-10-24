import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

FluffyDocument parsed(String html, Map<String, String> files) {
  final document = FluffyDocument(fonts: FontResolver(sansSerif: 'Ahem'))
    ..resolveStyleSheet = ((href) => files[href]);
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.parse(StringSourceText(html));
  return document;
}

void main() {
  test('parse leaves the document unstyled until applyStyles', () {
    final files = {'a.css': 'p { width: 12px }'};
    final doc = parsed(
      '<link rel="stylesheet" href="a.css"><p id="p">x</p>',
      files,
    );
    expect(doc.styleMicros, 0);
    expect(doc.byId('p'), isNot(DocumentArena.noNode));
    doc.applyStyles();
    expect(doc.styles.styleOf(doc.byId('p')).pxOf(Prop.width), 12);
    expect(doc.styleMicros, greaterThan(0));
  });

  test('a document parsed twice keeps working', () {
    final doc = parsed('<p id="a">x</p>', {})..applyStyles();
    doc.parse(const StringSourceText('<p id="b">y</p>'));
    doc.applyStyles();
    expect(doc.byId('b'), isNot(DocumentArena.noNode));
    expect(doc.pump(300, 200), greaterThan(0));
  });

  test('missingSheets lists linked and imported sheets not yet supplied', () {
    final files = {'css/main.css': '@import "base.css"; p { margin: 0 }'};
    final doc = parsed(
      '<link rel="stylesheet" href="css/main.css">'
      '<link rel="stylesheet" href="late.css">'
      '<link rel="stylesheet" href="print.css" media="print">'
      '<p>x</p>',
      files,
    );
    final missing = doc.missingSheets();
    expect(
      missing.map((sheet) => sheet.href),
      unorderedEquals(['css/base.css', 'late.css']),
    );
    expect(
      missing.firstWhere((sheet) => sheet.href == 'late.css').blocking,
      true,
    );
    files['css/base.css'] = 'p { color: red }';
    files['late.css'] = 'p { color: blue }';
    expect(doc.missingSheets(), isEmpty);
  });

  test('a sheet whose text changed is read for its imports again', () {
    final files = {'main.css': 'p { margin: 0 }'};
    final doc = parsed(
      '<link rel="stylesheet" href="main.css"><p>x</p>',
      files,
    );
    expect(doc.missingSheets(), isEmpty);
    expect(doc.missingSheets(), isEmpty);
    files['main.css'] = '@import "more.css"; p { margin: 0 }';
    expect(doc.missingSheets().map((sheet) => sheet.href), ['more.css']);
  });

  test('a link added or removed after a call is seen by the next', () {
    final doc = parsed('<p id="p">x</p>', {});
    expect(doc.missingSheets(), isEmpty);
    final arena = doc.arena;
    final link = arena.createElement(Atoms.link);
    arena
      ..setAttribute(link, Atoms.relAttr, 'stylesheet')
      ..setAttribute(link, Atoms.hrefAttr, 'added.css')
      ..appendChild(doc.byId('p'), link);
    expect(doc.missingSheets().map((sheet) => sheet.href), ['added.css']);
    arena.detach(link);
    expect(doc.missingSheets(), isEmpty);
  });

  test('an import in a sheet at a web address follows that address', () {
    final files = {
      'https://cdn.example/a/main.css':
          '@import "/root.css"; @import url(../up.css); @import "same.css";',
    };
    final doc = parsed(
      '<link rel="stylesheet" href="https://cdn.example/a/main.css">',
      files,
    );
    expect(
      doc.missingSheets().map((sheet) => sheet.href),
      unorderedEquals([
        'https://cdn.example/root.css',
        'https://cdn.example/up.css',
        'https://cdn.example/a/same.css',
      ]),
    );
  });

  test('time spent in style and layout is counted', () {
    final doc = parsed('<p>some text</p>', {})..applyStyles();
    doc.pump(300, 200);
    expect(doc.layoutMicros, greaterThan(0));
    var painted = 0;
    doc.onFirstPaint = () => painted++;
    doc.markPainted();
    doc.markPainted();
    expect(painted, 1);
    expect(doc.paintCount, 2);
  });
}
