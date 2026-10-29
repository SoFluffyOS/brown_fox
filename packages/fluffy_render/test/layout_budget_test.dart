import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

String rows(int count) => [
  for (var row = 0; row < count; row++)
    '<div class="row"><p>row $row</p></div>',
].join();

void main() {
  const css = '.row { height: 20px } p { margin: 0 }';

  test('a pass that has laid out all it may stops and says so', () {
    final stops = <BudgetExceeded>[];
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..onBudget = stops.add;
    doc.extraSheets.add('html { font-size: 10px } body { margin: 0 } $css');
    doc.loadString(rows(500));
    doc.layout.blockAllowance = 100;
    doc.pump(400, 600);
    expect(doc.layout.blocksLaidOut, lessThanOrEqualTo(100));
    expect(doc.layout.passStopped, isTrue);
    expect(stops, hasLength(1));
    expect(stops.single.budget, 'layout boxes');
    expect(stops.single.limit, 100);
  });

  test('a page far smaller than the allowance is laid out whole', () {
    final stops = <BudgetExceeded>[];
    final doc = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    )..onBudget = stops.add;
    doc.extraSheets.add('html { font-size: 10px } body { margin: 0 } $css');
    doc.loadString(rows(500));
    doc.pump(400, 600);
    expect(doc.layout.passStopped, isFalse);
    expect(stops, isEmpty);
    expect(doc.layout.documentHeight, 500 * 20);
  });

  test('the default allowance leaves a wide margin over a real pass', () {
    final doc = layoutHtml(rows(500), css: css);
    final laidOut = doc.layout.blocksLaidOut;
    final allowance = PageLimits.layoutBlocksPerNode * doc.arena.length;
    expect(laidOut * 4, lessThan(allowance));
  });
}
