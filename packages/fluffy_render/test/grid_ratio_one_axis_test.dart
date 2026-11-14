import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

// A grid item with an aspect ratio and no width or height of its own is
// stretched in one axis only: `normal` stretches it across, and its height
// follows through the ratio, unless `align-self: stretch` stretches it down,
// when its width follows instead; a set width or height leaves `normal` to
// the ratio in the other axis. Numbers from Chrome (probe page t1209).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('normal stretches across, an explicit stretch down', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;'
      'grid-template-columns:150px 150px;grid-template-rows:100px">'
      '<div id="a" style="aspect-ratio:2/1"></div>'
      '<div id="b" style="aspect-ratio:2/1;align-self:stretch"></div></div>'
      '<div style="display:grid;width:300px;'
      'grid-template-columns:150px 150px;justify-items:stretch">'
      '<div id="c" style="aspect-ratio:2/1"></div>'
      '<div style="height:120px"></div></div>'
      '<div style="display:grid;width:300px;'
      'grid-template-columns:150px 150px;grid-template-rows:200px">'
      '<div id="d" style="aspect-ratio:2/1;width:100px"></div>'
      '<div id="e" style="aspect-ratio:2/1;height:50px"></div></div>',
    );
    expect(page.boxOf('a').width, 150);
    expect(page.boxOf('a').height, 75);
    expect(page.boxOf('b').width, 200);
    expect(page.boxOf('b').height, 100);
    expect(page.boxOf('c').width, 150);
    expect(page.boxOf('c').height, 75);
    expect(page.boxOf('d').width, 100);
    expect(page.boxOf('d').height, 50);
    expect(page.boxOf('e').width, 100);
    expect(page.boxOf('e').height, 50);
  });

  test('an item not stretched down keeps its columns', () {
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:1fr 1fr;'
      'align-items:start"><div id="a" style="aspect-ratio:1"></div>'
      '<div id="b" style="aspect-ratio:16/9"></div></div>'
      '<div style="display:grid;width:300px;grid-template-columns:1fr 1fr;'
      'align-items:end"><div id="c" style="aspect-ratio:2/1;width:80%"></div>'
      '<div id="d" style="height:90px"></div></div>',
    );
    expect(page.boxOf('a').width, 150);
    expect(page.boxOf('b').x, 150);
    expect(page.boxOf('b').width, 150);
    expect(page.boxOf('b').height, closeTo(84.375, 0.01));
    expect(page.boxOf('c').width, 120);
    expect(page.boxOf('c').height, 60);
    expect(page.boxOf('d').x, 150);
  });

  test('stretched down by normal, it still asks its column', () {
    // Its row is the square's 150; its column grows to the width that
    // height gives through its ratio, and its height follows that width.
    final page = layoutHtml(
      '<div style="display:grid;width:300px;grid-template-columns:1fr 1fr">'
      '<div id="a" style="aspect-ratio:1"></div>'
      '<div id="b" style="aspect-ratio:16/9"></div></div>'
      '<div style="display:grid;width:300px;grid-template-columns:1fr 1fr">'
      '<div id="c" style="aspect-ratio:2/1;padding:5px"></div>'
      '<div id="d" style="aspect-ratio:2/1;padding:5px;'
      'box-sizing:border-box;margin:10px"></div></div>',
    );
    expect(page.boxOf('a').width, 150);
    expect(page.boxOf('b').x, 150);
    expect(page.boxOf('b').width, closeTo(266.67, 0.01));
    expect(page.boxOf('b').height, closeTo(150, 0.01));
    // The row is the margin box of d, 85; c asks 160 of it, and d asks
    // its 130 with its margins, 150.
    expect(page.boxOf('c').width, 160);
    expect(page.boxOf('c').height, 85);
    expect(page.boxOf('d').x, 170);
    expect(page.boxOf('d').width, 130);
    expect(page.boxOf('d').height, 65);
  });
}
