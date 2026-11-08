import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A <q> is drawn between quotation marks, which Chrome's user-agent sheet
// puts in its ::before and ::after (`content: open-quote` and
// `close-quote`). The engine's sheet had no such rule, so every quote was
// two marks narrower than Chrome's: on stripe.com a testimonial that wraps
// in Chrome fitted on one line.
void main() {
  test('a q is as wide as its text and two quotation marks', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="font:10px/10px Ahem"><q id="q">ab</q></p>',
    );
    expect(
      ClientRects(doc.layout).of(doc.byId('q')).single.width,
      closeTo(40, 0.01),
    );
  });

  test('quotes: none leaves the marks out', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="font:10px/10px Ahem">'
      '<q id="q" style="quotes:none">ab</q></p>',
    );
    expect(
      ClientRects(doc.layout).of(doc.byId('q')).single.width,
      closeTo(20, 0.01),
    );
  });
}
