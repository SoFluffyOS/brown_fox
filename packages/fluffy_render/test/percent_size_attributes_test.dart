import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The `width` and `height` attributes of an embedded element map to its
// CSS width and height, a percentage among them, as Chrome reads them: an
// <iframe width="100%"> is as wide as its container. The engine read the
// attributes as pixels only and took the iframe's 300px default for a
// percentage: MDN's live samples stood 334px wide where Chrome's fill
// their 721px column.
void main() {
  double widthOf(String html) {
    final doc = layoutHtml(
      '<!DOCTYPE html><div style="width:400px">$html</div>',
    );
    return doc.boxOf('e').width;
  }

  test(
    'an iframe with a percentage width fills that much of its container',
    () {
      expect(
        widthOf(
          '<iframe id="e" width="100%" height="150" '
          'style="display:block;border:0"></iframe>',
        ),
        400,
      );
      expect(
        widthOf('<iframe id="e" width="50%" style="border:0"></iframe>'),
        200,
      );
    },
  );

  test('an embed and a picture take a percentage width too', () {
    expect(widthOf('<embed id="e" width="25%" height="10">'), 100);
    expect(widthOf('<img id="e" width="25%" height="10" alt="">'), 100);
  });

  test('a width in pixels still sizes it as before', () {
    expect(
      widthOf('<iframe id="e" width="120" style="border:0"></iframe>'),
      120,
    );
  });
}
