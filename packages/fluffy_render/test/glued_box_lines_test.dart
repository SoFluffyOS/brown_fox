import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A raised inline element, which the text engine sets as a box of its own,
// wraps with the text it touches where no break stands between them, as
// Chrome lays both out as one text (geometry checked against headless
// Chrome on the same markup in a sans-serif font).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a reference wraps with the number before it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div style="width:120px">aaaa 3.13.7<sup id="s">[3]</sup> bb</div>',
    );
    final sup = doc.rect('s');
    // On the second line, after the number, not starting it.
    expect(sup[0], closeTo(60, 0.01));
    expect(sup[1], greaterThan(15));
  });

  test('a word after a raised box wraps with it', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div style="width:80px">word <sup id="s">x</sup>tail more</div>',
    );
    final sup = doc.rect('s');
    expect(sup[0], 0);
    expect(sup[1], greaterThan(15));
  });

  test('a word glued to a box that starts its line and does not fit '
      'overflows the line whole, as one word does', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/20px Ahem">'
      '<div id="d" style="width:60px">word<span id="s" '
      'style="vertical-align:middle">mid</span>tail more</div>',
    );
    final span = doc.rect('s');
    // After word on the first line, and more alone on the second.
    expect(span[0], closeTo(40, 0.01));
    expect(span[1], lessThan(15));
    expect(doc.rect('d')[3], lessThan(45));
  });
}
