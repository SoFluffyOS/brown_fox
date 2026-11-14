import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Flex items whose shrink factors add up to less than 1 take only that
/// share of the overflow, as they take that share of free space when they
/// grow, and as Chrome shrinks them (probe t1162 e / f).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> widths(List<String> items) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}</style>'
      '<div style="display:flex;width:300px">'
      '${[for (var i = 0; i < items.length; i++) '<div id="i$i" style="min-width:0;${items[i]}"></div>'].join()}'
      '</div>',
    );
    return [
      for (var i = 0; i < items.length; i++)
        doc.layout.borderBoxInDocument(doc.byId('i$i')).width,
    ];
  }

  test('factors adding up to less than 1 shrink by that share', () {
    // 100 too wide: 0.2 of it.
    expect(widths(['flex:0 0.1 200px', 'flex:0 0.1 200px']), [
      closeTo(190, 0.01),
      closeTo(190, 0.01),
    ]);
    expect(widths(['flex:0 0.3 200px', 'flex:0 0.3 200px']), [
      closeTo(170, 0.01),
      closeTo(170, 0.01),
    ]);
    // 150 too wide: 0.5 of it, by the scaled factors, 2 : 1.
    expect(widths(['flex:0 0.25 300px', 'flex:0 0.25 150px']), [
      closeTo(250, 0.01),
      closeTo(125, 0.01),
    ]);
  });

  test('factors adding up to 1 or more shrink all the way', () {
    expect(widths(['flex:0 0.5 200px', 'flex:0 0.5 200px']), [
      closeTo(150, 0.01),
      closeTo(150, 0.01),
    ]);
    expect(widths(['flex:0 2 200px', 'flex:0 2 200px']), [
      closeTo(150, 0.01),
      closeTo(150, 0.01),
    ]);
  });
}
