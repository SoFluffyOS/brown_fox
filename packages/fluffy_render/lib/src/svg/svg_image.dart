import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/svg/svg_geometry.dart';
import 'package:fluffy_render/src/svg/svg_renderer.dart';
import 'package:fluffy_render/src/text/text.dart';

/// A standalone SVG document, as an `<img>` or a CSS background shows it:
/// parsed and styled once, drawn as vectors at any size.
final class SvgImage {
  SvgImage._(this._renderer, this._root, this.width, this.height);

  final SvgRenderer _renderer;
  final int _root;

  /// The natural size: `width` and `height`, or the `viewBox`, or 300 by 150.
  final double width;
  final double height;

  /// Parses [source], or returns `null` when it holds no `<svg>` element.
  static SvgImage? parse(String source, FontResolver fonts) {
    // An icon has a handful of nodes; the default lanes hold a thousand,
    // about 100 KB a picture. The lanes grow if more are needed.
    final arena = DocumentArena(
      AtomTable(),
      capacity: (source.length ~/ 32).clamp(16, 1024),
    );
    final result = HtmlParser(arena).parse(StringSourceText(source));
    final engine = StyleEngine(arena);
    var root = DocumentArena.noNode;
    final svg = arena.atoms.intern('svg');
    for (final node in arena.descendants(result.root)) {
      if (root == DocumentArena.noNode && arena.tagAtom[node] == svg) {
        root = node;
      }
      if (arena.tagAtom[node] == Atoms.style) {
        engine.addAuthorSheet(arena.textContent(node));
      }
    }
    if (root == DocumentArena.noNode) return null;
    engine.resolveAll();
    final box = svgViewBox(arena, root);
    double? attribute(int name) {
      final raw = arena.attribute(root, name);
      if (raw == null || raw.trim().endsWith('%')) return null;
      final match = RegExp(r'^\s*(\d+(?:\.\d+)?)').firstMatch(raw);
      return double.tryParse(match?.group(1) ?? '');
    }

    final declaredWidth = attribute(Atoms.width);
    final declaredHeight = attribute(Atoms.height);
    double width;
    double height;
    switch ((declaredWidth, declaredHeight, box)) {
      case (final w?, final h?, _):
        width = w;
        height = h;
      case (final w?, null, (final bw, final bh)):
        width = w;
        height = w * bh / bw;
      case (null, final h?, (final bw, final bh)):
        height = h;
        width = h * bw / bh;
      case (null, null, (final bw, final bh)):
        width = bw;
        height = bh;
      default:
        width = declaredWidth ?? 300;
        height = declaredHeight ?? 150;
    }
    return SvgImage._(
      SvgRenderer(
        arena: arena,
        styles: engine,
        text: TextStyleBuilder(arena.atoms, fonts),
      ),
      root,
      width,
      height,
    );
  }

  /// Draws the document scaled to fill [target].
  void paint(ui.Canvas canvas, ui.Rect target) =>
      _renderer.paint(canvas, _root, target);
}
