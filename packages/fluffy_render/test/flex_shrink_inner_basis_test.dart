import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Flex items shrink in proportion to their flex base sizes inside padding
/// and border, as Chrome shrinks them (checked with tool/line_probe.sh,
/// page flexshrink).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('padding takes no share of the shrinking', () {
    final page = layoutHtml(
      '<div style="display:flex;width:600px;gap:20px">'
      '<div id="a" style="width:100%;box-sizing:border-box;height:10px"></div>'
      '<div id="b" style="width:100%;box-sizing:border-box;height:10px;'
      'padding:0 100px"></div></div>',
    );
    // Base sizes 600 and 600 over 580: 620 to take back, shared 600 to 400
    // by the sizes inside the padding.
    expect(page.boxOf('a').width, 228);
    expect(page.boxOf('b').width, 352);
  });
}
