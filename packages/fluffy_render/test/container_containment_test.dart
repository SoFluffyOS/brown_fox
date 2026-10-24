import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a container takes no width from its content when shrink-wrapped', () {
    final doc = layoutHtml(
      '<div class="out"><div class="wrap" id="w"><div class="item" id="i">'
      '</div></div></div>',
      css:
          '.out { float: left } '
          '.wrap { container-type: inline-size } '
          '.item { height: 10px; width: 300px }',
    );
    expect(doc.boxOf('w').width, 0);
  });
}
