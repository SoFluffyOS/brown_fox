import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

// `ch` is the advance of `0` in the first font of the element's list, so
// measuring it loads that family alone. Resolving the whole list loaded
// every family after it as well: starlight's system font list loaded
// Liberation Sans and Noto Color Emoji while it was first styled, before
// its script ran, and its peak memory rose from 360 MB to 390 MB.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('measuring ch loads the first family of the list alone', () {
    final loaded = <String>[];
    final fonts = FontResolver()
      ..usePlatformFonts(
        PlatformFonts(
          FontconfigCatalog(fixtureSnapshot()),
          SystemFontLoader(
            read: (path) => Uint8List(16),
            register: (bytes, family) => loaded.add(family),
          ),
        ),
      );
    final document = FluffyDocument(fonts: fonts)
      ..loadString(
        '<!DOCTYPE html><body style="margin:0;font-family:Ubuntu, Arial, '
        'sans-serif">'
        '<div style="width:10ch;height:1px"></div>'
        '<div style="width:20ch;height:1px;font-weight:bold"></div>',
      )
      ..pump(400, 600);
    addTearDown(document.dispose);
    expect(document.styles.readsZeroAdvance, isTrue);
    expect(loaded.toSet(), {'Ubuntu'});
  });
}
