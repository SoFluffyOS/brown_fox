import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A min-height of max-content keeps a box at least as tall as what it
/// holds, though its height is set, as Starlight's sidebar is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a flex column 100% tall grows to its content with min-height '
      'max-content', () {
    final page = layoutHtml(
      '<div style="height:100px"><div id="f" style="display:flex;'
      'flex-direction:column;height:100%;min-height:max-content">'
      '<div style="height:150px;flex:none"></div></div></div>',
    );
    expect(page.boxOf('f').height, 150);
  });

  test('a block set to a height grows to its content with min-height '
      'min-content, and keeps its height when the content is shorter', () {
    final page = layoutHtml(
      '<div id="b" style="height:50px;min-height:min-content">'
      '<div style="height:80px"></div></div>'
      '<div id="s" style="height:50px;min-height:max-content">'
      '<div style="height:20px"></div></div>',
    );
    expect(page.boxOf('b').height, 80);
    expect(page.boxOf('s').height, 50);
  });
}
