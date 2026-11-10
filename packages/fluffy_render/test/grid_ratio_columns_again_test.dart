import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item whose width follows its height through `aspect-ratio`
// asks the columns again once the rows are sized: as tall as its row,
// it needs that height times its ratio across, and the columns are sized
// again for it (css-grid 12.1, step 3), as Chrome lays them out. The
// column a box already fills keeps its size and the one nothing sized
// takes the rest; sized once, the space was shared by both (sda's tool
// cards, a cover image with `aspect-ratio: 1` across both columns).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a box sized by its ratio asks the columns again', () {
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0;font:10px/10px Ahem">'
      '<div style="width:200px;display:grid;'
      'grid-template-columns:auto auto;gap:10px">'
      '<div id="cover" style="grid-column:1/3;width:100%;aspect-ratio:1">'
      '</div><div id="text">ab</div></div>'
      '<div style="width:200px;display:grid;'
      'grid-template-columns:auto auto;gap:10px">'
      '<div style="grid-column:1/3;width:100%;height:20px"></div>'
      '<div id="plain">ab</div></div>'
      '<div style="width:300px;height:200px;display:grid;'
      'justify-items:center">'
      '<div id="capped" style="width:100%;max-width:50px;aspect-ratio:2">'
      '</div></div>',
    );
    expect(doc.boxOf('cover').width, 200);
    expect(doc.boxOf('text').width, 20);
    // Without a ratio the free room is shared: (200 - 10 - 20) / 2 more.
    expect(doc.boxOf('plain').width, 20 + 85);
    // What it asks stays within its max-width: the column keeps the
    // grid's 300px, the box centred in it (nextjs' feature canvases).
    expect(doc.boxOf('capped').x, (300 - 50) / 2);
  });
}
