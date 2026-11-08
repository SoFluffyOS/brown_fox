import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline box on no line, beside a float, is told where its line
// would start: past a left float, as Chrome tells it. The numbers are
// headless Chrome's.
void main() {
  const css = 'body { margin: 0 } .c { width: 300px; padding-top: 1px }';

  ui(String html, String id) {
    final doc = layoutHtml(html, css: css);
    return ClientRects(doc.layout).of(doc.byId(id)).single;
  }

  test('past a left float beside it', () {
    final rect = ui(
      '<div class="c"><div style="height:30px"></div>'
          '<div style="float:left;width:10px;height:10px"></div>'
          '<span id="s"></span><div>b</div></div>',
      's',
    );
    expect((rect.left, rect.top), (10, 31));
  });

  test('at the start once the float is above its line', () {
    final rect = ui(
      '<div class="c"><div style="float:left;width:10px;height:10px"></div>'
          '<div style="height:30px"></div><span id="s"></span><div>b</div></div>',
      's',
    );
    expect((rect.left, rect.top), (0, 31));
  });
}
