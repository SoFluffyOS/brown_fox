import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// Chrome's user-agent sheet pads a button along its line and across it
// (`padding-inline: 6px; padding-block: 1px`), so a button in vertical
// text is its horizontal self turned: 6px above and below its label, 1px
// on its left and right. The engine's sheet gave the physical sides, so
// the writing-modes test page's buttons stood 35x46 where Chrome's are
// 25x56.
void main() {
  (double, double) sizeOf(String control) {
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="writing-mode:vertical-rl;height:300px;'
      'margin:0;font:10px/10px Ahem">$control</p>',
    );
    final box = ClientRects(doc.layout).of(doc.byId('c')).single;
    return (box.width, box.height);
  }

  test('a button in vertical text', () {
    // 20px of label down the line, 10px across it; 2px borders.
    expect(sizeOf('<button id="c" style="font:10px/10px Ahem">ab</button>'), (
      16.0,
      36.0,
    ));
  });

  test('a button in horizontal text keeps its padding', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><p style="margin:0;font:10px/10px Ahem">'
      '<button id="c" style="font:10px/10px Ahem">ab</button></p>',
    );
    final box = ClientRects(doc.layout).of(doc.byId('c')).single;
    expect((box.width, box.height), (36.0, 16.0));
  });
}
