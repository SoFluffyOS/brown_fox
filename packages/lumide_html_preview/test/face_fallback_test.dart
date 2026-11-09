import 'dart:io';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

// Chrome matches the weight and style a text asks for against every
// `@font-face` of its family, loaded or not. When the face it matches
// fails, the text goes to the next family of its list, never to another
// face of the same family: recipetineats' heading asks Raleway 800, whose
// face is never loaded, and Chrome draws it in the sans-serif after it,
// two lines wide, where the Raleway 700 face drew it on one here. A weight
// with no face of its own still takes the nearest face that loads.
void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_face_fallback');
    for (final name in ['bold', 'sub', 'dup', 'late']) {
      File(p.join(directory.path, '$name.woff2')).writeAsBytesSync(
        File('test/fixtures/jetbrains-mono-cyrillic.woff2').readAsBytesSync(),
      );
    }
  });

  tearDown(() => directory.deleteSync(recursive: true));

  test('a face that failed sends its text to the next family', () async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    session.reload(
      '<!DOCTYPE html><html><head><style>'
      '@font-face { font-family: Probe; font-weight: 700; '
      'src: url(bold.woff2) }'
      '@font-face { font-family: Probe; font-weight: 800; '
      'src: url(missing.woff2) }'
      '@font-face { font-family: Probe; font-weight: 700; font-style: italic; '
      'src: url(missing-italic.woff2) }'
      '@font-face { font-family: Solo; font-weight: 700; '
      'src: url(bold.woff2) }'
      '@font-face { font-family: Var; font-weight: 200 700; '
      'src: url(bold.woff2) }'
      '@font-face { font-family: Var; font-weight: 700; '
      'src: url(missing-var.woff2) }'
      'span { display: inline-block; font-size: 20px; line-height: 30px }'
      '</style></head><body>'
      '<span id="bold" style="font: 700 20px Probe, serif">жжжж</span><br>'
      '<span id="heavy" style="font: 800 20px Probe, serif">жжжж</span><br>'
      '<span id="black" style="font: 900 20px Probe, serif">жжжж</span><br>'
      '<span id="italic" style="font: italic 700 20px Probe, serif">жжжж'
      '</span><br>'
      '<span id="solo" style="font: 800 20px Solo, serif">жжжж</span><br>'
      '<span id="var" style="font: 700 20px Var, serif">жжжж</span>'
      '</body></html>',
    );
    double width(String id) => session.document.layout
        .borderBoxInDocument(session.document.byId(id))
        .width;
    session.document.pump(400, 300);
    for (var tries = 0; tries < 100; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      session.document.pump(400, 300);
      if (width('bold') < 60) break;
    }
    // The missing files have failed by now too.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    session.document.pump(400, 300);
    // The web font is 0.6em wide a letter, Ahem an em.
    expect(width('bold'), lessThan(60));
    expect(width('heavy'), 80, reason: 'its own face failed');
    expect(width('black'), 80, reason: 'it matches the failed 800 face');
    expect(width('italic'), 80, reason: 'its own italic face failed');
    expect(width('solo'), lessThan(60), reason: 'no face of its own');
    // css-tricks: a variable face for 200 to 700 that loads and a 700 face
    // that does not; the weight is still drawn by the family.
    expect(width('var'), lessThan(60), reason: 'a face alike loaded');
    session.dispose();
  });

  Future<double Function(String id)> open(String faces, String body) async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: p.join(directory.path, 'index.html'),
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    );
    addTearDown(session.dispose);
    session.reload(
      '<!DOCTYPE html><html><head><style>$faces'
      'span { display: inline-block; line-height: 30px }'
      '</style></head><body>$body</body></html>',
    );
    double width(String id) => session.document.layout
        .borderBoxInDocument(session.document.byId(id))
        .width;
    session.document.pump(400, 300);
    for (var tries = 0; tries < 20; tries++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      session.document.pump(400, 300);
    }
    return width;
  }

  test('a unicode-range subset that fails keeps its family', () async {
    // Google Fonts serves a family as a rule per script; a subset that
    // fails is a fallback of the family's main face, not the face itself.
    final width = await open(
      '@font-face { font-family: Split; src: url(sub.woff2); '
          'unicode-range: U+0000-00FF, U+0400-04FF }'
          '@font-face { font-family: Split; src: url(missing-greek.woff2); '
          'unicode-range: U+0370-03FF }',
      '<span id="split" style="font: 20px Split, serif">жжжж</span>',
    );
    expect(width('split'), lessThan(60));
  });

  test('a face declared twice keeps its family when one of the two loads, '
      'however often the other is given up on', () async {
    // The second rule is optional and nothing preloads it: it is given up
    // on when the page first needs it and again when its file comes.
    final width = await open(
      '@font-face { font-family: Twice; src: url(dup.woff2) }'
          '@font-face { font-family: Twice; src: url(late.woff2); '
          'font-display: optional }',
      '<span id="twice" style="font: 20px Twice, serif">жжжж</span>',
    );
    expect(width('twice'), lessThan(60));
  });

  test('text whose every family was dropped is set in the standard font, '
      'as Chrome sets it', () async {
    final width = await open(
      '@font-face { font-family: Gone; src: url(missing-gone.woff2) }',
      '<span id="gone" style="font: 20px Gone">жжжж</span>',
    );
    // The standard font of the test is Ahem, an em a letter.
    expect(width('gone'), 80);
  });
}
