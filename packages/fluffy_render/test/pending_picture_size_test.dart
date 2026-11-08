import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A picture that has not loaded yet (a lazy one far from the view) and
// whose attributes give one size has nothing yet for the other: Chrome
// lays it out 0 wide under a height attribute and 0 tall under a width
// one, not as a square (ghpricing's lazy testimonial logos, 60px wide
// where Chrome has 0). The sizes are headless Chrome's.
void main() {
  (double, double) sizeOf(String picture) {
    final doc = layoutHtml(
      '<!DOCTYPE html>$picture',
      css: 'body { margin: 0 } img { display: block }',
    );
    return (doc.boxOf('i').width, doc.boxOf('i').height);
  }

  test('a height attribute alone', () {
    expect(sizeOf('<img id="i" src="p.svg" height="60">'), (0, 60));
  });

  test('a width attribute alone', () {
    expect(sizeOf('<img id="i" src="p.svg" width="80">'), (80, 0));
  });
}
