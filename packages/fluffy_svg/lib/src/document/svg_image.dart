import 'dart:async';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_svg/src/document/svg_background.dart';
import 'package:fluffy_svg/src/document/svg_image_embeds.dart';
import 'package:fluffy_svg/src/document/svg_parsed_document.dart';
import 'package:fluffy_svg/src/document/svg_style_memo.dart';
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
    required bool blurs,
  }) : _blurs = blurs,
       _sized = sized,
       _record = record,
       _fixedFonts = fixedFonts,
       _mayShowPictures = mayShowPictures,
       _mayHaveText = mayHaveText;

  /// See [SvgImageDrawing.blurs].
  final bool _blurs;

  final bool _mayShowPictures;
  final bool _mayHaveText;

  /// Whether the root gives a width or a height of its own.
  final bool _sized;

  /// Whether the document may be recorded once and replayed (see
  /// [SvgImageDrawing.isRecorded]).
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

  static const int _maxSharedAtoms = 1 << 16;

  /// Parses [source], or returns `null` when it holds no `<svg>` element.
  /// Text is set in [fonts]; [currentColor] is the `color` of the root,
  /// which `currentColor` reads where the document sets none (black when
  /// `null`).
  static SvgImage? parse(
    String source, {
    SvgFonts fonts = SvgFonts.platform,
    ui.Color? currentColor,
  }) => parseSvgImage(
    source,
    fonts: fonts,
    currentColor: currentColor?.toARGB32(),
  );

  /// Parses [source] as [parse] does, on another isolate, so the root
  /// isolate, which runs the app's frames, only records the picture, from
  /// path data already read into numbers: about half of what a large
  /// file costs it parsed in place. The round trip costs the root isolate
  /// about as much as parsing a few kilobytes, and the document is styled
  /// alone, not from the styles of documents like it, so a small one is
  /// better parsed in place. Where isolates cannot run (the web) it is
  /// parsed in place.
  static Future<SvgImage?> parseInBackground(
    String source, {
    SvgFonts fonts = SvgFonts.platform,
    ui.Color? currentColor,
  }) => parseSvgImageInBackground(
    source,
    fonts: fonts,
    currentColor: currentColor?.toARGB32(),
  );

  static SvgImage _finish(
    SvgParsedDocument parsed, {
    required SvgFonts fonts,
    required int depth,
    required bool record,
  }) {
    final arena = parsed.arena;
    final embeds = SvgImageEmbeds(fonts, depth: depth);
    final renderer = switch (parsed.engine) {
      final styles? => SvgRenderer(
        arena: arena,
        styles: styles,
        text: fonts.stylerFor(arena.atoms),
        embeds: embeds,
        mayBlend: parsed.mayBlend,
        instances: parsed.instances,
        customProperties: parsed.customProperties,
      ),
      null => SvgRenderer.preStyled(
        arena: arena,
        pool: parsed.pool,
        styles: parsed.cascade,
        customProperties: parsed.customProperties,
        instances: parsed.instances,
        text: fonts.stylerFor(arena.atoms),
        embeds: embeds,
        mayBlend: parsed.mayBlend,
      ),
    };
    if (parsed.paths case final paths?) renderer.readPaths(paths);
    // Shown as an image, the picture's viewport is its own size.
    renderer.cssViewport = (parsed.width, parsed.height);
    final rasterizes =
        parsed.rasterizes ||
        parsed.filters.any((filter) => !renderer.filterDrawsAsLayer(filter));
    final blurs = parsed.filters.isNotEmpty && !rasterizes;
    final image = SvgImage._(
      renderer,
      parsed.root,
      parsed.width,
      parsed.height,
      embeds,
      sized: parsed.sized,
      record: record && !rasterizes,
      fixedFonts: fonts is PlatformSvgFonts,
      mayShowPictures: parsed.mayShowPictures,
      mayHaveText: parsed.mayHaveText,
      blurs: blurs,
    );
    // Recorded right after the parse returns, before anything awaited
    // after it, as a picture loaded is drawn in a later frame; a draw that
    // comes first records it then.
    scheduleMicrotask(image._recordSoon);
    return image;
  }

  void _recordSoon() {
    if (_recording == null) _recordIfFixed();
  }

  /// What the root holds, recorded once in its own user space, so drawing
  /// it at any size replays it (see [SvgImageDrawing.isRecorded]).
  ui.Picture? _recording;

  /// The viewport the recording was made in.
  var _recordedWidth = 0.0;
  var _recordedHeight = 0.0;

  /// Set once a recording read the resolution it was drawn at, which
  /// replaying it at another scale would get wrong, or failed.
  var _scaleBound = false;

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
  /// shown as an image never loads. True when any was made: pictures drawn
  /// before are then stale, and listeners added with [addListener] are
  /// told.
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

/// Documents styled by a cascade since the process started, rather than
/// from the styles of documents like them; for tests and profiling.
int get svgDocumentCascades => SvgParsedDocument.cascades;
set svgDocumentCascades(int count) => SvgParsedDocument.cascades = count;

/// [SvgImage.parse] with [currentColor] as ARGB, for an embedder: [depth]
/// counts the documents this one is nested in by `<image>`, and [record]
/// off keeps it from being recorded and replayed.
SvgImage? parseSvgImage(
  String source, {
  SvgFonts fonts = SvgFonts.platform,
  int? currentColor,
  int depth = 0,
  bool record = true,
}) {
  final parsed = SvgParsedDocument.parse(
    source,
    memo: SvgImage._shared(),
    currentColor: currentColor,
  );
  if (parsed == null) return null;
  return SvgImage._finish(parsed, fonts: fonts, depth: depth, record: record);
}

/// [SvgImage.parseInBackground] with [currentColor] as ARGB, for an
/// embedder; [record] as for [parseSvgImage].
Future<SvgImage?> parseSvgImageInBackground(
  String source, {
  SvgFonts fonts = SvgFonts.platform,
  int? currentColor,
  bool record = true,
}) async {
  final parsed = await runInBackground(
    () => SvgParsedDocument.parse(
      source,
      memo: SvgStyleMemo(svgDocumentAtoms(), StylePool()),
      currentColor: currentColor,
      learn: false,
      readPaths: true,
    ),
  );
  if (parsed == null) return null;
  return SvgImage._finish(parsed, fonts: fonts, depth: 0, record: record);
}

/// How an [SvgImage] is drawn, for an engine that draws it and for tests.
extension SvgImageDrawing on SvgImage {
  /// Whether filters blur what the document draws, as badges shadow their
  /// text: the blur is worked out each time the vectors are rasterized,
  /// so a widget draws such a picture from a bitmap even when asked for
  /// vectors.
  bool get blurs => _blurs;

  /// Whether the document is drawn by replaying what was recorded of it
  /// (as flutter_svg compiles a picture) rather than from its tree each
  /// time. It is recorded in a microtask [parse] schedules, or by its first
  /// draw when that comes before. It is unless it lays out in the box it is shown in (no
  /// `viewBox` and no size of its own), sets text in fonts a page may still
  /// be loading, or draws patterns or filters other than a blur, which are
  /// rasterized at the resolution drawn at. One that shows pictures is
  /// recorded when [loadImages] has made them, if all are bitmaps.
  bool get isRecorded => _recording != null;
}
