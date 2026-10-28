import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Puts an element in the top layer the way a script does.
void _enter(FluffyDocument doc, String id, int kind) {
  final node = doc.byId(id);
  doc.arena.topLayer.add(node, kind);
  doc.arena.stateFlags[node] |= StateFlags.topLayer;
  doc.arena.markDirty(node, DirtyFlags.all);
  doc.pump(400, 600);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const red = 0xFFFF0000;
  const green = 0xFF00FF00;
  const white = 0xFFFFFFFF;

  int hit(FluffyDocument doc, double x, double y) =>
      InteractionController(doc).hitTest(x, y, 0);

  test('a popover is hidden until it is in the top layer', () {
    final doc = layoutHtml('<div id="p" popover>abc</div><div id="a">x</div>');
    expect(doc.rect('p')[3], 0);
    _enter(doc, 'p', TopLayerKind.popover);
    expect(doc.rect('p')[3], greaterThan(0));
  });

  test('a popover is centred in the viewport, as fixed', () {
    final doc = layoutHtml(
      '<div id="a" style="height:50px"></div><div id="p" popover>abc</div>',
    );
    _enter(doc, 'p', TopLayerKind.popover);
    // 30 of text, 2 * 2.5 of padding, 2 * 3 of border.
    final box = doc.boxOf('p');
    expect(box.width, closeTo(41, 0.01));
    expect(box.x, closeTo((400 - 41) / 2, 0.01));
    expect(box.y, closeTo((600 - box.height) / 2, 0.01));
  });

  test('the viewport, not an ancestor, is what a popover is placed in', () {
    final doc = layoutHtml(
      '<div style="position:relative;transform:translate(40px,40px);'
      'overflow:hidden;width:20px;height:20px;margin-left:100px">'
      '<div id="p" popover>abc</div></div>',
    );
    _enter(doc, 'p', TopLayerKind.popover);
    final box = doc.boxOf('p');
    expect(box.width, closeTo(41, 0.01));
  });

  test('a popover paints over positioned boxes of any z-index', () async {
    final doc = layoutHtml(
      '<div style="position:absolute;left:0;top:0;width:400px;height:600px;'
      'z-index:99;background:#f00"></div>'
      '<div id="p" popover style="width:100px;height:100px;padding:0;'
      'border:0;background:#0f0">',
    );
    _enter(doc, 'p', TopLayerKind.popover);
    final pixels = await renderPixels(doc, width: 400, height: 600);
    expect(pixels.at(200, 300), green);
    expect(pixels.at(10, 10), red);
  });

  test(
    'elements of the top layer paint in the order they were added',
    () async {
      const css =
          'width:100px;height:100px;padding:0;border:0;margin:0 auto;inset:0';
      final doc = layoutHtml(
        '<div id="a" popover style="$css;background:#f00"></div>'
        '<div id="b" popover style="$css;background:#0f0"></div>',
      );
      _enter(doc, 'a', TopLayerKind.popover);
      _enter(doc, 'b', TopLayerKind.popover);
      expect(
        (await renderPixels(doc, width: 400, height: 600)).at(200, 50),
        green,
      );
      doc.arena.topLayer.add(doc.byId('a'), TopLayerKind.popover);
      doc.arena.markDirty(doc.byId('a'), DirtyFlags.all);
      expect(
        (await renderPixels(doc, width: 400, height: 600)).at(200, 50),
        red,
      );
    },
  );

  test('a modal dialog has a backdrop over the page', () async {
    final doc = layoutHtml(
      '<dialog id="d" open style="width:100px;height:100px;padding:0;'
      'border:0;background:#0f0"></dialog>',
    );
    _enter(doc, 'd', TopLayerKind.modal);
    final pixels = await renderPixels(doc, width: 400, height: 600);
    expect(pixels.at(10, 10), 0xFFE5E5E5);
    expect(pixels.at(200, 300), green);
  });

  test(
    'a popover has no backdrop colour and an open dialog needs none',
    () async {
      final doc = layoutHtml(
        '<div id="p" popover style="width:10px;height:10px"></div>'
        '<dialog open id="d" style="width:10px;height:10px"></dialog>',
      );
      _enter(doc, 'p', TopLayerKind.popover);
      final pixels = await renderPixels(doc, width: 400, height: 600);
      expect(pixels.at(10, 500), white);
    },
  );

  test(
    'a press on a backdrop lands on its dialog and none reaches the page',
    () {
      final doc = layoutHtml(
        '<div id="under" style="position:absolute;left:0;top:0;width:400px;'
        'height:600px"></div>'
        '<dialog id="d" open style="width:100px;height:100px"></dialog>',
      );
      expect(hit(doc, 10, 10), doc.byId('under'));
      _enter(doc, 'd', TopLayerKind.modal);
      expect(hit(doc, 10, 10), doc.byId('d'));
      expect(hit(doc, 200, 300), doc.byId('d'));
    },
  );

  test('a popover takes presses but its backdrop lets them through', () {
    final doc = layoutHtml(
      '<div id="under" style="position:absolute;left:0;top:0;width:400px;'
      'height:600px"></div>'
      '<div id="p" popover style="width:100px;height:100px"></div>',
    );
    _enter(doc, 'p', TopLayerKind.popover);
    expect(hit(doc, 10, 10), doc.byId('under'));
    expect(hit(doc, 200, 300), doc.byId('p'));
  });
}
