import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A multi-column container of a set height holds no more than that height
// in each column; what does not fit in its columns goes on in more columns
// past its edge, as wide and as far apart, as Chrome lays them out. 3
// columns 193.33px wide, 20px apart; paragraphs of one 20px line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String paragraphs(int count) => [
    for (var index = 1; index <= count; index++) '<p id="p$index">x</p>',
  ].join();

  FluffyDocument layout(String inner, {String style = ''}) => layoutHtml(
    '<!DOCTYPE html><div id="c" style="$style">$inner</div>',
    css:
        'body { margin: 0 } #c { columns: 3; column-gap: 20px; '
        'width: 620px; height: 40px; font: 10px/20px Ahem } '
        'p { margin: 0; break-inside: avoid }',
  );

  test('balanced columns no taller than the box, the rest past it', () {
    final doc = layout(paragraphs(12));
    expect(doc.boxOf('p3').x, closeTo(213.33, 0.01));
    expect(doc.boxOf('p3').y, 0);
    expect(doc.boxOf('p7').x, closeTo(640, 0.01));
    expect(doc.boxOf('p12').x, closeTo(1066.67, 0.01));
    expect(doc.boxOf('p12').y, 20);
    expect(doc.boxOf('c').height, 40);
  });

  test('filled columns go on past the box', () {
    final doc = layout(paragraphs(12), style: 'column-fill: auto');
    expect(doc.boxOf('p7').x, closeTo(640, 0.01));
    expect(doc.boxOf('p7').y, 0);
    expect(doc.boxOf('p11').x, closeTo(1066.67, 0.01));
  });

  test('right to left, the extra columns go on leftwards', () {
    final doc = layout(paragraphs(8), style: 'direction: rtl');
    expect(doc.boxOf('p1').x, closeTo(426.67, 0.01));
    expect(doc.boxOf('p7').x, closeTo(-213.33, 0.01));
  });

  test('a max-height caps the columns too', () {
    final doc = layout(
      paragraphs(8),
      style: 'height: auto; max-height: 40px',
    );
    expect(doc.boxOf('p7').x, closeTo(640, 0.01));
    expect(doc.boxOf('c').height, 40);
  });

  test('rules stand between the columns past the box, cut off by a scroll '
      'container', () async {
    Future<int> ruleAt(String style) async {
      final doc = layout(
        paragraphs(12),
        style: 'column-rule: 2px solid red; color: transparent; $style',
      );
      final px = await renderPixels(doc, width: 800, height: 60);
      return px.at(629, 10);
    }

    expect(await ruleAt(''), 0xFFFF0000);
    expect(await ruleAt('overflow: clip'), 0xFFFF0000);
    expect(await ruleAt('overflow: hidden'), 0xFFFFFFFF);
  });
}
