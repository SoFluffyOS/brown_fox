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
// Chrome: `vertical-align: middle` moves that box, and the picture stands
// on the box's baseline, as a picture in a middle-aligned span does. Julia
// Evans' blog puts a star between its menu items so; Chrome's menu line is
// 22.94px with line-height 20px, where the picture centred on itself kept
// it at 20 here. Chrome's heights were measured with the fonts this
// recording names.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a generated picture aligned middle stands on its box\'s baseline', () {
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
    document.loadString(
      '<!doctype html><style>body{margin:0}ul{margin:0;padding:0;'
      'font:700 16px/20px Montserrat,sans-serif;text-transform:uppercase}'
      'li{display:inline}'
      '#g li + li:before{content:url(star.svg);padding:0 .5em 0 .25em;'
      'vertical-align:middle}</style>'
      '<ul id="g"><li id="first">Favorites</li> <li>TIL</li></ul>'
      '<ul id="s"><li>Favorites</li> <li><span style="vertical-align:middle">'
      '<img src="star.svg"></span>TIL</li></ul>',
    );
    document.pump(1280, 800);
    addTearDown(document.dispose);
    double height(String id) =>
        document.layout.borderBoxInDocument(document.byId(id)).height;
    expect(height('g'), closeTo(22.94, 0.02));
    expect(height('s'), closeTo(22.94, 0.02));
    // The text stands 1.7px below the line's top, the picture's line
    // reaching above it and below.
    final text = ClientRects(document.layout).offsetBox(document.byId('first'));
    expect(text?.top, closeTo(1.7, 0.02));
  });
}
