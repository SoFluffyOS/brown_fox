import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// The height an aspect-ratio gives a flex or grid container is definite:
/// its items grow into it, as Chrome lays out Basecamp's kanban card.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a flex column grows its item into the height of its ratio', () {
    final page = layoutHtml(
      '<div style="width:100px"><div style="display:flex;'
      'flex-direction:column;aspect-ratio:1;min-height:0">'
      '<div style="height:20px"></div><div id="g" style="flex:1">x</div>'
      '</div></div>',
    );
    expect(page.boxOf('g').height, 80);
  });

  test('a grid stretches its row into the height of its ratio', () {
    final page = layoutHtml(
      '<div style="width:100px"><div style="display:grid;aspect-ratio:2">'
      '<div id="g">x</div></div></div>',
    );
    expect(page.boxOf('g').height, 50);
  });
}
