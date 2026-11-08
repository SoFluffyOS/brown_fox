import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// An empty inline box between blocks, on no line, is told where its line
// would have stood: below the block before it and that block's bottom
// margin, or at the top of its block's content with no block before it, as
// Chrome tells it. The numbers are headless Chrome's.
void main() {
  const css =
      'body { margin: 0; font: 16px/20px sans-serif } '
      '.c { width: 300px; padding-top: 1px; margin-bottom: 40px }';

  double topOf(String html, String id) {
    final doc = layoutHtml(html, css: css);
    return ClientRects(doc.layout).of(doc.byId(id)).single.top;
  }

  test('below the block before it and its bottom margin, not the margin '
      'of the block after it', () {
    expect(
      topOf(
        '<div class="c"><div style="height:30px;margin-bottom:15px"></div>'
            '<span id="s"></span><div style="margin-top:25px">b</div></div>',
        's',
      ),
      46,
    );
  });

  test('right below the block before it when it has no bottom margin', () {
    expect(
      topOf(
        '<div class="c"><div style="height:30px"></div><span id="s"></span>'
            '<div style="margin-top:25px">b</div></div>',
        's',
      ),
      31,
    );
  });

  test('up by a negative bottom margin', () {
    expect(
      topOf(
        '<div class="c"><div style="height:30px;margin-bottom:-10px"></div>'
            '<span id="s"></span><div>b</div></div>',
        's',
      ),
      21,
    );
  });

  test('after the last block, nested in an empty inline box too', () {
    expect(
      topOf(
        '<div class="c"><div style="height:30px;margin-bottom:15px"></div>'
            '<span><span id="s"></span></span></div>',
        's',
      ),
      46,
    );
  });

  test('at the top of the content with no block before it', () {
    expect(
      topOf(
        '<div class="c"><span id="s"></span><div>b</div></div>',
        's',
      ),
      1,
    );
  });
}
