import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/document/svg_image_embeds.dart';
import 'package:fluffy_svg/src/geometry/geometry.dart';
import 'package:fluffy_svg/src/parser/parser.dart';
import 'package:fluffy_svg/src/render/render.dart';
import 'package:fluffy_svg/src/text/text.dart';

/// A standalone SVG document, as an `<img>` or a CSS background shows it:
/// parsed and styled once, drawn as vectors at any size.
final class SvgImage {
  SvgImage._(
    this._renderer,
    this._root,
    this.width,
    this.height,
    this._embeds, {
    required bool sized,
  }) : _sized = sized;

  /// Whether the root gives a width or a height of its own.
  final bool _sized;

  final SvgRenderer _renderer;
  final int _root;
  final SvgImageEmbeds _embeds;

  /// The natural size: `width` and `height`, or the `viewBox`, or 300 by 150.
  final double width;
  final double height;

  /// Parses [source], or returns `null` when it holds no `<svg>` element.
  /// Text is set in [fonts]; [currentColor] (ARGB) is the `color` of the
  /// root, which `currentColor` reads where the document sets none.
  static SvgImage? parse(
    String source, {
    SvgFonts fonts = SvgFonts.platform,
    int? currentColor,
    int depth = 0,
  }) {
    // An icon has a handful of nodes; the default lanes hold a thousand,
    // about 100 KB a picture. The lanes grow if more are needed.
    // Atoms copied from the process's table, so the user-agent sheet
    // parsed once for every document serves this one too.
    final arena = DocumentArena(
      documentAtoms(),
      capacity: (source.length ~/ 32).clamp(16, 1024),
    );
    final document = SvgXmlParser(arena).parse(source);
    final engine = StyleEngine(arena);
    if (currentColor case final color?) {
      final hex = (((color & 0xFFFFFF) << 8) | (color >>> 24))
          .toRadixString(16)
          .padLeft(8, '0');
      engine.addAuthorSheet('svg { color: #$hex }');
    }
    var root = DocumentArena.noNode;
    final svg = arena.atoms.intern('svg');
    for (final node in arena.descendants(document)) {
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
    final embeds = SvgImageEmbeds(fonts, depth: depth);
    return SvgImage._(
      SvgRenderer(
        arena: arena,
        styles: engine,
        text: fonts.stylerFor(arena.atoms),
        embeds: embeds,
      ),
      root,
      width,
      height,
      embeds,
      sized: declaredWidth != null || declaredHeight != null,
    );
  }

  /// Draws the document scaled to fill [target]. A document without a
  /// `viewBox` is drawn at its natural size and scaled, as Chrome scales
  /// one shown by an `<img>`.
  ///
  /// [aspect], a `preserveAspectRatio` value, replaces the document's own,
  /// as the `<image>` that shows it asks.
  ///
  /// The root's own `transform` (about its `transform-origin`, the middle
  /// of the box by default) and `background-color` apply to the box, as
  /// they do to the box of an `<img>`.
  void paint(ui.Canvas canvas, ui.Rect target, {String? aspect}) {
    canvas.save();
    final turn = _renderer.rootTransform(_root, target);
    if (!turn.isIdentity) canvas.transform(turn.toMatrix4());
    if (_renderer.rootBackground(_root) case final color?) {
      canvas.drawRect(target, ui.Paint()..color = color);
    }
    // Without a viewBox or a size of its own, the document lays out in the
    // box it is shown in, unscaled.
    final scales = !_hasViewBox && _sized && width > 0 && height > 0;
    if (!scales) {
      _renderer.paint(canvas, _root, target, aspect: aspect);
      canvas.restore();
      return;
    }
    canvas
      ..translate(target.left, target.top)
      ..scale(target.width / width, target.height / height);
    _renderer.paint(canvas, _root, ui.Rect.fromLTWH(0, 0, width, height));
    canvas.restore();
  }

  late final bool _hasViewBox = _renderer.hasViewBox(_root);

  /// Whether the document paints in `currentColor` alone, so a picture of
  /// it can be tinted to any color when drawn.
  late final bool usesOnlyCurrentColor = _renderer.usesOnlyCurrentColor(
    _root,
  );

  /// Whether the document has a `viewBox`.
  bool get hasViewBox => _hasViewBox;

  /// The `href`s of the pictures the document shows.
  late final List<String> _imageHrefs = _renderer.imageHrefs(_root);

  /// Whether the document shows pictures that [loadImages] makes.
  bool get hasImages => _imageHrefs.isNotEmpty;

  /// Whether the document has text, whose look changes when fonts arrive.
  late final bool hasText = _renderer.hasText(_root);

  /// Makes the pictures the document shows: bitmaps and SVG pictures in
  /// `data:` URLs, and, with [fetch], those at other URLs, which an SVG
  /// shown as an image never loads (see [SvgImageEmbeds]). True when any
  /// was made: pictures drawn before are then stale, and listeners added
  /// with [addListener] are told.
  Future<bool> loadImages({SvgFetcher? fetch}) async {
    final made = await _embeds.load(_imageHrefs, fetch: fetch);
    if (made) {
      for (final listener in List.of(_listeners)) {
        listener();
      }
    }
    return made;
  }

  final List<void Function()> _listeners = [];

  /// Calls [listener] whenever pictures the document shows arrive.
  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);
}
