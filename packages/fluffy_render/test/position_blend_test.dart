import 'package:fluffy_render/src/animation/position_blend.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PositionBlend', () {
    test('blends lengths and percentages axis by axis', () {
      expect(PositionBlend.blend('0px 0px', '10px 20px', 0.5), '5px 10px');
      expect(PositionBlend.blend('0% 0%', '100% 50%', 0.5), '50% 25%');
    });

    test('reads keywords as the percentages they stand for', () {
      expect(PositionBlend.blend('left top', 'right bottom', 0.25), '25% 25%');
      expect(PositionBlend.blend('center', '100% 0%', 0.5), '75% 25%');
      expect(PositionBlend.blend('top', 'bottom', 0.5), '50% 50%');
      expect(PositionBlend.blend('top left', 'bottom right', 1), '100% 100%');
    });

    test('reads the edge offsets of three and four words', () {
      expect(
        PositionBlend.blend('right 10px bottom 20px', 'left 0px top 0px', 0),
        'calc(100% - 10px) calc(100% - 20px)',
      );
      expect(
        PositionBlend.blend('left 10px top', '0px 0px', 0.5),
        'calc(0% + 5px) 0%',
      );
    });

    test('mixes a percentage with a length as calc() does', () {
      expect(
        PositionBlend.blend('0% 0%', '10px 20px', 0.5),
        'calc(0% + 5px) calc(0% + 10px)',
      );
      expect(PositionBlend.blend('0px 0px', '100% 50%', 0.5), '50% 25%');
      expect(PositionBlend.blend('0 0', '10px 20px', 0.5), '5px 10px');
      expect(
        PositionBlend.blend('50% 0px', '10px 0px', 0.5),
        'calc(25% + 5px) 0px',
      );
    });

    test('blends each layer, the shorter list repeating', () {
      expect(
        PositionBlend.blend('0px 0px, 10px 10px', '20px 0px, 10px 30px', 0.5),
        '10px 0px, 10px 20px',
      );
      expect(
        PositionBlend.blend('0px 0px', '20px 0px, 10px 30px', 0.5),
        '10px 0px, 5px 15px',
      );
    });

    test('an unwritten position is the start of the box', () {
      expect(PositionBlend.blend(null, '100% 100%', 0.5), '50% 50%');
    });

    test('words that need the font or the viewport do not blend', () {
      expect(PositionBlend.blend('0px 0px', '1em 0px', 0.5), isNull);
      expect(PositionBlend.blend('0px 0px', '1vw 0px', 0.5), isNull);
      expect(PositionBlend.blend('0px 0px', 'wat', 0.5), isNull);
    });

    test('names the axes that move', () {
      expect(PositionBlend.differing('0px 0px', '10px 0px'), {'x'});
      expect(PositionBlend.differing('0px 0px', '0px 10px'), {'y'});
      expect(PositionBlend.differing('0% 0%', 'left top'), isEmpty);
      expect(PositionBlend.differing('0px 0px', '10px 10px'), {'x', 'y'});
      expect(PositionBlend.differing('0px 0px', 'wat'), {'x', 'y'});
    });
  });

  group('PositionBlend.blendAxis', () {
    test('moves one axis and leaves the other as it is given', () {
      expect(
        PositionBlend.blendAxis('0px 0px', '10px 20px', 0.5, 'x', '0px 20px'),
        '5px 20px',
      );
      expect(
        PositionBlend.blendAxis('0px 0px', '10px 20px', 0.5, 'y', '5px 20px'),
        '5px 10px',
      );
    });

    test('takes the other axis from the end when none is given', () {
      expect(
        PositionBlend.blendAxis('0px 0px', '10px 20px', 0.5, 'x', null),
        '5px 20px',
      );
    });

    test('blends the layers of the axis', () {
      expect(
        PositionBlend.blendAxis(
          '0px 0px, 10px 10px',
          '20px 0px, 30px 10px',
          0.5,
          'x',
          '0px 0px, 10px 10px',
        ),
        '10px 0px, 20px 10px',
      );
    });
  });
}
