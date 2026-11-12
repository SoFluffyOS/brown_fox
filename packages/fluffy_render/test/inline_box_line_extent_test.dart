import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An inline box takes its line height box in its line whatever its
/// `vertical-align`: its padding, border and margins paint around its text
/// but do not make the line taller, as in Chrome, also when it is raised or
/// lowered as a box of its own.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const aligns = [
    'baseline',
    'middle',
    'sub',
    'super',
    '6px',
    '-6px',
    '50%',
  ];

  // The height of the line holding a 10px span in 16px text on 20px lines.
  double lineOf(String align, String paint, {String more = ''}) {
    final page = layoutHtml(
      '<!DOCTYPE html><div id=d style="font:16px/20px Ahem">x<span id=s '
      'style="font-size:10px;vertical-align:$align;$paint;$more">ab</span>x'
      '</div>',
    );
    return page.boxOf('d').height;
  }

  const painted =
      'padding:12px 2px;border:3px solid black;margin:9px 0;background:#fc0';
  const plain = 'color:black';

  for (final align in aligns) {
    test('a padded box aligned by $align takes its line height', () {
      expect(lineOf(align, painted), closeTo(lineOf(align, plain), 0.01));
    });
  }

  test('a taller line height counts, its padding does not', () {
    for (final align in ['sub', '6px']) {
      final height = lineOf(align, painted, more: 'line-height:30px');
      final plainHeight = lineOf(align, plain, more: 'line-height:30px');
      expect(height, closeTo(plainHeight, 0.01), reason: align);
    }
  });
}
