import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A right float wider than its box stands against the box's right edge and
/// overflows to the left, as Chrome places it (probes t900 b3, t907 k).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a right float wider than its box overflows to the left', () {
    final laid = layoutHtml(
      '<div style="width:300px">'
      '<div id="r" style="float:right;width:400px;height:20px"></div>'
      '<div id="l" style="float:left;width:400px;height:20px"></div></div>',
    );
    final r = laid.boxOf('r');
    final l = laid.boxOf('l');
    expect((r.x, r.y), (-100, 0));
    expect((l.x, l.y), (0, 20));
  });
}
