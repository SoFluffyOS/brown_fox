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
}
