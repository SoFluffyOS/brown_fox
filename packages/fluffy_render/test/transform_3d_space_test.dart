import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Pixels> render(String html) async {
  final doc = layoutHtml(html, width: 200, height: 100);
  return renderPixels(doc, width: 200, height: 100);
}

const red = 0xFFFF0000;
const blue = 0xFF0000FF;
const white = 0xFFFFFFFF;

/// A 100 by 60 box with its left edge at 50 and its top at 20.
const place = 'margin:20px 0 0 50px;width:100px;height:60px';
const fill = 'width:100px;height:60px';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a parent\'s perspective makes a turned child\'s near edge taller',
    () async {
      // Seen from 200px away, rotateY(45deg) brings the left edge 35px nearer:
      // it shows 73px tall at x 57, the right edge 51px tall at 130.
      final px = await render(
        '<div style="$place;perspective:200px">'
        '<div style="$fill;background:#ff0000;transform:rotateY(45deg)"></div>'
        '</div>',
      );
      expect(px.at(62, 17), red);
      expect(px.at(62, 83), red);
      expect(px.at(126, 22), white);
      expect(px.at(126, 50), red);
    },
  );

  test(
    'perspective-origin moves the point the children are seen from',
    () async {
      // From the parent's left edge the turned box spans 68 to 122.
      final px = await render(
        '<div style="$place;perspective:200px;perspective-origin:left">'
        '<div style="$fill;background:#ff0000;transform:rotateY(45deg)"></div>'
        '</div>',
      );
      expect(px.at(62, 50), white);
      expect(px.at(72, 50), red);
      expect(px.at(118, 50), red);
      expect(px.at(126, 50), white);
    },
  );

  test('preserve-3d adds a child\'s turn to its parent\'s', () async {
    // Two eighth turns about y make a quarter turn: the child is edge on.
    final px = await render(
      '<div style="$place;transform:rotateY(45deg);transform-style:preserve-3d">'
      '<div style="$fill;background:#ff0000;transform:rotateY(45deg)"></div>'
      '</div>',
    );
    expect(px.at(100, 50), white);
  });

  test('clipping overflow flattens a preserve-3d parent', () async {
    final px = await render(
      '<div style="$place;transform:rotateY(45deg);transform-style:preserve-3d;'
      'overflow:hidden">'
      '<div style="$fill;background:#ff0000;transform:rotateY(45deg)"></div>'
      '</div>',
    );
    expect(px.at(100, 50), red);
  });

  test('a hidden back face is not drawn', () async {
    final hidden = await render(
      '<div style="$place;background:#ff0000;transform:rotateY(180deg);'
      'backface-visibility:hidden"></div>',
    );
    expect(hidden.at(100, 50), white);
    final shown = await render(
      '<div style="$place;background:#ff0000;transform:rotateY(180deg)"></div>',
    );
    expect(shown.at(100, 50), red);
  });

  String card(String turn) =>
      '<div style="$place;perspective:400px">'
      '<div style="$fill;position:relative;transform-style:preserve-3d;'
      'transform:$turn">'
      '<div style="position:absolute;inset:0;background:#ff0000;'
      'backface-visibility:hidden"></div>'
      '<div style="position:absolute;inset:0;background:#0000ff;'
      'backface-visibility:hidden;transform:rotateY(180deg)"></div>'
      '</div></div>';

  test('a card shows its front face, then its back once flipped', () async {
    final front = await render(card('none'));
    expect(front.at(100, 50), red);
    final back = await render(card('rotateY(180deg)'));
    expect(back.at(100, 50), blue);
  });
}
