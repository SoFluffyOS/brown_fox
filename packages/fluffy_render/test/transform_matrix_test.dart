import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

void expectMatrix(TransformMatrix actual, TransformMatrix expected) {
  for (var index = 0; index < 16; index++) {
    expect(
      actual.storage[index],
      closeTo(expected.storage[index], 1e-6),
      reason: 'element $index of $actual',
    );
  }
}

TransformList list(String text) => switch (TransformList.parse(text)) {
  final parsed? => parsed,
  null => throw ArgumentError(text),
};

void main() {
  test('rotateY turns x towards the viewer\'s back', () {
    final matrix = TransformMatrix.rotation(0, 1, 0, 90);
    final (x, y, z, w) = matrix.map(1, 0, 0, 1);
    expect(x, closeTo(0, 1e-12));
    expect(y, closeTo(0, 1e-12));
    expect(z, closeTo(-1, 1e-12));
    expect(w, 1);
  });

  test('rotate3d about a skewed axis matches the CSS formula', () {
    // rotate3d(1, 1, 0, 180deg) swaps x and y and turns z round.
    final matrix = TransformMatrix.rotation(1, 1, 0, 180);
    final (x, y, z, _) = matrix.map(1, 0, 0, 1);
    expect(x, closeTo(0, 1e-9));
    expect(y, closeTo(1, 1e-9));
    expect(z, closeTo(0, 1e-9));
    final (_, _, depth, _) = matrix.map(0, 0, 1, 1);
    expect(depth, closeTo(-1, 1e-9));
  });

  test('the inverse undoes a perspective transform', () {
    final matrix = TransformMatrix.parse(
      'translate3d(10px, 20px, 30px) perspective(400px) rotateX(30deg) '
      'rotateY(-20deg) scale3d(2, 1, 0.5)',
    );
    final inverse = matrix.inverse();
    expect(inverse, isNotNull);
    if (inverse == null) return;
    expectMatrix(matrix.multiply(inverse), TransformMatrix.identity());
  });

  test('a point drawn through a perspective is found back on its plane', () {
    final matrix = TransformMatrix.parse(
      'perspective(200px) rotateY(45deg) translate(-50px, -30px)',
    );
    final (screenX, screenY) = matrix.apply(20, 10);
    final inverse = matrix.inverse();
    if (inverse == null) return fail('singular');
    final local = inverse.projectPoint(screenX, screenY);
    expect(local, isNotNull);
    if (local == null) return;
    expect(local.$1, closeTo(20, 1e-6));
    expect(local.$2, closeTo(10, 1e-6));
  });

  test('a turned plane shows its back past a quarter turn', () {
    expect(TransformMatrix.rotation(0, 1, 0, 180).showsBack, isTrue);
    expect(TransformMatrix.rotation(1, 0, 0, 120).showsBack, isTrue);
    expect(TransformMatrix.rotation(0, 1, 0, 80).showsBack, isFalse);
    expect(TransformMatrix.rotation(0, 0, 1, 180).showsBack, isFalse);
  });

  test('flattening drops depth and keeps the plane', () {
    final flat = TransformMatrix.parse('rotateY(60deg)').flattened();
    final (x, _, z, _) = flat.map(10, 0, 0, 1);
    expect(x, closeTo(5, 1e-9));
    expect(z, 0);
    expect(flat.is2D, isTrue);
  });

  group('matrix blending', () {
    test('a decomposed matrix composes back to itself', () {
      for (final text in [
        'rotate(30deg) scale(2, 3) skewX(10deg) translate(5px, 6px)',
        'scale(-1, 1) rotate(10deg)',
        'perspective(300px) translate3d(1px, 2px, 3px) rotate3d(1, 2, 3, 40deg) '
            'scale3d(1, 2, 0.5)',
        'rotateX(120deg) skew(5deg, 10deg) scale3d(-1, 1, 1)',
      ]) {
        final matrix = TransformMatrix.parse(text);
        final blended = MatrixBlend.blend(matrix, matrix, 0.3);
        expect(blended, isNotNull, reason: text);
        if (blended == null) continue;
        // Decomposition divides by the last element, which leaves the
        // transform as it was.
        final weight = matrix.storage[15];
        expectMatrix(
          blended,
          TransformMatrix.fromList([
            for (final value in matrix.storage) value / weight,
          ]),
        );
      }
    });

    test('2D matrices turn the short way round', () {
      final blended = MatrixBlend.blend(
        TransformMatrix.parse('rotate(10deg)'),
        TransformMatrix.parse('rotate(350deg)'),
        0.5,
      );
      if (blended == null) return fail('no blend');
      expectMatrix(blended, TransformMatrix.identity());
    });

    test('3D matrices blend their rotations along a great arc', () {
      final blended = MatrixBlend.blend(
        TransformMatrix.parse('rotateX(90deg)'),
        TransformMatrix.parse('rotateY(90deg)'),
        0.5,
      );
      if (blended == null) return fail('no blend');
      expectMatrix(
        blended,
        TransformMatrix.parse('rotate3d(1, 1, 0, 70.528779deg)'),
      );
    });
  });

  group('transform list blending', () {
    TransformMatrix at(String from, String to, double t) => TransformList.lerp(
      list(from),
      list(to),
      t,
    ).toMatrix(width: 100, height: 50);

    test('a shorter list that lines up is padded with identities', () {
      final blended = TransformList.lerp(
        list('translateX(10px)'),
        list('translateX(50px) rotate(270deg)'),
        0.5,
      );
      expect(blended.tail, isNull);
      expect(blended.functions.map((function) => function.name), [
        'translatex',
        'rotate',
      ]);
      expectMatrix(
        blended.toMatrix(width: 0, height: 0),
        TransformMatrix.parse('translateX(30px) rotate(135deg)'),
      );
    });

    test('functions with a common primitive blend as it', () {
      expectMatrix(
        at('translateX(10px)', 'translate3d(30px, 20px, 40px)', 0.5),
        TransformMatrix.parse('translate3d(20px, 10px, 20px)'),
      );
      expectMatrix(
        at('scale(2)', 'scaleZ(3)', 0.5),
        TransformMatrix.parse('scale3d(1.5, 1.5, 2)'),
      );
      expectMatrix(
        at('rotate(0deg)', 'rotateZ(1turn)', 0.25),
        TransformMatrix.parse('rotate(90deg)'),
      );
    });

    test('lists that part ways blend the rest as matrices, with the box', () {
      expectMatrix(
        at('translate(0, 0) rotate(0deg)', 'translate(100%, 0) scale(3)', 0.5),
        TransformMatrix.parse('translate(50px, 0) scale(2)'),
      );
    });

    test('perspective blends through its inverse distance', () {
      expectMatrix(
        at('perspective(none)', 'perspective(100px)', 0.5),
        TransformMatrix.parse('perspective(200px)'),
      );
    });

    test('a blend that needs the box is not written out', () {
      final blended = TransformList.lerp(
        list('translateY(50%)'),
        list('rotate(90deg)'),
        0.5,
      );
      expect(blended.toCss(), isNull);
      final fixed = TransformList.lerp(
        list('translateY(10px)'),
        list('rotate(90deg)'),
        0.5,
      );
      expect(fixed.toCss(), startsWith('matrix('));
    });
  });
}
