import 'package:fluffy_css/fluffy_css.dart';
import 'package:test/test.dart';

bool holds(String query, {double width = 500, double height = 300}) =>
    MediaCondition.parse(query).matches(
      MediaEnvironment(width: width, height: height),
    );

void main() {
  group('media range syntax', () {
    test('a feature on the left of a comparison', () {
      expect(holds('(width >= 500px)'), isTrue);
      expect(holds('(width > 500px)'), isFalse);
      expect(holds('(height < 400px)'), isTrue);
    });

    test('a value on the left flips the comparison', () {
      expect(holds('(400px < width)'), isTrue);
      expect(holds('(500px < width)'), isFalse);
    });

    test('two bounds around the feature', () {
      expect(holds('(400px <= width <= 600px)'), isTrue);
      expect(holds('(600px <= width <= 800px)'), isFalse);
      expect(holds('(400px < width < 500px)'), isFalse);
    });

    test('aspect-ratio compares width over height', () {
      expect(holds('(aspect-ratio > 1)'), isTrue);
      expect(holds('(aspect-ratio < 16/9)'), isTrue);
      expect(holds('(aspect-ratio >= 2)'), isFalse);
    });
  });
}
