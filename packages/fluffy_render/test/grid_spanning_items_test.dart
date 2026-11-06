import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Items spanning several auto tracks size them as the grid algorithm does
/// (css-grid-1, 11.5.3), as Chrome sizes them (checked with
/// tool/line_probe.sh, page gridspan).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String cell(String id, String row, int height) =>
      '<div id="$id" style="grid-row:$row;grid-column:1;height:${height}px">'
      '</div>';

  test('items of one span count size the tracks together, each track '
      'taking the most any needs', () {
    final page = layoutHtml(
      '<div id="g" style="display:grid;grid-template-rows:auto auto auto '
      'auto">${cell('a', '1/3', 100)}${cell('b', '2/4', 60)}</div>',
    );
    expect(page.boxOf('g').height, 130);
    expect(page.boxOf('b').y, 50);
  });

  test('an item spanning tracks bounded by items of their own shares its '
      'space equally once they are full', () {
    final page = layoutHtml(
      '<div id="g" style="display:grid;grid-template-rows:auto auto auto">'
      '${cell('a', '1', 8)}${cell('b', '1/3', 30)}${cell('c', '1/4', 300)}'
      '${cell('d', '3', 8)}</div>',
    );
    // Rows 8, 22 and 8 hold the shorter items; the 262 left is shared.
    expect(page.boxOf('d').y, closeTo(8 + 22 + 262 * 2 / 3, 0.01));
  });
}
