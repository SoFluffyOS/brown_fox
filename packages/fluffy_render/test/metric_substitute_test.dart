import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fontconfig_fixture.dart';

// A font the system lacks is replaced by one of its metric class only when
// fontconfig's own match for its name is of that class, as Skia's
// fontconfig port takes it: on a machine where fontconfig matches "MS
// Gothic" to the proportional Noto Sans CJK JP, Chrome drops the name and
// takes the next family of the list, where the engine took the installed
// Noto Sans Mono CJK JP for it.
(FontResolver, FontconfigSnapshot) _resolver(Map<String, String> matches) {
  final snapshot = fixtureSnapshot()..matches.addAll(matches);
  final fonts = PlatformFonts(
    FontconfigCatalog(snapshot),
    SystemFontLoader(read: (path) => Uint8List(16), register: (_, _) {}),
  );
  return (FontResolver()..usePlatformFonts(fonts), snapshot);
}

void main() {
  test('a missing name fontconfig matches to a font of its class', () {
    final (resolver, _) = _resolver({
      FontconfigSnapshot.namePattern('Arial'):
          '/f/LiberationSans-Regular.ttf\t0\n',
    });
    expect(resolver.resolve('Arial, serif').family, 'LiberationSans');
  });

  test('a missing name fontconfig matches to a font of another class is '
      'dropped', () {
    final (resolver, _) = _resolver({
      FontconfigSnapshot.namePattern('Arial'): '/f/DejaVuSans.ttf\t0\n',
    });
    expect(resolver.resolve('Arial, serif').family, 'LiberationSerif');
  });

  test('without fontconfig\'s answer the class stands in as before', () {
    final (resolver, _) = _resolver(const {});
    expect(resolver.resolve('Arial, serif').family, 'LiberationSans');
  });

  test('the patterns asked are the missing names of a class with an '
      'installed font', () {
    final patterns = FontconfigCatalog.substitutionPatterns(fixtureFaces);
    expect(patterns, contains(FontconfigSnapshot.namePattern('arial')));
    expect(
      patterns,
      isNot(contains(FontconfigSnapshot.namePattern('liberation sans'))),
    );
  });

  test('a page draws a dropped name in the next family of its list', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final loaded = <String>[];
    final snapshot = fixtureSnapshot()
      ..matches[FontconfigSnapshot.namePattern('Arial')] =
          '/f/DejaVuSans.ttf\t0\n';
    final document =
        FluffyDocument(
          fonts: FontResolver()
            ..usePlatformFonts(
              PlatformFonts(
                FontconfigCatalog(snapshot),
                SystemFontLoader(
                  read: (path) => Uint8List(16),
                  register: (bytes, family) => loaded.add(family),
                ),
              ),
            ),
        )..loadString(
          '<!DOCTYPE html><body style="font-family:Arial, serif">text</body>',
        );
    addTearDown(document.dispose);
    document.pump(400, 300);
    expect(loaded, contains('LiberationSerif'));
    expect(loaded, isNot(contains('LiberationSans')));
  });
}
