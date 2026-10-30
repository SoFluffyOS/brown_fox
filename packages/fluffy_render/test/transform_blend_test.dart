import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart' hide HitTester;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('transitions between 3D transforms', () {
    void step(FluffyDocument doc, double ms) {
      doc.animations.tick(ms);
      doc.pump(400, 300);
    }

    String transformAt(String from, String to) {
      final doc = layoutHtml(
        '<div id="a">x</div>',
        css:
            '@keyframes turn { from { transform: $from } to { transform: $to } }'
            '#a { animation: turn 1s linear forwards }',
      );
      step(doc, 0);
      step(doc, 500);
      doc
        ..commitAnimations()
        ..pump(400, 300);
      final style = doc.styles.styleOf(doc.byId('a'));
      return doc.arena.atoms.resolve(style.rawAtom(Prop.transform));
    }

    test('rotations about different axes blend along a great arc', () {
      final text = transformAt('rotateX(90deg)', 'rotateY(90deg)');
      final matrix = TransformMatrix.parse(text);
      // Halfway between quarter turns about x and about y.
      final expected = TransformMatrix.parse(
        'rotate3d(1, 1, 0, 70.5288deg)',
      );
      for (var index = 0; index < 16; index++) {
        expect(matrix.storage[index], closeTo(expected.storage[index], 1e-3));
      }
    });

    test('lists that do not line up blend as matrices', () {
      final text = transformAt('translateZ(0px)', 'rotate(90deg) scale(2)');
      final matrix = TransformMatrix.parse(text);
      // Half a quarter turn at one and a half times the size.
      final expected = TransformMatrix.parse('rotate(45deg) scale(1.5)');
      for (var index = 0; index < 16; index++) {
        expect(matrix.storage[index], closeTo(expected.storage[index], 1e-3));
      }
    });

    test('a turn about one axis keeps counting past a full turn', () {
      final text = transformAt('rotateY(0deg)', 'rotateY(720deg)');
      expect(text, contains('360'));
    });
  });
}
