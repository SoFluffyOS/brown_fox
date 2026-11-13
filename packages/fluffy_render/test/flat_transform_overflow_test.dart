import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A box its transform draws with no area, flattened to a line or a point
/// as by `scale(0)`, adds nothing to the scrollable overflow of its
/// scroller, whatever it holds; a tiny one still counts (probes t942,
/// t963).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const scroller = 'width:100px;height:60px;overflow:auto';
  const child = 'width:50px;height:50px';

  ({double dx, double dy}) range(String inner) {
    final laid = layoutHtml(
      '<div id="s" style="$scroller">$inner</div>',
      width: 400,
      height: 300,
    );
    final offset = laid.layout.maxScroll(laid.byId('s'));
    return (dx: offset.dx, dy: offset.dy);
  }

  test('a box scaled to nothing adds nothing', () {
    for (final transform in [
      'translateX(100px) scale(0)',
      'translate(100px,80px) scaleX(0)',
      'translate(100px,80px) scaleY(0)',
      'translateX(100px) matrix(0,0,0,0,0,0)',
      'translateX(100px) rotateY(90deg)',
    ]) {
      expect(
        range('<div style="$child;transform:$transform"></div>'),
        (dx: 0.0, dy: 0.0),
        reason: transform,
      );
    }
    expect(
      range('<div style="$child;scale:0;translate:100px 80px"></div>'),
      (dx: 0.0, dy: 0.0),
    );
  });

  test('nor does what it holds', () {
    expect(
      range(
        '<div style="$child;transform:translateX(100px) scale(0)">'
        '<div style="width:300px;height:10px"></div></div>',
      ),
      (dx: 0.0, dy: 0.0),
    );
  });

  test('a tiny box still counts', () {
    final reach = range(
      '<div style="$child;transform:translate(100px,80px) scale(0.01)"></div>',
    );
    expect(reach.dx, closeTo(25.25, 0.01));
    expect(reach.dy, closeTo(45.25, 0.01));
  });
}
