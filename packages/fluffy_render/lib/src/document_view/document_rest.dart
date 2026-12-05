import 'dart:ui' as ui;

import 'package:fluffy_render/src/document_view/document_outline.dart';
import 'package:fluffy_render/src/document_view/document_table.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:flutter/rendering.dart';

/// A stretch of a view's picture of its page, recorded on its own so a
/// change records again only the stretches it reaches.
typedef PictureBand = ({double top, double bottom, ui.Picture picture});

/// Where a widget standing in for an element was, and how it was laid out.
typedef RestingSlot = ({
  HtmlSlotPlacement placement,
  BoxConstraints constraints,
  Size size,
  Offset offset,
  bool shown,
  double? baseline,
});

/// What a view showed of a document at rest, which the document keeps
/// after the view goes: its picture, its size at the width it was laid out
/// at, and what it answers without the document (its text, links, tables,
/// the boxes its text is selected in, where its widgets stood). A view that
/// shows the document next at the same width, in the same fonts, with its
/// widgets at the same sizes, takes it and draws the page as it was,
/// without making the document or laying it out.
///
/// One owner at a time holds the pictures: the document while no view
/// shows it, the view that took them after.
final class DocumentRest {
  DocumentRest({
    required this.width,
    required this.viewportHeight,
    required this.size,
    required this.fontsVersion,
    required this.systemFontsEpoch,
    required this.bands,
    required this.shownText,
    required this.links,
    required this.tables,
    required this.outline,
    required this.pieces,
    required this.slotNodes,
    required this.blockRects,
    required this.slots,
    required this.widths,
  });

  /// The width the page was laid out at, and the viewport height its `vh`
  /// units measured.
  final double width;
  final double viewportHeight;
  final Size size;

  /// The version of the page's fonts, and of the platform's, it was laid
  /// out in.
  final int fontsVersion;
  final int systemFontsEpoch;

  final List<PictureBand> bands;
  final String? shownText;
  final List<(Rect, String)> links;
  final List<DocumentTable> tables;

  /// What the page read out, when it was read.
  final DocumentOutline? outline;

  /// The boxes of each piece of selectable text, `null` for a place with
  /// none; `null` when the view was not in a selection area.
  final List<({List<Rect> boxes, bool hasContent})?>? pieces;
  final List<int> slotNodes;
  final List<Rect?> blockRects;
  final Map<int, RestingSlot> slots;

  /// The page's min-content and max-content widths, when they were read.
  final ({
    (double, double) widths,
    bool fillsWidth,
    Map<int, double> measured,
  })?
  widths;

  /// Bytes of the pictures held.
  int get bytes =>
      bands.fold(0, (sum, band) => sum + band.picture.approximateBytesUsed);

  /// Disposes the pictures; only their owner calls it.
  void dispose() {
    for (final band in bands) {
      band.picture.dispose();
    }
  }
}
