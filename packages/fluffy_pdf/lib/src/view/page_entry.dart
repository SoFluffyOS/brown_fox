import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';
import 'package:fluffy_pdf/src/render/page_painter.dart';
import 'package:fluffy_pdf/src/render/page_picture.dart';
import 'package:fluffy_pdf/src/render/photo_path.dart';
import 'package:fluffy_pdf/src/view/page_raster.dart';

typedef _ImageKey = (int pattern, int image);

final class _LoadedImage {
  _LoadedImage(this.drawable, this.level, this.file, {this.photo});

  /// With the sharper part, if there is one.
  DrawableImage drawable;

  /// Eighths of the size for a file. For pixels, how much the engine shrank
  /// them, as a negative number: more is sharper in both cases.
  final int level;

  /// The file, to decode it again larger.
  final ImageData? file;

  /// Set if the engine decodes parts of it on demand.
  final ImageData? photo;

  /// The part that is sharper than the rest, in pixels at [detailLevel].
  ui.Rect detail = ui.Rect.zero;
  int detailLevel = 0;

  /// Replaces the sharper part.
  void show(ImageDetail? part) {
    drawable.detail?.image.dispose();
    drawable = DrawableImage(drawable.image, detail: part);
  }
}

/// Everything that is held to draw one page.
final class PageEntry {
  PageEntry(
    this.handle,
    this.index, {
    required this.paper,
    required this.visible,
    required this.onChange,
    required this.onSize,
  });

  final int handle;
  final int index;

  /// Told how large the page is, in points.
  final void Function(double width, double height) onSize;

  /// The color of the paper.
  final int paper;

  /// Finds the part of the page that is in view, in points.
  final ui.Rect Function() visible;

  /// Called when the page looks different.
  final void Function() onChange;

  PageContent? _content;
  GlyphImages? _glyphs;
  ui.Picture? _picture;
  final Map<_ImageKey, _LoadedImage> _images = {};

  /// The images that are waited for.
  final Set<RasterTicket> _awaited = {};
  double _wantedScale = 0;
  double _glyphScale = 0;
  double _recordedScale = 0;
  bool _isBusy = false;
  bool _isDisposed = false;
  bool _hasFailed = false;

  /// Shows the page if it is heavy.
  PageRaster? _raster;

  /// Whether nothing is left to do at the scale last asked for.
  bool get isReady => _hasFailed || (!_isBusy && hasPicture);

  bool get hasPicture => switch (_raster) {
    null => _picture != null,
    final raster => raster.hasImage,
  };

  ui.Path? _photos;

  /// Where the page has photos, in points, or null if there are none.
  ui.Path? get photos {
    final places = _content?.photos ?? const [];
    if (places.isEmpty) return null;
    return _photos ??= photoPath(places);
  }

  /// Uses [content], which came along with the document.
  Future<void> adopt(PageContent content) async {
    _wantedScale = content.scale;
    _isBusy = true;
    await _show(content);
    await _finish();
  }

  /// Makes the page sharp at [scale] pixels to the point. Returns null if
  /// there is nothing to start.
  Future<void>? load(double scale) {
    // The same scale worked out in another way may differ in the last digit.
    if (_hasFailed) return null;
    final isSame = (_wantedScale - scale).abs() < scale * 1e-6;
    if (!isSame) _wantedScale = scale;
    if (_isBusy) return null;
    final content = _content;
    if (isSame) {
      if (content == null || _nextDetail(content, scale) == null) return null;
    }
    _isBusy = true;
    return _finish();
  }

  /// Works until the page is right for the scale that was asked for last.
  Future<void> _finish() async {
    try {
      while (!_isDisposed) {
        final scale = _wantedScale;
        final content = _content;
        if (content == null) {
          final page = await EngineClient.instance.pageInView(
            handle,
            index,
            scale,
            paper: paper,
            isWanted: () => !_isDisposed,
          );
          if (page != null) await _show(page);
          continue;
        }
        final isSharp = _glyphScale == scale || content.ops.glyphColors.isEmpty;
        // Both at once: images are decoded elsewhere than glyphs.
        await (
          switch (isSharp) {
            true => Future<void>.value(),
            false => _sharpen(content, scale),
          },
          _loadImages(content, scale),
        ).wait;
        final hasDetails = await _loadDetails(content, scale);
        // Thin lines are drawn for one scale.
        if (hasDetails || _recordedScale != scale) _record(content);
        await _raster?.update(scale);
        if (scale == _wantedScale) break;
      }
    } on Object {
      _hasFailed = true;
      rethrow;
    } finally {
      _isBusy = false;
    }
  }

  Future<void> _show(PageContent content) async {
    if (_isDisposed) return EngineClient.instance.discardPage(content);
    _content = content;
    onSize(content.width, content.height);
    if (content.isHeavy) {
      final raster = _raster = PageRaster(
        handle: handle,
        index: index,
        width: content.width,
        height: content.height,
        paper: paper,
        visible: visible,
        onChange: onChange,
      )..ticket = content.raster;
      if (content.isDrawnByEngine) return raster.update(_wantedScale);
    }
    // The images may need a moment, so they start before the glyphs.
    final images = _loadImages(content, content.scale);
    await _useGlyphs(content, content.sprites, content.scale);
    await images;
  }

  Future<void> _sharpen(PageContent content, double scale) async {
    final sprites = await EngineClient.instance.sprites(handle, index, scale);
    if (sprites == null || _isDisposed) return;
    await _useGlyphs(content, sprites, scale);
  }

  Future<void> _useGlyphs(
    PageContent content,
    GlyphSprites sprites,
    double scale,
  ) async {
    _glyphScale = scale;
    final preparing = GlyphImages.prepare(sprites, scale, content.ops);
    final GlyphImages glyphs;
    // Waiting even for a finished future could miss a frame.
    if (preparing is GlyphImages) {
      glyphs = preparing;
    } else {
      glyphs = await preparing;
    }
    if (_isDisposed) return glyphs.dispose();
    _glyphs?.dispose();
    _glyphs = glyphs;
    _record(content);
  }

  void _record(PageContent content) {
    final glyphs = _glyphs;
    if (glyphs == null) return;
    _recordedScale = _wantedScale;
    _picture?.dispose();
    _picture = recordPage(
      content.ops,
      glyphs,
      (pattern, image) => _images[(pattern, image)]?.drawable,
      size: ui.Size(content.width, content.height),
      scale: _wantedScale,
    );
    final raster = _raster;
    if (raster == null) return onChange();
    raster.picture = _picture;
    unawaited(raster.update(_wantedScale));
  }

  Future<void> _loadImages(PageContent content, double scale) async {
    final loads = <Future<bool>>[
      for (final (i, slot) in content.images.indexed)
        _loadImage(content, (-1, i), slot, scale),
      for (final (p, pattern) in content.ops.patterns.indexed)
        for (final (i, slot) in pattern.images.indexed)
          _loadImage(content, (p, i), slot, scale),
    ];
    if (loads.isEmpty) return;
    final results = await Future.wait(loads);
    if (_isDisposed || !results.contains(true)) return;
    _record(content);
  }

  /// Decodes the photos of the page as large as they come, so that they are
  /// sharp at once when the page is zoomed. Returns null if they are already,
  /// or would take too much memory.
  Future<void>? prepareZoom() {
    final content = _content;
    if (content == null || _isBusy || _raster != null) return null;
    final small = <_ImageKey, ImageData>{};
    var pixels = 0;
    for (final MapEntry(:key, value: image) in _images.entries) {
      final file = image.file;
      if (file == null) continue;
      pixels += file.width * file.height;
      if (image.level < 8) small[key] = file;
    }
    if (small.isEmpty || pixels > _maxPrepared) return null;
    _isBusy = true;
    return _enlarge(content, small);
  }

  Future<void> _enlarge(
    PageContent content,
    Map<_ImageKey, ImageData> files,
  ) async {
    try {
      for (final MapEntry(:key, value: file) in files.entries) {
        final drawable = await prepareImage(file, 8);
        if (drawable == null) continue;
        if (_isDisposed) return drawable.dispose();
        _images[key]?.drawable.dispose();
        _images[key] = _LoadedImage(drawable, 8, file);
      }
      _record(content);
    } finally {
      _isBusy = false;
    }
    // Another scale may have been asked for in the meantime.
    if (_wantedScale != _glyphScale) await _finish();
  }

  static const int _maxPrepared = 3000000;

  Future<bool> _loadImage(
    PageContent content,
    _ImageKey key,
    ImageSlot slot,
    double scale,
  ) async {
    final (pattern, image) = key;
    final known = _images[key];
    if (known?.photo != null) return false;
    final perPixel = slot.pixelsPerPoint / scale;
    var file = known?.file;
    if (file == null && known != null) {
      final shrink = math.max(1, perPixel.floor());
      if (known.level >= -shrink) return false;
    }
    if (file != null && known != null) {
      final eighths = fittingEighths(
        file.width,
        file.height,
        eighthsFor(file.width, file.width / perPixel),
      );
      if (known.level >= eighths) return false;
    }
    if (pattern < 0) file ??= content.ready[image];
    final data =
        file ??
        await EngineClient.instance.image(
          handle,
          index,
          image,
          scale,
          pattern: pattern,
        );
    if (data == null) return false;
    if (_isDisposed) {
      EngineClient.instance.discardImage(data);
      return false;
    }
    final level = switch (data) {
      ImageData(photo: final photo?) => photo.eighths,
      ImageData(isEncoded: true) => fittingEighths(
        data.width,
        data.height,
        eighthsFor(data.width, data.width / perPixel),
      ),
      _ => -math.max(1, perPixel.floor()),
    };
    final ticket = data.photo?.ticket;
    if (ticket != null) _awaited.add(ticket);
    final drawable = await prepareImage(data, level);
    _awaited.remove(ticket);
    if (drawable == null) return false;
    if (_isDisposed) {
      drawable.dispose();
      return false;
    }
    known?.drawable.dispose();
    _images[key] = _LoadedImage(
      drawable,
      level,
      switch (data.isEncoded) {
        true => data,
        false => null,
      },
      photo: switch (data.photo) {
        null => null,
        _ => data,
      },
    );
    return true;
  }

  /// The most pixels of a photo that are kept as its sharper part.
  static const double _maxDetail = 6e6;

  /// How many more pixels are decoded on each side.
  static const double _margin = 96;

  /// Finds a photo that is not sharp where it is in view, and the part and
  /// size it is needed at. An empty part is one to drop.
  (int, _LoadedImage, ui.Rect, int)? _nextDetail(
    PageContent content,
    double scale,
  ) {
    for (final (index, slot) in content.images.indexed) {
      final loaded = _images[(-1, index)];
      final photo = loaded?.photo;
      final place = slot.place;
      if (loaded == null || photo == null || place == null) continue;
      var level = eighthsFor(
        photo.width,
        photo.width * scale / slot.pixelsPerPoint,
      );
      final view = _inSquare(visible(), place);
      var part = _part(photo, view, level);
      while (level > loaded.level + 1 &&
          (part.width * part.height > _maxDetail ||
              part.longestSide + 2 * _margin > maxImageSide)) {
        level--;
        part = _part(photo, view, level);
      }
      if (level <= loaded.level || part.isEmpty) {
        if (loaded.detail.isEmpty) continue;
        return (index, loaded, ui.Rect.zero, 0);
      }
      final has = loaded.detail;
      final isCovered =
          loaded.detailLevel == level &&
          has.left <= part.left &&
          has.top <= part.top &&
          has.right >= part.right &&
          has.bottom >= part.bottom;
      if (isCovered) continue;
      // Some more than what is in view lets the page move a bit.
      final all = _part(photo, const ui.Rect.fromLTWH(0, 0, 1, 1), level);
      return (index, loaded, part.inflate(_margin).intersect(all), level);
    }
    return null;
  }

  /// The box around what is in [view], in the unit square that [place] turns
  /// into points.
  static ui.Rect _inSquare(ui.Rect view, List<double> place) {
    final [a, b, c, d, e, f] = place;
    final area = a * d - b * c;
    if (view.isEmpty || area == 0) return ui.Rect.zero;
    var box = ui.Rect.zero;
    for (final (i, corner) in [
      view.topLeft,
      view.topRight,
      view.bottomLeft,
      view.bottomRight,
    ].indexed) {
      final x = corner.dx - e;
      final y = corner.dy - f;
      final at = ui.Offset((x * d - y * c) / area, (y * a - x * b) / area);
      final point = ui.Rect.fromPoints(at, at);
      box = switch (i) {
        0 => point,
        _ => box.expandToInclude(point),
      };
    }
    final part = box.intersect(const ui.Rect.fromLTWH(0, 0, 1, 1));
    if (part.width <= 0 || part.height <= 0) return ui.Rect.zero;
    return part;
  }

  static ui.Rect _part(ImageData photo, ui.Rect square, int level) {
    final width = photoSize(photo.width, level);
    final height = photoSize(photo.height, level);
    return ui.Rect.fromLTRB(
      (square.left * width).floorToDouble(),
      (square.top * height).floorToDouble(),
      (square.right * width).ceilToDouble(),
      (square.bottom * height).ceilToDouble(),
    );
  }

  /// Decodes the parts of photos in view as sharp as the view shows them.
  /// Returns whether anything changed.
  Future<bool> _loadDetails(PageContent content, double scale) async {
    var hasChanged = false;
    while (!_isDisposed && scale == _wantedScale) {
      final next = _nextDetail(content, scale);
      if (next == null) break;
      final (index, loaded, part, level) = next;
      loaded
        ..detail = part
        ..detailLevel = level;
      hasChanged = true;
      final photo = loaded.photo;
      if (part.isEmpty || photo == null) {
        loaded.show(null);
        continue;
      }
      final ticket = await EngineClient.instance.photo(
        PhotoCall(
          handle,
          this.index,
          index,
          level,
          left: part.left.toInt(),
          top: part.top.toInt(),
          width: part.width.toInt(),
          height: part.height.toInt(),
        ),
      );
      if (ticket == null) break;
      if (_isDisposed) {
        EngineClient.instance.discard(ticket);
        return false;
      }
      _awaited.add(ticket);
      final image = await receive(ticket);
      _awaited.remove(ticket);
      if (_isDisposed) {
        image.dispose();
        return false;
      }
      final width = photoSize(photo.width, level);
      final height = photoSize(photo.height, level);
      loaded.show((
        image: image,
        place: ui.Rect.fromLTRB(
          part.left / width,
          part.top / height,
          part.right / width,
          part.bottom / height,
        ),
      ));
    }
    return hasChanged && !_isDisposed;
  }

  /// Draws the page on [canvas], whose unit is a device pixel, with its corner
  /// at [corner].
  void paint(ui.Canvas canvas, ui.Offset corner, double scale) {
    final raster = _raster;
    if (raster != null) {
      final isSharp = raster.paint(canvas, corner, scale);
      if (!isSharp && !_isBusy) unawaited(raster.update(_wantedScale));
      return;
    }
    final picture = _picture;
    if (picture == null) return;
    canvas
      ..save()
      ..translate(corner.dx, corner.dy)
      ..scale(scale)
      ..drawPicture(picture)
      ..restore();
  }

  void dispose() {
    _isDisposed = true;
    _awaited.forEach(EngineClient.instance.giveUp);
    _raster?.dispose();
    _picture?.dispose();
    _picture = null;
    _glyphs?.dispose();
    _glyphs = null;
    for (final image in _images.values) {
      image.drawable.dispose();
    }
    _images.clear();
  }
}
