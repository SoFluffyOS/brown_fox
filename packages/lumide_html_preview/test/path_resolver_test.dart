import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  const resolver = PathResolver('/site/index.html');

  test('a file URL naming a host resolves to its path instead of throwing', () {
    expect(
      resolver.resolve('file://server/share/a.png'),
      '/site/share/a.png',
    );
  });

  test('a percent sign that starts no escape stays in the path', () {
    expect(resolver.resolve('img/100%.png'), '/site/img/100%.png');
    expect(resolver.resolve('a%2Gb%C3%A9.png'), '/site/a%2Gb\u00e9.png');
  });

  test('a data address keeps a bare percent sign and decodes bytes', () {
    final svg = decodeDataUri('data:image/svg+xml,<svg width="100%"/>%3E');
    expect(utf8.decode(svg ?? []), '<svg width="100%"/>>');
    expect(decodeDataUri('data:text/plain,%FF%00'), [0xFF, 0x00]);
  });
}
