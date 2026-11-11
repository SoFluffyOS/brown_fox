import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A paragraph split between columns keeps `orphans` lines at the foot of a
// column and `widows` at the head of the next, as Chrome breaks it: the
// break goes where both hold, else earlier while orphans still hold, and
// the columns are at least as tall as the smallest piece the paragraph can
// be cut into. Each case is one paragraph of 20px lines in 3 columns.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The lines in each column and the columns' height.
  String columns(int lines, String style) {
    final body = [
      for (var line = 1; line <= lines; line++)
        '<i id="l$line" class="m"></i>line',
    ].join('<br>');
    final doc = layoutHtml(
      '<!DOCTYPE html><div id="c" style="$style"><p>$body</p></div>',
      css:
          'body { margin: 0 } #c { columns: 3; column-gap: 20px; '
          'width: 620px; font: 10px/20px Ahem } p { margin: 0 } '
          '.m { display: inline-block; width: 1px; height: 1px }',
    );
    final counts = [0, 0, 0];
    for (var line = 1; line <= lines; line++) {
      counts[(doc.boxOf('l$line').x / 213.33).round()]++;
    }
    return '${counts.join(' ')} / ${doc.boxOf('c').height}';
  }

  test('the defaults keep two lines on each side', () {
    expect(columns(7, ''), '3 2 2 / 60.0');
  });

  test('orphans and widows of one let every column fill', () {
    expect(columns(7, 'orphans:1;widows:1'), '3 3 1 / 60.0');
  });

  test('more widows take lines from the column before', () {
    expect(columns(5, 'orphans:1;widows:4'), '1 4 0 / 80.0');
    expect(columns(4, 'orphans:1;widows:3'), '1 3 0 / 60.0');
  });

  test('orphans the columns cannot hold make them taller', () {
    expect(columns(5, 'orphans:4;widows:4'), '4 1 0 / 80.0');
    expect(columns(3, 'orphans:4'), '3 0 0 / 60.0');
  });

  test('widows that would break orphans are let go', () {
    expect(columns(7, 'orphans:3;widows:3'), '3 3 1 / 60.0');
  });
}
