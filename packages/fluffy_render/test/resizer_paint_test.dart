import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a text area draws Chrome\'s resizer in its corner, unless resize '
      'is none', () async {
    final document = layoutHtml(
      '<!DOCTYPE html><style>textarea{position:absolute;top:0;margin:0;'
      'width:40px;height:30px;padding:0}</style>'
      '<textarea style="left:0"></textarea>'
      '<textarea style="left:50px;resize:none"></textarea>',
      width: 100,
      height: 40,
    );
    final pixels = await renderPixels(document, width: 100, height: 40);
    // The inner corner is at (41, 31): the long stroke runs from (38, 22)
    // to (32, 28), the short one from (38, 26) to (36, 28).
    for (final (x, y) in [(38, 22), (35, 25), (32, 28), (38, 26), (36, 28)]) {
      expect(pixels.at(x, y), 0xFF666666, reason: '($x, $y)');
    }
    expect(pixels.at(35, 22), 0xFFFFFFFF);
    expect(pixels.at(88, 22), 0xFFFFFFFF);
  });
}
