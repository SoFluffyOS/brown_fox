import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// How a page is sized when it is not zoomed.
enum PdfFit {
  /// As wide as the view.
  width,

  /// As large as possible with all of it in view.
  page,
}

/// How many pages are side by side.
enum PdfSpread {
  /// One.
  single,

  /// Two, as in an open book whose first page is on the left.
  double,

  /// Two, but the first page stands alone, as the cover of a book.
  cover,

  /// Two if the view is at least 600 logical pixels wide and wider than high,
  /// one otherwise.
  auto,
}

/// How the pages of a document are arranged.
@immutable
final class PageArrangement {
  const PageArrangement({
    this.fit = PdfFit.width,
    this.gap = 0,
    this.axis = Axis.vertical,
    this.isPaged = false,
    this.spread = PdfSpread.single,
    this.direction = TextDirection.ltr,
  });

  final PdfFit fit;

  /// The space between two pages.
  final double gap;

  /// Where the next page is.
  final Axis axis;

  /// Whether the view stops at each page.
  final bool isPaged;
  final PdfSpread spread;

  /// Whether the next page is to the right or to the left, sideways and in a
  /// spread.
  final TextDirection direction;

  bool get isRightToLeft => direction == TextDirection.rtl;

  /// Sideways, or one at a time, pages are always seen whole.
  bool get showsWholePages =>
      fit == PdfFit.page || isPaged || axis == Axis.horizontal;

  @override
  bool operator ==(Object other) =>
      other is PageArrangement &&
      other.fit == fit &&
      other.gap == gap &&
      other.axis == axis &&
      other.isPaged == isPaged &&
      other.spread == spread &&
      other.direction == direction;

  @override
  int get hashCode => Object.hash(fit, gap, axis, isPaged, spread, direction);
}

/// Where the pages of a document are at zoom 1.
///
/// Pages that are side by side form a row, also if the rows follow one another
/// sideways. Places along the document grow with the number of the page,
/// whichever way it is read.
final class PageLayout {
  PageLayout(this.count, Float32List firstSizes)
    : _sizes = Float32List(count * 2),
      _corners = Float64List(count * 2),
      _scales = Float64List(count),
      known = firstSizes.length ~/ 2 {
    // Most documents have pages of one size. The others are corrected as
    // their real sizes come in.
    for (var i = 0; i < count; i++) {
      _sizes[i * 2] = firstSizes[0];
      _sizes[i * 2 + 1] = firstSizes[1];
    }
    _sizes.setRange(0, firstSizes.length, firstSizes);
  }

  final int count;

  /// How many pages from the start have had their size read.
  int known;

  final Float32List _sizes;

  /// Left and top of each page.
  final Float64List _corners;
  final Float64List _scales;

  /// Where each row starts along the document, and the end of the last.
  Float64List _starts = Float64List(1);
  ui.Size _view = ui.Size.zero;
  PageArrangement _arrangement = const PageArrangement();

  /// How many pages there are in a row.
  int _perRow = 1;

  /// How many places of the first row are empty.
  int _empty = 0;

  PageArrangement get arrangement => _arrangement;

  int get perRow => _perRow;

  int get rowCount => (count + _empty + _perRow - 1) ~/ _perRow;

  int rowOf(int page) => (page + _empty) ~/ _perRow;

  /// The first page of [row].
  int firstOf(int row) => math.max(0, row * _perRow - _empty);

  /// The last page of [row].
  int lastOf(int row) =>
      math.min(count - 1, row * _perRow - _empty + _perRow - 1);

  bool get isSideways => _arrangement.axis == Axis.horizontal;

  /// How long all the rows are together.
  double get length => math.max(0, _starts[rowCount] - _arrangement.gap);

  /// How much room the pages take.
  ui.Size get size => switch (isSideways) {
    true => ui.Size(length, _view.height),
    false => ui.Size(_view.width, length),
  };

  /// Logical pixels to the point of the page at [index].
  double scale(int index) => _scales[index];

  ui.Size pageSize(int index) =>
      ui.Size(_sizes[index * 2], _sizes[index * 2 + 1]);

  ui.Rect rect(int index) => ui.Rect.fromLTWH(
    _corners[index * 2],
    _corners[index * 2 + 1],
    _sizes[index * 2] * _scales[index],
    _sizes[index * 2 + 1] * _scales[index],
  );

  /// The room of [row], which is all of the view if it stops at each.
  ui.Rect slot(int row) {
    final length = _starts[row + 1] - _starts[row] - _arrangement.gap;
    if (!isSideways) {
      return ui.Rect.fromLTWH(0, _starts[row], _view.width, length);
    }
    return ui.Rect.fromLTWH(
      _across(_starts[row], length),
      0,
      length,
      _view.height,
    );
  }

  /// Turns a place along the document into one from the left.
  double _across(double start, double length) =>
      switch (_arrangement.isRightToLeft) {
        true => this.length - start - length,
        false => start,
      };

  /// How far along the document [point] is.
  double along(ui.Offset point) {
    if (!isSideways) return point.dy;
    return _across(point.dx, 0);
  }

  /// The row at [place] along the document, or the one before if that is in a
  /// gap.
  int rowAt(double place) {
    var low = 0;
    var high = rowCount - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_starts[middle] <= place) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// The page at [point], or one close to it.
  int pageAt(ui.Offset point) {
    final row = rowAt(along(point));
    final first = firstOf(row);
    var best = first;
    var least = double.infinity;
    for (var page = first; page <= lastOf(row); page++) {
      final rect = this.rect(page);
      final distance = math.max(
        rect.left - point.dx,
        point.dx - rect.right,
      );
      if (distance >= least) continue;
      least = distance;
      best = page;
    }
    return best;
  }

  /// Places the pages in a view of the size [view].
  void place(ui.Size view, PageArrangement arrangement) {
    _view = view;
    _arrangement = arrangement;
    final isDouble = switch (arrangement.spread) {
      PdfSpread.single => false,
      PdfSpread.double || PdfSpread.cover => true,
      PdfSpread.auto => view.width >= 600 && view.width > view.height,
    };
    _perRow = switch (isDouble) {
      true => 2,
      false => 1,
    };
    _empty = switch (arrangement.spread) {
      PdfSpread.cover => 1,
      _ => 0,
    };
    if (_starts.length != rowCount + 1) _starts = Float64List(rowCount + 1);
    _place();
  }

  /// Sets the sizes of the pages from [from] on. Returns whether any page has
  /// moved.
  bool resize(int from, Float32List sizes) {
    var hasChanged = false;
    for (var i = 0; i < sizes.length; i++) {
      if (_sizes[from * 2 + i] == sizes[i]) continue;
      _sizes[from * 2 + i] = sizes[i];
      hasChanged = true;
    }
    if (hasChanged) _place();
    return hasChanged;
  }

  double _width(int page) => math.max(1, _sizes[page * 2]);

  double _height(int page) => math.max(1, _sizes[page * 2 + 1]);

  void _place() {
    final gap = _arrangement.gap;
    var start = 0.0;
    for (var row = 0; row < rowCount; row++) {
      final first = firstOf(row);
      final last = lastOf(row);
      var widest = 0.0;
      var highest = 0.0;
      for (var page = first; page <= last; page++) {
        widest = math.max(widest, _width(page));
        highest = math.max(highest, _height(page));
      }
      // A page on its own is as large as it would be beside another.
      final free = _view.width - gap * (_perRow - 1);
      var scale = math.max(1, free) / (widest * _perRow);
      if (_arrangement.showsWholePages) {
        scale = math.min(scale, _view.height / highest);
      }
      for (var page = first; page <= last; page++) {
        _scales[page] = scale;
      }
      _starts[row] = start;
      start += _rowLength(widest, highest, scale) + gap;
    }
    _starts[rowCount] = start;
    for (var row = 0; row < rowCount; row++) {
      _placeRow(row);
    }
  }

  double _rowLength(double widest, double highest, double scale) {
    if (_arrangement.isPaged) {
      return switch (isSideways) {
        true => _view.width,
        false => _view.height,
      };
    }
    if (!isSideways) return highest * scale;
    return widest * scale * _perRow + _arrangement.gap * (_perRow - 1);
  }

  /// Puts the pages of [row] into the middle of its room.
  void _placeRow(int row) {
    final slot = this.slot(row);
    final gap = _arrangement.gap;
    for (var page = firstOf(row); page <= lastOf(row); page++) {
      final width = _width(page) * _scales[page];
      final height = _height(page) * _scales[page];
      var left = slot.left + (slot.width - width) / 2;
      if (_perRow == 2) {
        // Both touch the fold in the middle.
        final isSecond = (page + _empty).isOdd;
        left = switch (isSecond != _arrangement.isRightToLeft) {
          true => slot.center.dx + gap / 2,
          false => slot.center.dx - gap / 2 - width,
        };
      }
      _corners[page * 2] = left;
      _corners[page * 2 + 1] = slot.top + (slot.height - height) / 2;
    }
  }
}
