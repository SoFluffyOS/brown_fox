import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

// A family a font list names after its first loads when a character of the
// page's text is one it may draw, as Chrome opens a font of the list only
// for a character the fonts before it lack. A system font list ending in
// Noto Color Emoji loaded the 10.5 MB color emoji font for every page that
// set it, emoji or none, and the text engine keeps every font it is given.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The size of each fixture file, as the text engine would hold it.
  int sizeOf(String path) => switch (path) {
    '/f/NotoColorEmoji.ttf' => 10500,
    _ => 400,
  };

  ({FontResolver fonts, List<String> loaded, SystemFontLoader loader})
  platform() {
    final loaded = <String>[];
    final loader = SystemFontLoader(
      read: (path) => Uint8List(sizeOf(path)),
      register: (bytes, family) => loaded.add(family),
    );
    final fonts = FontResolver()
      ..usePlatformFonts(
        PlatformFonts(FontconfigCatalog(fixtureSnapshot()), loader),
      );
    return (fonts: fonts, loaded: loaded, loader: loader);
  }

  FluffyDocument page(FontResolver fonts, String list, String text) {
    final document = FluffyDocument(fonts: fonts)
      ..loadString(
        '<!DOCTYPE html><body style="margin:0;font-family:$list">'
        '<p>$text</p><p><b>$text</b></p>',
      )
      ..pump(400, 600);
    addTearDown(document.dispose);
    return document;
  }

  const list = "'Liberation Sans', 'Noto Color Emoji', sans-serif";

  test('text without emoji leaves the emoji font of its list unloaded', () {
    final (:fonts, :loaded, :loader) = platform();
    page(fonts, list, 'Plain words, 1 2 3 # *');
    expect(loaded.toSet(), {'LiberationSans'});
    expect(loader.loadedBytes, 2 * 400);
  });

  test('an emoji loads the emoji font its list names', () {
    final (:fonts, :loaded, :loader) = platform();
    page(fonts, list, 'Smile \u{1F600}');
    expect(loaded.toSet(), {'LiberationSans', 'NotoColorEmoji'});
    expect(loader.loadedBytes, 2 * 400 + 10500);
  });

  test('a character the page font has loads the emoji font when a '
      'variation selector asks for its emoji form', () {
    // Chrome draws ☀️ in color although DejaVu Sans has a ☀ of its own.
    final (:fonts, :loaded, loader: _) = platform();
    page(fonts, "'DejaVu Sans'", 'Sun ☀');
    expect(loaded.toSet(), {'DejaVuSans'});
    page(fonts, "'DejaVu Sans'", 'Sun ☀️');
    expect(loaded.toSet(), {'DejaVuSans', 'NotoColorEmoji'});
  });

  test('a letter the first family lacks loads the next that has it', () {
    final (:fonts, :loaded, loader: _) = platform();
    page(fonts, "Ubuntu, 'Liberation Sans', sans-serif", 'Latin');
    expect(loaded.toSet(), {'Ubuntu'});
    page(fonts, "Ubuntu, 'Liberation Sans', sans-serif", 'IPA ɐ');
    expect(loaded.toSet(), {'Ubuntu', 'LiberationSans'});
  });

  test('a family after a web font loads with its first character', () {
    final (:fonts, :loaded, loader: _) = platform();
    fonts.alias('Brand', 'fx_Brand');
    page(fonts, "Brand, 'Liberation Sans', 'Noto Color Emoji'", 'Words');
    expect(loaded.toSet(), {'LiberationSans'});
  });
}
