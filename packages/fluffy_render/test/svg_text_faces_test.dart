import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_test_support/fluffy_test_support.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

void main() {
  test('svg text sets emoji in the color emoji font, as the page sets '
      'them', () {
    final fonts = PlatformFonts(
      FontconfigCatalog(fixtureSnapshot()),
      SystemFontLoader(read: (path) => Uint8List(16), register: (_, _) {}),
    );
    final resolver = FontResolver()..usePlatformFonts(fonts);
    final doc = StyledDocument(
      '<p id="p" style="font-family: Liberation Sans">x</p>',
    );
    final style = doc.engine.styleOf(doc.byId('p'));
    final styler = resolver.svg.stylerFor(doc.arena.atoms);
    const text = 'ok \u{1F600}!';
    styler.prepareText(text, style);
    final faces = styler.faces(text, style);
    expect(faces, hasLength(1));
    expect((faces.single.start, faces.single.end), (3, 5));
    expect(styler.faces('ok', style), isEmpty);
  });
}
