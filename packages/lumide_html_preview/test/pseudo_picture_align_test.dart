import 'dart:convert';
import 'dart:io';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Every picture as big as the star of Julia Evans' blog, 18.88 by 17.955.
final class _Stars extends ReplacedSizes {
  const _Stars();

  @override
  ReplacedBox? measure(DocumentArena arena, int node, ComputedStyle style) {
    final generated =
        arena.isPseudo(node) &&
        arena.atoms.resolve(style.rawAtom(Prop.content)).startsWith('url(');
    if (generated || arena.tagAtom[node] == Atoms.img) {
      return (width: 18.88, height: 17.955, ratio: true);
    }
    return super.measure(arena, node, style);
  }
}

// A `::before` that shows a picture is an inline box holding the picture in
// Chrome, the picture on the baseline of the line inside it, whatever its
// vertical-align: Chrome lays it out as it lays out a span of that
// alignment holding the picture (probe t320, every keyword, a length and
// a font size of its own). Here only `middle` was; `top`, `bottom`,
// `text-top`, `text-bottom`, `sub` and a larger font placed the picture as
// an `<img>`, the line 20px tall where Chrome's is 22.94 to 25.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a generated picture stands as a picture in a span of its style', () {
    final recording = File('tool/fonts/fontconfig.txt.gz');
    if (!Platform.isLinux || !recording.existsSync()) {
      markTestSkipped('no recording of this machine\'s fontconfig');
      return;
    }
    final fonts = SystemFonts.recorded(
      utf8.decode(gzip.decode(recording.readAsBytesSync())),
    );
    final document = FluffyDocument(
      fonts: FontResolver()..usePlatformFonts(fonts),
      replacedSizes: const _Stars(),
    );
    const styles = {
      'top': 'vertical-align:top',
      'bottom': 'vertical-align:bottom',
      'texttop': 'vertical-align:text-top',
      'textbottom': 'vertical-align:text-bottom',
      'sub': 'vertical-align:sub',
      'super': 'vertical-align:super',
      'length': 'vertical-align:5px',
      'middle': 'vertical-align:middle',
      'big': 'font-size:30px',
      'baseline': 'vertical-align:baseline',
    };
    final css = StringBuffer(
      'body{margin:0}ul{margin:0 0 6px;padding:0;'
      'font:700 16px/20px Montserrat,sans-serif}li{display:inline}',
    );
    final html = StringBuffer();
    styles.forEach((name, style) {
      css.write('#p$name li + li:before{content:url(star.svg);$style}');
      html
        ..write('<ul id="p$name"><li id="pt$name">Fav</li> <li>TIL</li></ul>')
        ..write(
          '<ul id="s$name"><li id="st$name">Fav</li> <li>'
          '<span style="$style"><img src="star.svg"></span>TIL</li></ul>',
        );
    });
    document.loadString('<!doctype html><style>$css</style>$html');
    document.pump(1280, 2000);
    addTearDown(document.dispose);
    final rects = ClientRects(document.layout);
    double height(String id) =>
        document.layout.borderBoxInDocument(document.byId(id)).height;
    double textBelowTop(String text, String line) =>
        (rects.offsetBox(document.byId(text))?.top ?? -1) -
        document.layout.borderBoxInDocument(document.byId(line)).top;
    for (final name in styles.keys) {
      expect(height('p$name'), closeTo(height('s$name'), 0.01), reason: name);
      expect(
        textBelowTop('pt$name', 'p$name'),
        closeTo(textBelowTop('st$name', 's$name'), 0.01),
        reason: name,
      );
    }
  });
}
