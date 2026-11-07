import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ({InlineRun run, List<double> widths, List<double> lefts}) laidOut(
    String html,
    String css,
  ) {
    final doc = layoutHtml(
      '<p id="p">$html</p>',
      css: 'p { margin: 0; font: 10px/10px sans-serif; $css }',
    );
    final run = doc.layout.store.runs[doc.byId('p')]?.first;
    if (run == null) throw StateError('no run');
    final lines = doc.layout.inline.paragraphFor(run).computeLineMetrics();
    return (
      run: run,
      widths: [for (final line in lines) line.width.roundToDouble()],
      lefts: [for (final line in lines) (run.x + line.left).roundToDouble()],
    );
  }

  group('text-wrap: pretty', () {
    const words = 'aaa bbb ccc ddd eee fff gg';

    test('moves words down so the last line holds more than one', () {
      final greedy = laidOut(words, 'width: 110px');
      expect(greedy.widths, [110, 110, 20]);
      final pretty = laidOut(words, 'width: 110px; text-wrap: pretty');
      expect(pretty.widths, [110, 70, 60]);
      expect(pretty.run.height, greedy.run.height);
    });

    test('leaves lines whose last holds two words', () {
      final pretty = laidOut(
        'aaa bbb ccc ddd eee fff g h',
        'width: 110px; text-wrap: pretty',
      );
      expect(pretty.widths, [110, 110, 30]);
    });

    test('leaves a last line a third of the width or longer', () {
      final pretty = laidOut(
        'aaa bbb ccc ddd eee fff gggg',
        'width: 110px; text-wrap: pretty',
      );
      expect(pretty.widths, [110, 110, 40]);
    });

    test('breaks each paragraph a line break ends on its own', () {
      final pretty = laidOut(
        '$words<br>$words',
        'width: 110px; text-wrap: pretty',
      );
      expect(pretty.widths, [110, 70, 60, 110, 70, 60]);
    });

    test('keeps the place text-align gives each line', () {
      final pretty = laidOut(
        words,
        'width: 110px; text-wrap: pretty; text-align: right',
      );
      expect(pretty.lefts, [0, 40, 50]);
    });
  });

  group('text-wrap: balance', () {
    test('breaks a paragraph of a few lines as Chrome scores them', () {
      final balanced = laidOut(
        'aaa bbb ccc ddd eee',
        'width: 160px; text-wrap: balance',
      );
      expect(balanced.widths, [110, 70]);
      expect(balanced.run.scoreBalanced, isTrue);
      expect(balanced.run.balanced, isFalse);
    });

    test('scores the last line as the others', () {
      final balanced = laidOut(
        'aaa bbbbbbbb c dddd',
        'width: 140px; text-wrap: balance',
      );
      expect(balanced.widths, [120, 60]);
    });
  });
}
