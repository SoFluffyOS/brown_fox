import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Container query units in a grid's track sizes measure the grid's
/// container, as they do in any other length (basecamp's calendar rows).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a track size in container units measures the container', () {
    final page = layoutHtml(
      '<div style="container-type:inline-size;width:500px">'
      '<div style="display:grid;grid-auto-rows:calc(100 * calc(100cqi / 1000));'
      'grid-template-columns:10cqi"><div id="a"></div></div></div>',
    );
    // The first pass guesses the container's size; the next takes it.
    page.pump(800, 600);
    expect(page.boxOf('a').height, 50);
    expect(page.boxOf('a').width, 50);
  });
}
