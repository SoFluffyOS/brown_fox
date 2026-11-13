import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a scroll container can scroll over counts the margin boxes of what it
/// holds in flow and its own padding past them, at the right and the bottom,
/// as Chrome counts its scrollable overflow (probes t922, t928); boxes moved
/// by `position: relative`, out-of-flow boxes and boxes outside a scroll
/// container count as their border boxes alone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const scroller = 'width:100px;height:50px;overflow:auto;padding:20px';
  const child = 'width:200px;height:100px';

  ({double dx, double dy}) range(String html) {
    final laid = layoutHtml(html, width: 400, height: 300);
    final box = laid.byId('s');
    final offset = laid.layout.contentReach(box, laid.layout.style(box));
    return (dx: offset.dx, dy: offset.dy);
  }

  test('the padding at the end follows a block child', () {
    expect(
      range('<div id="s" style="$scroller"><div style="$child"></div></div>'),
      (dx: 100, dy: 50),
    );
  });

  test('a child counts with its margins', () {
    expect(
      range(
        '<div id="s" style="$scroller"><div style="$child;'
        'margin-right:30px;margin-bottom:40px"></div></div>',
      ),
      (dx: 130, dy: 90),
    );
    // Negative margins draw the margin box in; the border box still counts.
    expect(
      range(
        '<div id="s" style="$scroller"><div style="$child;'
        'margin-right:-50px;margin-bottom:-30px"></div></div>',
      ),
      (dx: 80, dy: 30),
    );
  });

  test('flex items and inline blocks count with their margins', () {
    expect(
      range(
        '<div id="s" style="$scroller;display:flex;gap:10px">'
        '<div style="flex:none;width:80px;height:10px"></div>'
        '<div style="flex:none;width:80px;height:10px;margin-right:25px">'
        '</div></div>',
      ),
      (dx: 95, dy: 0),
    );
    expect(
      range(
        '<div id="s" style="$scroller;font:10px/10px Ahem">'
        '<span style="display:inline-block;width:200px;height:10px;'
        'margin-right:30px"></span></div>',
      ),
      (dx: 130, dy: 0),
    );
  });

  test('moved, out-of-flow and unscrolled boxes add no padding', () {
    expect(
      range(
        '<div id="s" style="$scroller"><div style="$child;position:relative;'
        'left:40px;top:40px"></div></div>',
      ),
      (dx: 120, dy: 70),
    );
    expect(
      range(
        '<div id="s" style="$scroller;position:relative"><div style="$child;'
        'position:absolute;left:0;top:0"></div></div>',
      ),
      (dx: 60, dy: 10),
    );
    expect(
      range(
        '<div id="s" style="$scroller;overflow:visible">'
        '<div style="$child"></div></div>',
      ),
      (dx: 80, dy: 30),
    );
  });

  test('scrolling to the end shows the padding below the content', () {
    final laid = layoutHtml(
      '<div id="s" style="$scroller;overflow:hidden">'
      '<div style="$child"></div></div>',
      width: 400,
      height: 300,
    );
    final box = laid.byId('s');
    laid.layout.setScroll(box, 9999, 9999);
    expect(laid.layout.scrollOf(box).dy, 50);
    expect(laid.layout.scrollOf(box).dx, 100);
  });
}
