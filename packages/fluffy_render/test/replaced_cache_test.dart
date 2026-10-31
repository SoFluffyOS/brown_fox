import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// Pictures of a known size, counting how often layout asks for one.
final class _Pictures extends ReplacedSizes {
  _Pictures();

  int asked = 0;
  final Map<int, ui.Size> sizes = {};

  /// Pictures still on their way, with no size yet.
  final Set<int> pending = {};

  @override
  ui.Size? imageSize(int node) {
    asked++;
    if (pending.contains(node)) return null;
    return sizes[node] ?? const ui.Size(40, 30);
  }
}

String _gallery(int count) {
  final images = [
    for (var index = 0; index < count; index++)
      '<img id="i$index" src="$index.png">',
  ].join(' ');
  return '<div id="wrap" style="width:500px"><p>$images</p></div>';
}

FluffyDocument _page(_Pictures pictures, int count) {
  final document = FluffyDocument(
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
    replacedSizes: pictures,
  );
  document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
  document.loadString(_gallery(count));
  document.pump(800, 600);
  return document;
}

void main() {
  test('a picture given both its sizes is laid out without asking for its '
      'own', () {
    final pictures = _Pictures();
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: pictures,
    );
    document.loadString(
      '<p><img id="sized" src="a.png" width="32" height="20">'
      '<img id="free" src="b.png" width="32"></p>',
    );
    document.pump(800, 600);
    expect(document.boxOf('sized').width, 32);
    expect(document.boxOf('sized').height, 20);
    // Only the picture whose height follows its own ratio was asked for.
    expect(document.boxOf('free').height, 24);
    expect(pictures.asked, 1);
  });

  test('pictures laid out again at a new width are not measured again', () {
    final pictures = _Pictures();
    final doc = _page(pictures, 200);
    expect(pictures.asked, greaterThanOrEqualTo(200));
    final before = pictures.asked;
    final top = doc.boxOf('i199').y;
    final wrap = doc.byId('wrap');
    doc.arena.setAttribute(
      wrap,
      doc.arena.atoms.intern('style'),
      'width:300px',
    );
    doc.arena.markDirty(wrap, DirtyFlags.style | DirtyFlags.layout);
    doc.pump(800, 600);
    expect(doc.boxOf('i199').y, greaterThan(top));
    expect(pictures.asked - before, 0);
  });

  test('a picture that arrives is measured again, and only it', () {
    final pictures = _Pictures();
    final doc = _page(pictures, 50);
    final before = pictures.asked;
    final image = doc.byId('i7');
    pictures.sizes[image] = const ui.Size(80, 60);
    doc.arena.markDirty(image, DirtyFlags.layout | DirtyFlags.paint);
    doc.pump(800, 600);
    expect(doc.boxOf('i7').width, 80);
    expect(doc.boxOf('i7').height, 60);
    expect(pictures.asked - before, inInclusiveRange(1, 3));
  });

  test('retiring every cache measures every picture again', () {
    final pictures = _Pictures();
    final doc = _page(pictures, 50);
    final before = pictures.asked;
    for (final node in [for (var i = 0; i < 50; i++) doc.byId('i$i')]) {
      pictures.sizes[node] = const ui.Size(20, 20);
    }
    doc.layout.store.invalidateAll();
    doc.arena.markDirty(doc.layout.rootElement(), DirtyFlags.layout);
    doc.pump(800, 600);
    expect(pictures.asked - before, greaterThanOrEqualTo(50));
    expect(doc.boxOf('i30').width, 20);
  });

  test('a picture that arrives inside a link is laid out at its size', () {
    final pictures = _Pictures();
    final document = FluffyDocument(
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      replacedSizes: pictures,
    );
    document.extraSheets.add('html { font-size: 10px } body { margin: 0 }');
    document.loadString(
      '<!doctype html><div id="d" style="width:300px">'
      '<a href="x"><img id="i" src="a.jpg" style="width:100%;height:auto"></a>'
      '</div>',
    );
    final image = document.byId('i');
    pictures.pending.add(image);
    document.pump(800, 600);
    pictures.pending.remove(image);
    pictures.sizes[image] = const ui.Size(300, 276);
    document.arena.markDirty(image, DirtyFlags.layout | DirtyFlags.paint);
    document.pump(800, 600);
    expect(document.boxOf('i').height, 276);
    expect(document.boxOf('d').height, greaterThan(276));
  });
}
