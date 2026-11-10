import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// The bottom margin of a box's last child collapses through a box with a
// min-height that does not make it taller than what it holds; one that
// does takes the margin's place, the margin dropped, as Chrome lays them
// out (probe t554). The margin was kept inside every box with a
// min-height (mkdocs' footer, a Bootstrap column with `min-height: 1px`,
// 16px too tall).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a last margin collapses through a min-height that does not bind', () {
    String box(String id, String minimum) =>
        '<div id="$id" style="min-height:$minimum">'
        '<p style="margin:0 0 16px;height:24px"></p></div>'
        '<div id="$id-after" style="height:4px"></div>';
    final doc = layoutHtml(
      '<!DOCTYPE html><body style="margin:0">'
      '${box('a', '1px')}'
      '${box('b', '30px')}'
      '${box('c', '100px')}'
      '${box('d', '50%')}',
    );
    String at(String id) =>
        '${doc.boxOf(id).height}/${doc.boxOf('$id-after').y - doc.boxOf(id).y}';
    expect(
      [
        for (final id in ['a', 'b', 'c', 'd']) at(id),
      ],
      ['24.0/40.0', '30.0/30.0', '100.0/100.0', '24.0/40.0'],
    );
  });
}
