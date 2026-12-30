import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/engine_client.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/view/page_entry.dart';
import 'package:fluffy_pdf/src/view/page_layout.dart';
import 'package:flutter/foundation.dart';

/// What part of a document a view shows, and the pages it holds for that.
///
/// Notifies its listeners when the view has to be painted again.
final class PdfViewport extends ChangeNotifier {
  PdfViewport(
    OpenedDocument document, {
    required this.maxZoom,
    required this.paper,
    this.minZoom = 1,
  }) : handle = document.handle,
       layout = PageLayout(document.pageCount, document.firstSizes) {
    _first = document.first;
  }

  final int handle;
  final PageLayout layout;

  /// The color of the paper.
  final ui.Color paper;
  double maxZoom;
  double minZoom;

  /// Paints over a page. The unit of the canvas is a point of the page.
  void Function(ui.Canvas canvas, int page)? overlay;

  bool _isDark = false;

  /// Whether the pages are shown light on dark.
  bool get isDark => _isDark;

  set isDark(bool value) {
    if (value == _isDark) return;
    _isDark = value;
    notifyListeners();
  }

  /// Called when another page fills the view.
  void Function(int page)? onPage;

  Object? _first;
  int _firstIndex = 0;
  ui.Size _view = ui.Size.zero;
  double _pixelRatio = 1;
  double _zoom = 1;
  ui.Offset _offset = ui.Offset.zero;
  int _page = 0;

  /// Where the view stopped last, if it stops at each row.
  int _row = 0;
  bool _isMoving = false;
  bool _isScaling = false;
  bool _isDisposed = false;
  bool _isReadingSizes = false;
  Timer? _pause;
  Timer? _idle;
  final Map<int, PageEntry> _entries = {};

  ui.Size get view => _view;

  double get zoom => _zoom;

  /// The corner of the view, in zoomed logical pixels from the top left
  /// corner of the first page.
  ui.Offset get offset => _offset;

  /// The page that fills most of the upper half of the view.
  int get page => _page;

  ui.Offset get maxOffset {
    final size = layout.size * _zoom;
    return ui.Offset(
      math.max(0, size.width - _view.width),
      math.max(0, size.height - _view.height),
    );
  }

  /// Whether the view stops at each row of pages.
  bool get isPaged => layout.arrangement.isPaged;

  /// Whether a finger or an animation is moving the view.
  bool get isMoving => _isMoving;

  set isMoving(bool value) {
    if (_isMoving == value) return;
    _isMoving = value;
    _row = _middleRow();
    if (value) return;
    _isScaling = false;
    _pause?.cancel();
    _load();
    // Heavy pages are drawn again at the scale they ended up at.
    notifyListeners();
  }

  /// Shows the page at [index] once the size of the view is known.
  void startAt(int index, {double zoom = 1}) {
    _firstIndex = _page = index.clamp(0, layout.count - 1);
    _zoom = math.max(minZoom, math.min(zoom, maxZoom));
  }

  /// Sets the size of the view in logical pixels.
  void resize(ui.Size view, double pixelRatio, PageArrangement arrangement) {
    final isSame =
        view == _view &&
        pixelRatio == _pixelRatio &&
        arrangement == layout.arrangement;
    if (isSame || view.isEmpty) return;
    final place = _anchor();
    _view = view;
    _pixelRatio = pixelRatio;
    layout.place(view, arrangement);
    _restore(place);
    _load();
  }

  /// The page that is to stay where it is, and which part of it: at the top
  /// of the view, or in its middle if the pages don't run downwards.
  (int, ui.Offset)? _anchor() {
    if (_view.isEmpty) return null;
    final at = (_offset + _fixedPoint) / _zoom;
    final page = layout.pageAt(at);
    final rect = layout.rect(page);
    return (
      page,
      ui.Offset(
        (at.dx - rect.left) / rect.width,
        (at.dy - rect.top) / rect.height,
      ),
    );
  }

  bool get _runsDown => !layout.isSideways && !isPaged;

  ui.Offset get _fixedPoint => switch (_runsDown) {
    true => ui.Offset.zero,
    false => _view.center(ui.Offset.zero),
  };

  void _restore((int, ui.Offset)? place) {
    if (place == null) {
      _offset = offsetOf(_page);
    } else {
      final (page, share) = place;
      final rect = layout.rect(page);
      final at =
          (rect.topLeft +
                  ui.Offset(share.dx * rect.width, share.dy * rect.height)) *
              _zoom -
          _fixedPoint;
      _offset = switch (_runsDown) {
        true => _clamped(ui.Offset(_offset.dx, at.dy)),
        false => _resting(layout.rowOf(page), at),
      };
    }
    _findPage();
  }

  /// Keeps [offset] on the pages. What is smaller than the view is in the
  /// middle of it, but the first page is always at the edge.
  ui.Offset _clamped(ui.Offset offset) {
    if (isPaged) {
      final first = _restingRange(0);
      final range = first.expandToInclude(_restingRange(layout.rowCount - 1));
      return ui.Offset(
        offset.dx.clamp(range.left, range.right),
        offset.dy.clamp(range.top, range.bottom),
      );
    }
    final size = layout.size * _zoom;
    double clamp(double value, double free, {required bool isAlong}) {
      if (free >= 0) return value.clamp(0, free);
      if (!isAlong) return free / 2;
      return switch (layout.isSideways && layout.arrangement.isRightToLeft) {
        true => free,
        false => 0,
      };
    }

    return ui.Offset(
      clamp(
        offset.dx,
        size.width - _view.width,
        isAlong: layout.isSideways,
      ),
      clamp(
        offset.dy,
        size.height - _view.height,
        isAlong: !layout.isSideways,
      ),
    );
  }

  /// Keeps [offset] within [row] if the view stops at each.
  ui.Offset _resting(int row, ui.Offset offset) {
    if (!isPaged) return _clamped(offset);
    final range = _restingRange(row);
    return ui.Offset(
      offset.dx.clamp(range.left, range.right),
      offset.dy.clamp(range.top, range.bottom),
    );
  }

  /// The offsets at which nothing but [row] is in view.
  ui.Rect _restingRange(int row) {
    final slot = layout.slot(row);
    final corner = slot.topLeft * _zoom;
    final freeX = slot.width * _zoom - _view.width;
    final freeY = slot.height * _zoom - _view.height;
    // What is smaller than the view is in the middle of it.
    final left = corner.dx + math.min(0, freeX / 2);
    final top = corner.dy + math.min(0, freeY / 2);
    return ui.Rect.fromLTWH(
      left,
      top,
      math.max(0, freeX),
      math.max(0, freeY),
    );
  }

  int _middleRow() => layout.rowAt(
    layout.along((_offset + _view.center(ui.Offset.zero)) / _zoom),
  );

  /// Where a view that stops at each row comes to rest when fingers leave it
  /// with [velocity]. Null if it can glide on within the row.
  ui.Offset? restingPlace(ui.Offset velocity) {
    final inside = _resting(_row, _offset);
    // How far it was pulled over the edge, and how fast, towards the end.
    final sign = switch (layout.isSideways &&
        layout.arrangement.isRightToLeft) {
      true => -1.0,
      false => 1.0,
    };
    double along(ui.Offset value) => switch (layout.isSideways) {
      true => value.dx * sign,
      false => value.dy,
    };
    final pulled = along(_offset - inside);
    if (pulled.abs() < 0.5) {
      if (_zoom > 1.001) return null;
      return inside;
    }
    final length = switch (layout.isSideways) {
      true => _view.width,
      false => _view.height,
    };
    final speed = along(velocity);
    final isThrown = speed.abs() > 200;
    final turns = switch (isThrown) {
      true => speed.sign == pulled.sign,
      false => pulled.abs() > length * 0.4,
    };
    if (!turns) return inside;
    final row = (_row + pulled.sign.toInt()).clamp(0, layout.rowCount - 1);
    return _resting(row, _offset);
  }

  /// Moves the view, but not away from the row it is at.
  bool moveWithinRow(ui.Offset offset) => moveTo(_resting(_row, offset));

  /// The page to turn to, [step] rows further on.
  int pageAfter(int step) => layout.firstOf(
    (layout.rowOf(_page) + step).clamp(0, layout.rowCount - 1),
  );

  /// Moves the view. Returns whether it did.
  bool moveTo(ui.Offset offset) {
    final next = _clamped(offset);
    if (next == _offset) return false;
    _offset = next;
    _findPage();
    _load();
    notifyListeners();
    return true;
  }

  /// Zooms so that what is at [focal] in the view stays there.
  void zoomTo(double zoom, ui.Offset focal, {ui.Offset? from}) {
    final next = math.max(minZoom, math.min(zoom, maxZoom));
    final start = from ?? focal;
    final offset = (_offset + start) * (next / _zoom) - focal;
    if (next != _zoom) {
      _zoom = next;
      if (_isMoving) {
        _isScaling = true;
        // Fingers can rest without letting go.
        _pause?.cancel();
        _pause = Timer(const Duration(milliseconds: 120), () {
          _isScaling = false;
          _load();
        });
      }
    }
    _offset = _resting(_row, offset);
    _findPage();
    _load();
    notifyListeners();
  }

  /// The offset that puts the page at [index] at the start of the view, or the
  /// point ([x], [y]) of it.
  ui.Offset offsetOf(int index, {double? x, double? y}) {
    final rect = layout.rect(index);
    final scale = layout.scale(index);
    final isMirrored = layout.isSideways && layout.arrangement.isRightToLeft;
    final left = switch (x) {
      final x? => (rect.left + x * scale) * _zoom,
      null when !layout.isSideways => _offset.dx,
      null when isMirrored => rect.right * _zoom - _view.width,
      null => rect.left * _zoom,
    };
    final top = switch (y) {
      null when layout.isSideways => _offset.dy,
      _ => (rect.top + (y ?? 0) * scale) * _zoom,
    };
    return _resting(layout.rowOf(index), ui.Offset(left, top));
  }

  void jumpTo(int index, {double? x, double? y}) {
    if (layout.count == 0) return;
    moveTo(offsetOf(index.clamp(0, layout.count - 1), x: x, y: y));
  }

  /// The page at [position] in the view, and where on it that is in points.
  (int, ui.Offset)? hit(ui.Offset position) {
    final at = (_offset + position) / _zoom;
    final page = layout.pageAt(at);
    final rect = layout.rect(page);
    if (!rect.contains(at)) return null;
    return (page, (at - rect.topLeft) / layout.scale(page));
  }

  /// Where [position] in the view is on [page] in points, or the closest place
  /// if it is not on it.
  ui.Offset pointOn(int page, ui.Offset position) {
    final rect = layout.rect(page);
    final at = (_offset + position) / _zoom - rect.topLeft;
    return ui.Offset(
          at.dx.clamp(0, rect.width),
          at.dy.clamp(0, rect.height),
        ) /
        layout.scale(page);
  }

  /// Logical pixels to a point of [page].
  double scaleOf(int page) => layout.scale(page) * _zoom;

  /// The page closest to [position] in the view, and where that is in points
  /// from the corner of the page, which may be outside of it.
  (int, ui.Offset) closest(ui.Offset position) {
    final at = (_offset + position) / _zoom;
    final page = layout.pageAt(at);
    return (page, (at - layout.rect(page).topLeft) / layout.scale(page));
  }

  /// Where the point [at] of [page] is in the view.
  ui.Offset positionOf(int page, ui.Offset at) =>
      (layout.rect(page).topLeft + at * layout.scale(page)) * _zoom - _offset;

  /// Where [page] is in the view.
  ui.Rect pageRect(int page) {
    final rect = layout.rect(page);
    return (rect.topLeft * _zoom - _offset) & (rect.size * _zoom);
  }

  /// The first and the last page in view.
  (int, int) get visiblePages => _visible();

  /// Moves as little as needed to show [box] of [page], in points.
  ui.Offset offsetToShow(int page, ui.Rect box) {
    final part = ui.Rect.fromPoints(
      positionOf(page, box.topLeft),
      positionOf(page, box.bottomRight),
    );
    final isInView =
        part.left >= 0 &&
        part.top >= 0 &&
        part.right <= _view.width &&
        part.bottom <= _view.height;
    if (isInView) return _offset;
    return _resting(
      layout.rowOf(page),
      _offset + part.center - ui.Offset(_view.width / 2, _view.height / 3),
    );
  }

  void _findPage() {
    final row = _middleRow();
    if (!_isMoving) _row = row;
    final page = layout.firstOf(row);
    if (page == _page) return;
    _page = page;
    _isShort = false;
    onPage?.call(page);
  }

  double _scaleOf(int index) => layout.scale(index) * _zoom * _pixelRatio;

  (int, int) _visible() {
    final a = layout.along((_offset + const ui.Offset(0.5, 0.5)) / _zoom);
    final b = layout.along(
      (_offset + ui.Offset(_view.width - 0.5, _view.height - 0.5)) / _zoom,
    );
    return (
      layout.firstOf(layout.rowAt(math.min(a, b))),
      layout.lastOf(layout.rowAt(math.max(a, b))),
    );
  }

  /// Whether the device ran low on memory since the view came to this page.
  bool _isShort = false;

  /// Drops the pages out of sight. They aren't loaded ahead again before the
  /// view moves on.
  void freeMemory() {
    _isShort = true;
    _idle?.cancel();
    _load();
  }

  /// What changed pages looked like, until they are read again.
  final Map<int, PageEntry> _outdated = {};

  /// Whether all the pages in view can be seen.
  bool get isShown {
    if (_view.isEmpty) return false;
    final (from, to) = _visible();
    for (var index = from; index <= to; index++) {
      if (!(_entries[index]?.hasPicture ?? false)) return false;
    }
    return true;
  }

  /// Reads [pages] again, because they were changed.
  void reload(Set<int> pages) {
    for (final index in pages) {
      final entry = _entries.remove(index);
      if (entry == null) continue;
      if (!entry.hasPicture) {
        entry.dispose();
        continue;
      }
      _outdated.remove(index)?.dispose();
      _outdated[index] = entry;
    }
    _load();
  }

  /// Whether [page] shows the last change to it.
  bool isRedrawn(int page) =>
      !_outdated.containsKey(page) || (_entries[page]?.hasPicture ?? false);

  void _dropOutdated() => _outdated.removeWhere((index, entry) {
    final now = _entries[index];
    if (now != null && !now.hasPicture) return false;
    entry.dispose();
    return true;
  });

  /// The pages that are held.
  @visibleForTesting
  Iterable<int> get held => _entries.keys;

  /// Loads what the view needs next: what can be seen first, then the pages
  /// around it, then the sizes of the other pages.
  void _load() {
    if (_isDisposed || _view.isEmpty) return;
    final (from, to) = _visible();
    final around = switch (_isShort) {
      true => 0,
      // One row in either direction.
      false => layout.perRow,
    };
    _entries.removeWhere((index, entry) {
      if (index >= from - around && index <= to + around) return false;
      entry.dispose();
      return true;
    });
    if (_first case final Object first) {
      _first = null;
      _adopt(first);
    }
    var isWaiting = false;
    final visible = _byDistance(from, to);
    for (final index in visible) {
      final entry = _entry(index);
      // Until fingers rest, blurred glyphs will do.
      if (_isScaling && entry.hasPicture) continue;
      _follow(entry.load(_scaleOf(index)));
      if (!entry.isReady) isWaiting = true;
      // What is looked at first gets all the cores until it shows.
      if (!entry.hasPicture) return;
    }
    if (isWaiting || _isScaling) return;
    if (_isShort) return unawaited(_readSizes());
    for (final index in [
      for (var i = 1; i <= layout.perRow; i++) to + i,
      for (var i = 1; i <= layout.perRow; i++) from - i,
    ]) {
      if (index < 0 || index >= layout.count) continue;
      final entry = _entry(index);
      // Not zoomed: a sharp page out of sight is a waste of memory.
      if (!entry.hasPicture) {
        _follow(entry.load(layout.scale(index) * _pixelRatio));
      }
      if (!entry.isReady) return;
    }
    unawaited(_readSizes());
    _idle?.cancel();
    if (_isMoving) return;
    _idle = Timer(const Duration(milliseconds: 300), () {
      _follow(_entries[visible.first]?.prepareZoom());
    });
  }

  /// The pages from [from] to [to], the ones that take up most of the view
  /// first.
  List<int> _byDistance(int from, int to) {
    double shown(int index) {
      final part = _visiblePart(index).size * layout.scale(index);
      return part.width * part.height;
    }

    final pages = [for (var i = from; i <= to; i++) i];
    if (pages.length < 2) return pages;
    return pages..sort((a, b) => shown(b).compareTo(shown(a)));
  }

  void _follow(Future<void>? loading) {
    if (loading == null) return;
    unawaited(loading.then((_) => _loaded(), onError: _failed));
  }

  void _failed(Object error, StackTrace stack) {
    if (_isDisposed) return;
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'fluffy_pdf',
        context: ErrorDescription('while loading a page'),
      ),
    );
    _loaded();
  }

  bool _isQueued = false;

  /// Goes on with what is to be loaded next.
  void _loaded() {
    if (_isQueued || _isDisposed) return;
    _isQueued = true;
    scheduleMicrotask(() {
      _isQueued = false;
      _load();
    });
  }

  PageEntry _entry(int index) => _entries[index] ??= PageEntry(
    handle,
    index,
    paper: paper.toARGB32(),
    visible: () => _visiblePart(index),
    onChange: _changed,
    onSize: (width, height) => _resizePage(index, width, height),
  );

  /// Makes room for the page at [index] if it came before the sizes did.
  void _resizePage(int index, double width, double height) {
    if (_isDisposed || index < layout.known) return;
    final place = _anchor();
    if (!layout.resize(index, Float32List.fromList([width, height]))) return;
    _restore(place);
    notifyListeners();
  }

  /// The part of the page at [index] that is in view, in points.
  ui.Rect _visiblePart(int index) {
    final rect = layout.rect(index);
    final part = ((_offset / _zoom) & (_view / _zoom)).intersect(rect);
    if (part.width <= 0 || part.height <= 0) return ui.Rect.zero;
    final scale = layout.scale(index);
    return ui.Rect.fromLTRB(
      (part.left - rect.left) / scale,
      (part.top - rect.top) / scale,
      (part.right - rect.left) / scale,
      (part.bottom - rect.top) / scale,
    );
  }

  /// Paints the view again, because the overlay changed.
  void repaint() {
    if (!_isDisposed) notifyListeners();
  }

  void _changed() {
    if (_isDisposed) return;
    if (_outdated.isNotEmpty) _dropOutdated();
    notifyListeners();
    // Now that a page shows, others can follow.
    _loaded();
  }

  void _adopt(Object first) {
    if (first is! PageContent) return;
    final entry = _entry(_firstIndex);
    // Rounding may differ in the last digit, which would load it all again.
    final isRight =
        (first.scale - _scaleOf(_firstIndex)).abs() < 1e-6 * first.scale;
    if (!isRight) {
      EngineClient.instance.discardPage(first);
      return;
    }
    _follow(entry.adopt(first));
  }

  static const int _batch = 128;

  Future<void> _readSizes() async {
    if (_isReadingSizes || layout.known >= layout.count) return;
    _isReadingSizes = true;
    final from = layout.known;
    final to = math.min(layout.count, from + _batch);
    try {
      final sizes = await EngineClient.instance.sizes(handle, from, to);
      if (_isDisposed) return;
      final place = _anchor();
      layout.known = to;
      if (layout.resize(from, sizes)) {
        _restore(place);
        notifyListeners();
      }
    } on Exception {
      // The download has failed, and pages tell when they load.
      return;
    } finally {
      _isReadingSizes = false;
    }
    _load();
  }

  /// What the colors of the pages go through.
  ui.ColorFilter? get colorFilter => switch (isDark) {
    true => _darkFilter,
    false => null,
  };

  /// Swaps light and dark, but keeps the hue. Neither end becomes quite black
  /// or white.
  static const ui.ColorFilter _darkFilter = ui.ColorFilter.matrix([
    0.494, -1.230, -0.124, 0, 237, //
    -0.366, -0.370, -0.124, 0, 237, //
    -0.366, -1.230, 0.736, 0, 237, //
    0, 0, 0, 1, 0, //
  ]);

  /// Paints the pages on [canvas], whose unit is a device pixel, with the
  /// corner of the view at [corner].
  void paint(ui.Canvas canvas, ui.Offset corner) {
    if (_view.isEmpty) return;
    final visible = corner & (_view * _pixelRatio);
    if (isDark) {
      canvas.saveLayer(visible, ui.Paint()..colorFilter = _darkFilter);
    }
    final sheet = ui.Paint()..color = paper;
    _paintPages(canvas, corner, visible, (index, at, page) {
      canvas.drawRect(page, sheet);
      _shown(index)?.paint(canvas, at, _scaleOf(index));
    });
    if (isDark) {
      canvas.restore();
      _paintPages(
        canvas,
        corner,
        visible,
        (index, at, page) => _paintPhotos(canvas, index, at, page),
      );
    }
    final overlay = this.overlay;
    if (overlay == null) return;
    _paintPages(canvas, corner, visible, (index, at, page) {
      canvas
        ..translate(at.dx, at.dy)
        ..scale(_scaleOf(index));
      overlay(canvas, index);
    });
  }

  /// What there is to see of the page at [index]: how it was before a change
  /// until it is drawn anew.
  PageEntry? _shown(int index) {
    final entry = _entries[index];
    if (entry != null && entry.hasPicture) return entry;
    return _outdated[index] ?? entry;
  }

  /// Paints the photos of a dark page again, in their own colors, with all
  /// that is on them.
  void _paintPhotos(ui.Canvas canvas, int index, ui.Offset at, ui.Rect page) {
    final entry = _shown(index);
    final photos = entry?.photos;
    if (entry == null || photos == null || !entry.hasPicture) return;
    final scale = _scaleOf(index);
    final place = Float64List(16)
      ..[0] = scale
      ..[5] = scale
      ..[10] = 1
      ..[12] = at.dx
      ..[13] = at.dy
      ..[15] = 1;
    canvas
      ..clipPath(photos.transform(place))
      ..drawRect(page, ui.Paint()..color = paper);
    entry.paint(canvas, at, scale);
  }

  void _paintPages(
    ui.Canvas canvas,
    ui.Offset corner,
    ui.Rect visible,
    void Function(int index, ui.Offset at, ui.Rect page) paintPage,
  ) {
    final (from, to) = _visible();
    for (var index = from; index <= to; index++) {
      final rect = layout.rect(index);
      final toPixels = _zoom * _pixelRatio;
      // On whole pixels, so that the glyphs are too.
      final at = ui.Offset(
        (corner.dx + rect.left * toPixels - _offset.dx * _pixelRatio)
            .roundToDouble(),
        (corner.dy + rect.top * toPixels - _offset.dy * _pixelRatio)
            .roundToDouble(),
      );
      final page =
          at &
          ui.Size(
            (rect.width * toPixels).roundToDouble(),
            (rect.height * toPixels).roundToDouble(),
          );
      if (!page.overlaps(visible)) continue;
      canvas
        ..save()
        ..clipRect(page.intersect(visible), doAntiAlias: false);
      paintPage(index, at, page);
      canvas.restore();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _pause?.cancel();
    _idle?.cancel();
    for (final entry in _entries.values) {
      entry.dispose();
    }
    _entries.clear();
    for (final entry in _outdated.values) {
      entry.dispose();
    }
    _outdated.clear();
    super.dispose();
  }
}
