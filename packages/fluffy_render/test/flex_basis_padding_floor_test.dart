import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A flex base size is a content-box size and never less than nothing: an
/// item whose border-box flex basis or size is smaller than its padding
/// starts from its padding, as Chrome shares out the free space (probe
/// t1160 d).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<double> sizes(String container, List<String> items, {bool row = true}) {
    final doc = layoutHtml(
      '<!doctype html><style>body{margin:0}</style>'
      '<div style="display:flex;$container">'
      '${[for (var i = 0; i < items.length; i++) '<div id="i$i" style="${items[i]}"></div>'].join()}'
      '</div>',
    );
    return [
      for (var i = 0; i < items.length; i++)
        switch (row) {
          true => doc.layout.borderBoxInDocument(doc.byId('i$i')).width,
          false => doc.layout.borderBoxInDocument(doc.byId('i$i')).height,
        },
    ];
  }

  test('a border-box basis of 0 starts from its padding', () {
    final widths = sizes('width:400px', [
      'flex:1 1 0;padding:0 50px',
      'flex:1 1 0',
      'flex:1 1 0;box-sizing:border-box;padding:0 50px',
    ]);
    expect(widths[0], closeTo(166.67, 0.01));
    expect(widths[1], closeTo(66.67, 0.01));
    expect(widths[2], closeTo(166.67, 0.01));
  });

  test('a border-box width below its padding, and a column', () {
    final widths = sizes('width:300px', [
      'flex:1 1 auto;width:10px;box-sizing:border-box;padding:0 40px',
      'flex:1 1 auto;width:10px',
    ]);
    // Bases 80 and 10: 210 shared out.
    expect(widths[0], closeTo(185, 0.01));
    expect(widths[1], closeTo(115, 0.01));
    final heights = sizes(
      'flex-direction:column;height:300px',
      [
        'flex:1 1 0;box-sizing:border-box;padding:30px 0',
        'flex:1 1 0',
      ],
      row: false,
    );
    expect(heights[0], closeTo(180, 0.01));
    expect(heights[1], closeTo(120, 0.01));
  });
}
