import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An `<svg>` with a viewBox and no size of its own is as wide as its
/// container, and contributes nothing to a container sized to its content,
/// as Chrome lays out the icon in a button.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a block around an svg without a size in a button is empty', () {
    final page = layoutHtml(
      '<button id="b" style="padding:0;border:0"><div id="d">'
      '<svg id="s" viewBox="0 0 24 24"><path d="M0 0h24v24H0z"/></svg>'
      '</div></button>',
    );
    expect(page.boxOf('d').width, 0);
    expect(page.boxOf('s').width, 0);
    expect(page.boxOf('s').height, 0);
    expect(page.boxOf('b').width, 0);
  });
}
