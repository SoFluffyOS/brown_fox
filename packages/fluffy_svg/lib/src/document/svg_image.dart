import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/document/svg_image_embeds.dart';
import 'package:fluffy_svg/src/document/svg_style_memo.dart';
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
    required bool record,
    required bool fixedFonts,
    required bool mayShowPictures,
    required bool mayHaveText,
    required this.blurs,
  }) : _sized = sized,
       _record = record,
       _fixedFonts = fixedFonts,
       _mayShowPictures = mayShowPictures,
       _mayHaveText = mayHaveText;

  /// Whether filters blur what the document draws, as badges shadow their
  /// text: the blur is worked out each time the vectors are rasterized,
  /// so a widget draws such a picture from a bitmap even when asked for
  /// vectors.
  final bool blurs;

  final bool _mayShowPictures;
  final bool _mayHaveText;

  /// Whether the root gives a width or a height of its own.
  final bool _sized;

  /// Whether the document may be recorded once and replayed (see
  /// [isRecorded]).
  final bool _record;

  /// Whether text is set in fonts the platform's text engine has, which
  /// change only when [invalidate] says so.
  final bool _fixedFonts;

  final SvgRenderer _renderer;
  final int _root;
  final SvgImageEmbeds _embeds;

  /// The natural size: `width` and `height`, or the `viewBox`, or 300 by 150.
  final double width;

  /// The natural height of the picture.
  final double height;

  /// The atoms and computed styles standalone documents share, as the
  /// pages of a chat's messages do: a copy of the process's table, so the
  /// user-agent sheet parsed once serves them, and one pool, so pictures
  /// that look alike hold their styles once. The style engine then works
  /// out what the user-agent rules need of a document once for all of
  /// them, instead of once for each, which was a third of parsing an icon.
  /// The names documents bring in grow the table; past [_maxSharedAtoms]
  /// the next document starts another.
  ///
  /// With them goes what the cascade gave elements of documents without
  /// sheets, by where they stand (see [SvgStyleMemo]), so a document like
  /// one styled before is styled without a cascade.
  static SvgStyleMemo _shared() {
    if (_sharedMemo case final memo? when memo.atoms.length < _maxSharedAtoms) {
      return memo;
    }
    return _sharedMemo = SvgStyleMemo(svgDocumentAtoms(), StylePool());
  }

  static SvgStyleMemo? _sharedMemo;

  /// Documents styled by a cascade since the process started, rather than
  /// from the styles of documents like them; for tests and profiling.
  static int cascades = 0;
  static const int _maxSharedAtoms = 1 << 16;

  /// Parses [source], or returns `null` when it holds no `<svg>` element.
  /// Text is set in [fonts]; [currentColor] (ARGB) is the `color` of the
  /// root, which `currentColor` reads where the document sets none.
  static SvgImage? parse(
    String source, {
    SvgFonts fonts = SvgFonts.platform,
    int? currentColor,
    int depth = 0,
    bool record = true,
  }) {
    // An icon has a handful of nodes; the default lanes hold a thousand,
    // about 100 KB a picture. The lanes grow if more are needed.
    final memo = _shared();
    final atoms = memo.atoms;
    final pool = memo.pool;
    final arena = DocumentArena.xml(
      atoms,
      capacity: (source.length ~/ 32).clamp(16, 1024),
    );
    final document = SvgXmlParser(arena).parse(source);
    // The root's color, when given, is an author rule of its own.
    final rootColor = switch (currentColor) {
      final color? =>
        (((color & 0xFFFFFF) << 8) | (color >>> 24))
            .toRadixString(16)
            .padLeft(8, '0'),
      null => '',
    };
    final sheets = <String>[];
    var root = DocumentArena.noNode;
    final svg = arena.atoms.intern('svg');
    final filter = arena.atoms.intern('filter');
    final pattern = arena.atoms.intern('pattern');
    // Pattern tiles and most filters are rasterized at the resolution drawn
    // at.
    var rasterizes = false;
    final filters = <int>[];
    // Whether any element may show a picture or set text, so documents
    // with none, as most icons, are not walked again to find out.
    final imageTag = arena.atoms.intern('image');
    final feImage = arena.atoms.intern('feimage');
    final text = arena.atoms.intern('text');
    final typeName = arena.atoms.intern('type');
    var mayShowPictures = false;
    var mayHaveText = false;
    // `mix-blend-mode` is no presentation attribute: only a sheet or a
    // `style` attribute can set it; nor can a custom property be one.
    var mayBlend = false;
    var customProperties = false;
    for (final node in arena.descendants(document)) {
      final tag = arena.tagAtom[node];
      if (root == DocumentArena.noNode && tag == svg) root = node;
      if (tag == pattern) rasterizes = true;
      if (tag == filter) filters.add(node);
      if (tag == imageTag || tag == feImage) mayShowPictures = true;
      if (tag == text) mayHaveText = true;
      if (tag == Atoms.style && _isCss(arena.attribute(node, typeName))) {
        final sheet = arena.textContent(node);
        mayBlend = mayBlend || sheet.contains('blend');
        sheets.add(sheet);
      }
      if (mayBlend && customProperties) continue;
      if (arena.attribute(node, Atoms.style) case final inline?) {
        mayBlend = mayBlend || inline.contains('blend');
        customProperties = customProperties || inline.contains('--');
      }
    }
    if (root == DocumentArena.noNode) return null;
    customProperties = customProperties || sheets.isNotEmpty;
    // Every element of a picture is drawn, so all are styled in one pass;
    // past the first 800 a page's would be left for when something reads
    // them, one at a time, which costs more each.
    StyleEngine cascade() {
      cascades++;
      final engine = StyleEngine.svg(arena, pool: pool, sharedAtoms: true)
        ..styleOnDemand = false
        // Pictures without sheets of their own share the styles their
        // elements are given, as most icons are styled alike.
        ..sharesStylesAcrossDocuments = true;
      if (rootColor.isNotEmpty) {
        engine.addAuthorSheet('svg { color: #$rootColor }');
      }
      for (final sheet in sheets) {
        engine.addAuthorSheet(sheet);
      }
      engine.resolveAll();
      return engine;
    }

    // A document whose elements all stand where elements of one styled
    // before under the same sheets stood takes their styles, and those of
    // the copies its `<use>` elements show; the cascade runs only if
    // drawing meets a copy styled no other time.
    final remembers = SvgStyleMemo.remembersUnder(sheets);
    final remembered = switch (remembers) {
      true => memo.fill(arena, rootColor, sheets: sheets),
      false => null,
    };
    StyleEngine? engine;
    var instances = remembered;
    if (remembered == null) {
      engine = cascade();
      if (remembers) instances = memo.learn(arena, rootColor, sheets: sheets);
    }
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
    final renderer = switch (engine) {
      final styles? => SvgRenderer(
        arena: arena,
        styles: styles,
        text: fonts.stylerFor(arena.atoms),
        embeds: embeds,
        mayBlend: mayBlend,
        instances: instances,
        customProperties: customProperties,
      ),
      null => SvgRenderer.preStyled(
        arena: arena,
        pool: pool,
        styles: cascade,
        customProperties: customProperties,
        instances: instances,
        text: fonts.stylerFor(arena.atoms),
        embeds: embeds,
        mayBlend: mayBlend,
      ),
    };
    // Shown as an image, the picture's viewport is its own size.
    renderer.cssViewport = (width, height);
    rasterizes =
        rasterizes ||
        filters.any((filter) => !renderer.filterDrawsAsLayer(filter));
    final blurs = filters.isNotEmpty && !rasterizes;
    final image = SvgImage._(
      renderer,
      root,
      width,
      height,
      embeds,
      sized: declaredWidth != null || declaredHeight != null,
      record: record && !rasterizes,
      fixedFonts: fonts is PlatformSvgFonts,
      mayShowPictures: mayShowPictures,
      mayHaveText: mayHaveText,
      blurs: blurs,
    );
    // Recorded right after the parse returns, before anything awaited
    // after it, as a picture loaded is drawn in a later frame; a draw that
    // comes first records it then.
    scheduleMicrotask(image._recordSoon);
    return image;
  }

  /// Whether a `<style>` of [type] is CSS: one of another type is not
  /// read, as in Chrome.
  static bool _isCss(String? type) {
    if (type == null) return true;
    final name = type.split(';').first.trim().toLowerCase();
    return name.isEmpty || name == 'text/css';
  }

  void _recordSoon() {
    if (_recording == null) _recordIfFixed();
  }

  /// What the root holds, recorded once in its own user space, so drawing
  /// it at any size replays it (see [isRecorded]).
  ui.Picture? _recording;

  /// The viewport the recording was made in.
  var _recordedWidth = 0.0;
  var _recordedHeight = 0.0;

  /// Set once a recording read the resolution it was drawn at, which
  /// replaying it at another scale would get wrong, or failed.
  var _scaleBound = false;

  /// Whether the document is drawn by replaying what was recorded of it
  /// (as flutter_svg compiles a picture) rather than from its tree each
  /// time. It is recorded in a microtask [parse] schedules, or by its first
  /// draw when that comes before. It is unless it lays out in the box it is shown in (no
  /// `viewBox` and no size of its own), sets text in fonts a page may still
  /// be loading, or draws patterns or filters other than a blur, which are
  /// rasterized at the resolution drawn at. One that shows pictures is
  /// recorded when [loadImages] has made them, if all are bitmaps.
  bool get isRecorded => _recording != null;

  /// Whether every picture the document shows is a bitmap made by
  /// [loadImages].
  var _imagesSettled = false;

  bool get _recordable =>
      _record &&
      !_scaleBound &&
      (!hasImages || _imagesSettled) &&
      (_hasViewBox || _scales) &&
      (_fixedFonts || !hasText);

  /// Without a viewBox, a document with a size of its own lays out at that
  /// size and is scaled to the box; one with neither lays out in the box.
  bool get _scales => !_hasViewBox && _sized && width > 0 && height > 0;

  void _recordIfFixed() {
    if (!_recordable) return;
    final (width, height) = switch (_hasViewBox) {
      true => (0.0, 0.0),
      false => (this.width, this.height),
    };
    final viewport = ui.Rect.fromLTWH(0, 0, width, height);
    final (_, viewportWidth, viewportHeight) = _renderer.viewportOf(
      _root,
      viewport,
    );
    _renderer.readsResolution = false;
    final recorder = ui.PictureRecorder();
    try {
      _renderer.paintContent(
        ui.Canvas(recorder),
        _root,
        viewportWidth,
        viewportHeight,
      );
    } on Object {
      // Parsing does not fail for what drawing meets: the document is
      // drawn from its tree, where the error shows as it did before.
      _scaleBound = true;
      recorder.endRecording().dispose();
      return;
    }
    final picture = recorder.endRecording();
    if (_renderer.readsResolution) {
      _scaleBound = true;
      picture.dispose();
      return;
    }
    _recording = picture;
    _recordedWidth = viewportWidth;
    _recordedHeight = viewportHeight;
  }

  /// Drops what was recorded of the document, as when fonts its text is set
  /// in arrived; the next draw records it again.
  void invalidate() {
    _recording?.dispose();
    _recording = null;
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
    final dest = switch (_scales) {
      true => ui.Rect.fromLTWH(0, 0, width, height),
      false => target,
    };
    if (_scales) {
      canvas
        ..translate(target.left, target.top)
        ..scale(target.width / width, target.height / height);
    }
    if (_recording == null) _recordIfFixed();
    final recording = _recording;
    if (recording == null || dest.width <= 0 || dest.height <= 0) {
      _paintTree(canvas, dest, aspect);
      canvas.restore();
      return;
    }
    final (fit, viewportWidth, viewportHeight) = _renderer.viewportOf(
      _root,
      dest,
      aspect: aspect,
    );
    final sameViewport =
        viewportWidth == _recordedWidth && viewportHeight == _recordedHeight;
    if (!sameViewport) {
      _paintTree(canvas, dest, aspect);
      canvas.restore();
      return;
    }
    canvas.clipRect(dest);
    if (!fit.isIdentity) canvas.transform(fit.toMatrix4());
    canvas.drawPicture(recording);
    canvas.restore();
  }

  /// Draws the document from its tree; a filter whose shaders had not
  /// arrived yet draws it again when they do, as pictures arriving do.
  void _paintTree(ui.Canvas canvas, ui.Rect dest, String? aspect) {
    _renderer.waitsForShaders = false;
    _renderer.paint(canvas, _root, dest, aspect: aspect);
    if (!_renderer.waitsForShaders || _awaitsShaders) return;
    _awaitsShaders = true;
    SvgFilterShaders.whenLoaded(() {
      _awaitsShaders = false;
      invalidate();
      for (final listener in List.of(_listeners)) {
        listener();
      }
    });
  }

  var _awaitsShaders = false;

  late final bool _hasViewBox = _renderer.hasViewBox(_root);

  /// Whether the document paints in `currentColor` alone, so a picture of
  /// it can be tinted to any color when drawn.
  late final bool usesOnlyCurrentColor = _renderer.usesOnlyCurrentColor(
    _root,
  );

  /// Whether the document has a `viewBox`.
  bool get hasViewBox => _hasViewBox;

  /// Whether the root gives a width or a height of its own: one that does
  /// not, but has a `viewBox`, has no natural size, only the viewBox's
  /// ratio.
  bool get sizesItself => _sized;

  /// The `href`s of the pictures the document shows.
  late final List<String> _imageHrefs = switch (_mayShowPictures) {
    true => _renderer.imageHrefs(_root),
    false => const [],
  };

  /// Whether the document shows pictures that [loadImages] makes.
  bool get hasImages => _imageHrefs.isNotEmpty;

  /// Whether the document has text, whose look changes when fonts arrive.
  late final bool hasText = _mayHaveText && _renderer.hasText(_root);

  /// Makes the pictures the document shows: bitmaps and SVG pictures in
  /// `data:` URLs, and, with [fetch], those at other URLs, which an SVG
  /// shown as an image never loads (see [SvgImageEmbeds]). True when any
  /// was made: pictures drawn before are then stale, and listeners added
  /// with [addListener] are told.
  Future<bool> loadImages({SvgFetcher? fetch}) async {
    final made = await _embeds.load(_imageHrefs, fetch: fetch);
    _imagesSettled = _embeds.allBitmaps(_imageHrefs);
    if (made) invalidate();
    // Recorded now, as the pictures arrive, rather than by the next draw.
    if (_recording == null) _recordIfFixed();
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

  /// Stops [listener] being called as the picture changes.
  void removeListener(void Function() listener) => _listeners.remove(listener);
}
