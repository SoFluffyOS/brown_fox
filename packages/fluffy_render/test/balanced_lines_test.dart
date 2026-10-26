import 'dart:ui' as ui;

import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ({InlineRun run, List<ui.LineMetrics> lines}) laidOut(String css) {
    final doc = layoutHtml(
      '<p id="p">aaa bbb ccc ddd eee</p>',
      css: 'p { margin: 0; width: 160px; font: 10px/10px sans-serif; $css }',
    );
    final run = doc.layout.store.runs[doc.byId('p')]?.first;
    if (run == null) throw StateError('no run');
    final lines = doc.layout.inline.paragraphFor(run).computeLineMetrics();
    return (run: run, lines: lines);
  }

  test('text-wrap: balance evens out the lines and keeps their number', () {
    final greedy = laidOut('');
    expect(greedy.lines.map((line) => line.width.round()), [150, 30]);
    final balanced = laidOut('text-wrap: balance');
    expect(balanced.lines.map((line) => line.width.round()), [110, 70]);
    expect(balanced.run.height, greedy.run.height);
    expect(balanced.run.x, greedy.run.x);
  });

  test('balanced lines sit where text-align puts them in the full width', () {
    final centred = laidOut('text-wrap: balance; text-align: center');
    expect(centred.run.layoutWidth.round(), 110);
    expect(centred.run.x.round(), 25);
    final right = laidOut('text-wrap: balance; text-align: right');
    expect(right.run.x.round(), 50);
  });

  test('a paragraph of more lines than Chrome balances is left as it is', () {
    final doc = layoutHtml(
      '<p id="p">${List.filled(15, 'aaa bbb').join(' ')}</p>',
      css:
          'p { margin: 0; width: 80px; font: 10px/10px sans-serif; '
          'text-wrap: balance }',
    );
    final run = doc.layout.store.runs[doc.byId('p')]?.first;
    expect(run?.balanced, isFalse);
  });
}
