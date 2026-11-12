import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An iframe has a 2px inset border, which a `frameborder` that is not a
/// whole number above 0 takes away, "yes" included, as Chrome lays it out
/// (checked with tool/geometry.sh, probe pages t850, t853 and t859).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an iframe has a 2px border', () {
    final page = layoutHtml(
      '<iframe id="a"></iframe><br>'
      '<iframe id="b" width="100" height="40" frameborder="1"></iframe><br>'
      '<iframe id="c" width="100" height="40" style="border-style:solid">'
      '</iframe>',
    );
    expect((page.boxOf('a').width, page.boxOf('a').height), (304, 154));
    expect((page.boxOf('b').width, page.boxOf('b').height), (104, 44));
    expect((page.boxOf('c').width, page.boxOf('c').height), (104, 44));
  });

  test('frameborder 0, no, yes or empty takes it away', () {
    final page = layoutHtml(
      '<iframe id="a" width="100" height="40" frameborder="0"></iframe>'
      '<iframe id="b" width="100" height="40" frameborder="no"></iframe>'
      '<iframe id="c" width="100" height="40" frameborder="yes"></iframe>'
      '<iframe id="d" width="100" height="40" frameborder=""></iframe>'
      '<iframe id="e" width="100" height="40" frameborder="0" '
      'style="border:3px solid"></iframe>',
    );
    for (final id in ['a', 'b', 'c', 'd']) {
      expect((page.boxOf(id).width, page.boxOf(id).height), (100, 40));
    }
    expect((page.boxOf('e').width, page.boxOf('e').height), (106, 46));
  });
}
