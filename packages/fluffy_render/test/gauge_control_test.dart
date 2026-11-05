import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ranges, progress bars and meters laid out and drawn as Chrome's theme on
/// Linux draws them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a progress bar is ten ems by one and a meter five, lowered a fifth '
      'of an em; a range is 129 by 16 with 2px margins and no padding', () {
    final document = layoutHtml(
      '<!DOCTYPE html><p style="margin:0;font:10px/20px Ahem">'
      '<progress id="p"></progress><meter id="m"></meter>'
      '<input id="r" type="range"></p>',
    );
    final progress = document.boxOf('p');
    final meter = document.boxOf('m');
    final range = document.boxOf('r');
    expect([progress.width, progress.height], [100, 10]);
    expect([meter.width, meter.height], [50, 10]);
    expect([range.width, range.height], [129, 16]);
    expect(range.x, 152);
  });

  test('a meter is green, yellow or red by how good its value is', () {
    GaugeFill fill(String attributes) {
      final document = layoutHtml('<meter id="m" $attributes></meter>');
      return MeterGauge.of(document.arena, document.byId('m'));
    }

    expect(fill('value="0.5"').region, GaugeRegion.optimum);
    const bands = 'min="0" max="100" low="30" high="70" optimum="90"';
    expect(fill('$bands value="80"').region, GaugeRegion.optimum);
    expect(fill('$bands value="50"').region, GaugeRegion.suboptimum);
    expect(fill('$bands value="10"').region, GaugeRegion.evenLessGood);
    expect(fill('$bands value="10"').fraction, closeTo(0.1, 1e-9));
  });

  test('a progress bar fills with the accent up to its value, a range up '
      'to its thumb', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>*{position:absolute;margin:0;left:0}</style>'
      '<progress value="0.3" style="top:0;width:100px;height:16px">'
      '</progress><input type="range" value="25" style="top:20px">',
      width: 140,
      height: 40,
    );
    final pixels = await renderPixels(document, width: 140, height: 40);
    // The groove is 8px through the middle; its edge is translucent grey.
    expect(pixels.at(20, 8), 0xFF0075FF);
    expect(pixels.at(40, 8), 0xFFEFEFEF);
    expect(pixels.at(29, 3), 0xFFFFFFFF);
    // The 16px thumb stands a quarter of the way along 113px: 28 to 44.
    expect(pixels.at(36, 28), 0xFF0075FF);
    expect(pixels.at(20, 28), 0xFF0075FF);
    expect(pixels.at(60, 28), 0xFFEFEFEF);
  });

  test('a range in an accent the page chose keeps its light groove in a '
      'dark scheme, as Chrome draws it', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><input type="range" value="0" style="position:absolute;'
      'margin:0;left:10px;top:10px;color-scheme:dark;accent-color:#c00">'
      '<input type="range" value="0" style="position:absolute;margin:0;'
      'left:10px;top:40px;color-scheme:dark">',
      width: 200,
      height: 70,
    );
    final pixels = await renderPixels(document, width: 200, height: 70);
    // Halfway along the groove, past the thumb at its start.
    expect(pixels.at(80, 18), 0xFFEFEFEF);
    expect(pixels.at(80, 48), 0xFF3B3B3B);
  });
}
