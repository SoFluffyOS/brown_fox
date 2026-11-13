import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// An out-of-flow box adds to the scrollable overflow of its containing
/// block and of the boxes around that, never of a box between it and its
/// containing block: a non-positioned scroller an absolutely positioned box
/// sits in neither grows nor scrolls for it, as in Chrome (probe t1060).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const scroller = 'width:200px;height:30px;overflow:hidden';
  const abs = 'position:absolute;left:0;top:0;width:250px;height:60px';

  ({double dx, double dy, double sx, double sy}) reach(
    String html, {
    String id = 's',
  }) {
    final laid = layoutHtml(
      '<div style="position:relative;width:300px;height:80px">$html</div>',
      width: 400,
      height: 300,
    );
    final box = laid.byId(id);
    final offset = laid.layout.contentReach(box, laid.layout.style(box));
    final scroll = laid.layout.maxScroll(box);
    return (dx: offset.dx, dy: offset.dy, sx: scroll.dx, sy: scroll.dy);
  }

  test('an absolute box placed against a block outside the scroller', () {
    expect(
      reach('<div id="s" style="$scroller"><span style="$abs"></span></div>'),
      (dx: 0, dy: 0, sx: 0, sy: 0),
    );
    expect(
      reach(
        '<div id="s" style="$scroller"><div><div><span style="$abs"></span>'
        '</div></div></div>',
      ),
      (dx: 0, dy: 0, sx: 0, sy: 0),
    );
    // Insets left auto: the box stands where the flow would put it.
    expect(
      reach(
        '<div id="s" style="$scroller;overflow:scroll"><span style="'
        'position:absolute;width:250px;height:60px"></span></div>',
      ),
      (dx: 0, dy: 0, sx: 0, sy: 0),
    );
    // The scroller still scrolls over what it holds in flow.
    expect(
      reach(
        '<div id="s" style="$scroller"><div style="width:220px;height:40px">'
        '</div><span style="$abs"></span></div>',
      ),
      (dx: 20, dy: 10, sx: 20, sy: 10),
    );
  });

  test('an absolute box placed against the scroller or a box in it', () {
    expect(
      reach(
        '<div id="s" style="$scroller;position:relative"><span style="$abs">'
        '</span></div>',
      ),
      (dx: 50, dy: 30, sx: 50, sy: 30),
    );
    expect(
      reach(
        '<div id="s" style="$scroller"><div style="position:relative">'
        '<span style="$abs"></span></div></div>',
      ),
      (dx: 50, dy: 30, sx: 50, sy: 30),
    );
    expect(
      reach(
        '<div id="s" style="$scroller"><span style="position:relative">'
        '<span style="$abs"></span></span></div>',
      ),
      (dx: 50, dy: 30, sx: 50, sy: 30),
    );
    // Through a box that clips but places nothing.
    expect(
      reach(
        '<div id="s" style="$scroller;position:relative"><div><div style="'
        'overflow:hidden;width:50px;height:10px"><span style="$abs"></span>'
        '</div></div></div>',
      ),
      (dx: 50, dy: 30, sx: 50, sy: 30),
    );
  });

  test('the containing block counts the box that escaped the scroller', () {
    const wide = 'position:absolute;left:0;top:0;width:400px;height:100px';
    expect(
      reach(
        '<div id="o" style="position:relative;width:300px;height:80px">'
        '<div style="$scroller"><div><span style="$wide"></span></div></div>'
        '</div>',
        id: 'o',
      ),
      (dx: 100, dy: 20, sx: 0, sy: 0),
    );
  });

  test('a fixed box placed against a transformed block outside', () {
    const fixed = 'position:fixed;left:0;top:0;width:400px;height:100px';
    expect(
      reach(
        '<div id="o" style="transform:translateX(0);width:300px;height:80px">'
        '<div id="s" style="$scroller"><span style="$fixed"></span></div>'
        '</div>',
      ),
      (dx: 0, dy: 0, sx: 0, sy: 0),
    );
    expect(
      reach(
        '<div id="o" style="transform:translateX(0);width:300px;height:80px">'
        '<div style="$scroller"><span style="$fixed"></span></div></div>',
        id: 'o',
      ),
      (dx: 100, dy: 20, sx: 0, sy: 0),
    );
    // An absolute box between them holds no fixed box.
    expect(
      reach(
        '<div id="o" style="transform:translateX(0);width:300px;height:80px">'
        '<div id="s" style="$scroller;position:relative"><span style="$fixed">'
        '</span></div></div>',
      ),
      (dx: 0, dy: 0, sx: 0, sy: 0),
    );
  });
}
