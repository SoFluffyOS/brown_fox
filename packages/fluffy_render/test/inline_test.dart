import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const spacer = '<div id="a"><img width="1" height="5"></div>';

  test('quirks mode: a line of only images ignores the text strut', () {
    final doc = layoutHtml(spacer);
    expect(doc.rect('a')[3], 5);
  });

  test('quirks mode: a break ending a line of images does not lift it', () {
    // Ahem stands 8px above the baseline and 2px below: the image line
    // stays 45px and the empty line after it is the strut's 10px, as in
    // Chrome, where the break would hang 2px below the image otherwise.
    final doc = layoutHtml(
      '<div id="a" style="font:10px Ahem"><img width="1" height="45">'
      '<br><br></div>'
      '<div id="b" style="font:10px Ahem"><br><img width="1" height="45">'
      '</div>',
    );
    expect(doc.rect('a')[3], 55);
    expect(doc.rect('b')[3], 55);
  });

  test('quirks mode: the empty line a break leaves is in the font of the '
      'box the break is in, not of the text after it', () {
    // The image line is 18px, the empty line the 10px of the div's font,
    // the line of the 5px text 5px.
    final doc = layoutHtml(
      '<div id="a" style="font:10px Ahem"><img width="1" height="18">'
      '<br><br><span style="font:5px Ahem">x</span></div>',
    );
    expect(doc.rect('a')[3], 33);
  });

  test('standards mode: the strut keeps the line at least one text line', () {
    final doc = layoutHtml('<!DOCTYPE html>$spacer');
    expect(doc.rect('a')[3], greaterThan(5));
  });

  test('an image inside a link does not take the link underline', () async {
    final px = await renderPixels(
      layoutHtml(
        '<a href="#" style="color:#00f"><img width="40" height="30"></a>',
        css: 'a { text-decoration: underline } img { display: inline-block }',
        width: 100,
        height: 60,
      ),
      width: 100,
      height: 60,
    );
    expect(px.at(20, 31), 0xFFFFFFFF);
  });

  test('a slash followed by a letter is not a line break opportunity', () {
    // Ahem glyphs are one em wide, so the 130px line holds 13 of them.
    final joined = layoutHtml(
      '<p id="a" style="margin:0;font:10px Ahem">aaaa @bbbb/cccc dddd</p>',
      width: 130,
    );
    expect(joined.rect('a')[3], 30);
    final spaced = layoutHtml(
      '<p id="a" style="margin:0;font:10px Ahem">aaaa @bbbb/ cccc dddd</p>',
      width: 130,
    );
    expect(spaced.rect('a')[3], 20);
  });

  test('vertical-align: super and sub move text off the baseline', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="margin:0;font:30px Ahem">a'
      '<span id="s" style="vertical-align:super">c</span>'
      '<span id="d" style="vertical-align:sub">d</span>'
      '<span id="l" style="vertical-align:5px">e</span></p>',
    );
    final raised = doc.boxOf('s').y;
    // Chrome raises super by a third of the parent's font size plus one,
    // and lowers sub by a fifth plus one.
    expect(doc.boxOf('d').y - raised, closeTo(11 + 7, 0.01));
    expect(doc.boxOf('l').y - raised, closeTo(11 - 5, 0.01));
  });

  group('smaller text in a block with a numeric line-height', () {
    // Ahem at 16px with line-height 1 makes a 16px strut, 13 above the
    // baseline and 3 below. Small text, 13.33px with a 13.33px line height,
    // is 11 + 3 tall rounded, so its leading of -0.67 puts 10 above and
    // 3.33 below: the line is 16.33 tall, as in Chrome.
    const block =
        '<p id="p" style="margin:0;font-size:16px;line-height:1;width:40px">';
    for (final dart in [true, false]) {
      final path = switch (dart) {
        true => 'lines worked out in Dart',
        false => 'native paragraphs',
      };
      FluffyDocument page(String html) {
        final document = FluffyDocument(
          fonts: FontResolver(
            sansSerif: 'Ahem',
            monospace: 'Ahem',
            serif: 'Ahem',
          ),
        );
        document.extraSheets.add('body { margin: 0 }');
        document.layout.plainLines.enabled = dart;
        document.loadString(html);
        document.pump(400, 600);
        return document;
      }

      test('standards mode: each line is as tall as the strut ($path)', () {
        final one = page('<!DOCTYPE html>$block<small>x</small></p>');
        expect(one.boxOf('p').height, 16 + 21 / 64);
        final three = page(
          '<!DOCTYPE html>$block<small>aa bb cc</small></p>',
        );
        expect(three.boxOf('p').height, 3 * (16 + 21 / 64));
      });

      test("quirks mode: text of the block's own font brings the strut in "
          '($path)', () {
        final alone = page('$block<small>x</small></p>');
        expect(alone.boxOf('p').height, 13 + 21 / 64);
        final mixed = page('${block}x<small>x</small></p>');
        expect(mixed.boxOf('p').height, 16 + 21 / 64);
      });
    }
  });

  group('vertical-align: middle', () {
    // Ahem's x-height is 0.8 em: 8px at 10px, and the middle of a box sits
    // 4px above the baseline.
    test('centres an inline box by its line height, its text overflowing', () {
      final doc = layoutHtml(
        '<!DOCTYPE html><p id="p" style="margin:0;font-size:10px;'
        'line-height:10px">x<span style="font-size:20px;'
        'vertical-align:middle">y</span></p>',
      );
      // A 10px box centred 4px above a baseline 8px down reaches 1px above
      // the strut, where its text alone would make the line 13px, as in
      // Chrome.
      expect(doc.boxOf('p').height, 11);
    });
  });

  test('a variation selector in the text after an inline box leaves the '
      'character in the box drawn', () {
    final doc = layoutHtml(
      '<div style="font:10px/10px Ahem"><span id="a">a<span id="x">b</span>'
      '\uFE0E</span></div>',
    );
    final rects = ClientRects(doc.layout);
    expect(rects.of(doc.byId('x')).single.width, closeTo(10, 0.01));
    final whole = rects
        .of(doc.byId('a'))
        .reduce((left, right) => left.expandToInclude(right));
    expect(whole.width, closeTo(20, 0.01));
  });
}
