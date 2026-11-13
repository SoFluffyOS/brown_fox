import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A <q> is drawn between quotation marks, which Chrome's user-agent sheet
// puts in its ::before and ::after (`content: open-quote` and
// `close-quote`). The engine's sheet had no such rule, so every quote was
// two marks narrower than Chrome's: on stripe.com a testimonial that wraps
// in Chrome fitted on one line.
void main() {
  /// How far the rects of `#q` reach across: Chrome lists the marks and the
  /// text of a plain `<q>` apart.
  double widthOf(String html) {
    final doc = layoutHtml(html);
    final rects = ClientRects(doc.layout).of(doc.byId('q'));
    return rects.reduce((a, b) => a.expandToInclude(b)).width;
  }

  test('a q is as wide as its text and two quotation marks', () {
    expect(
      widthOf(
        '<!DOCTYPE html><p style="font:10px/10px Ahem"><q id="q">ab</q></p>',
      ),
      closeTo(40, 0.01),
    );
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="font:10px/10px Ahem"><q id="q">ab</q></p>',
    );
    final widths = [
      for (final rect in ClientRects(doc.layout).of(doc.byId('q')))
        rect.width.roundToDouble(),
    ];
    expect(widths, [10, 20, 10]);
  });

  test('quotes: none leaves the marks out', () {
    expect(
      widthOf(
        '<!DOCTYPE html><p style="font:10px/10px Ahem">'
        '<q id="q" style="quotes:none">ab</q></p>',
      ),
      closeTo(20, 0.01),
    );
  });
}
