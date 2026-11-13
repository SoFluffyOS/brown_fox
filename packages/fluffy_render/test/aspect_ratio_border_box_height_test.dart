import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A replaced box of auto width under `box-sizing: border-box` and an
// `aspect-ratio` without `auto` takes the width its set height, or the
// min / max height it is held to, gives its border box through the ratio,
// as Chrome sizes it (probe t1087): a 40px tall canvas at 2/1 is 80 wide,
// padding and borders included. With `auto` the ratio is the content
// box's: 24px inside gives 48 plus 16.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const box = 'box-sizing:border-box;padding:5px;border:3px solid';

  double widthOf(String style) {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '<canvas id="a" style="$box;$style"></canvas>',
    );
    return doc.boxOf('a').width;
  }

  test('a set height gives the border box its width through the ratio', () {
    expect(widthOf('aspect-ratio:2/1;height:40px'), 80);
    expect(widthOf('aspect-ratio:3/1;height:40px'), 120);
  });

  test('a max-height holds the border box to the ratio too', () {
    expect(widthOf('aspect-ratio:2/1;max-height:40px'), 80);
  });

  test('an auto ratio stays the content box', () {
    expect(widthOf('aspect-ratio:auto 2/1;height:40px'), 64);
  });
}
