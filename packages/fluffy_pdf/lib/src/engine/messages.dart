import 'dart:typed_data';

import 'package:fluffy_pdf/src/content/display_list.dart';
import 'package:fluffy_pdf/src/engine/photo_places.dart';
import 'package:fluffy_pdf/src/fonts/character_maps.dart';
import 'package:fluffy_pdf/src/fonts/encodings.dart';
import 'package:fluffy_pdf/src/image/image_data.dart';
import 'package:fluffy_pdf/src/raster/glyph_atlas.dart';
import 'package:fluffy_pdf/src/raster/raster_ticket.dart';

/// Where a document comes from.
///
/// With [viewWidth], the page at [firstPage] comes along with the answer,
/// made for a view of that many pixels and paper of the color [paper].
typedef OpenRequest = ({
  String? path,
  Uint8List? bytes,
  String password,
  int firstPage,
  double viewWidth,
  int paper,

  /// The number of the download that the file is still coming from, or 0.
  int part,
});

/// What is known of a document once its index was read.
typedef OpenedDocument = ({
  int handle,
  int pageCount,

  /// Width and height of the pages from the first one on.
  Float32List firstSizes,

  /// The [PageContent] that was asked for, or [MissingFonts].
  Object? first,
});

/// The answer to a call that needs bytes which are not there yet. It is to be
/// made again once they are.
final class MissingPart {
  const MissingPart(this.part, this.start, this.end, this.started);

  final int part;
  final int start;
  final int end;

  /// Images that were started in vain.
  final List<RasterTicket> started;
}

/// The operations of a page, without what only the engine needs.
final class PageOps {
  const PageOps({
    required this.ops,
    required this.numbers,
    required this.verbs,
    required this.points,
    required this.glyphColors,
    required this.shadings,
    required this.patterns,
    required this.texts,
  });

  final Int32List ops;
  final Float32List numbers;
  final Uint8List verbs;
  final Float32List points;
  final Int32List glyphColors;
  final List<ShadingData> shadings;
  final List<PatternOps> patterns;
  final List<String> texts;
}

/// A repeated cell and the numbers that place it.
final class PatternOps {
  const PatternOps({
    required this.cell,
    required this.sprites,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.stepX,
    required this.stepY,
    required this.images,
  });

  final PageOps cell;
  final GlyphSprites sprites;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final double stepX;
  final double stepY;
  final List<ImageSlot> images;
}

/// An image of a page: its number in the document, or 0, and how many pixels
/// of the image there are to a point where it is drawn largest. If it is drawn
/// once, [place] turns its unit square, y down, into points of the page.
typedef ImageSlot = ({int id, double pixelsPerPoint, List<double>? place});

/// A page ready to be drawn.
typedef PageContent = ({
  double width,
  double height,
  double scale,
  PageOps ops,
  GlyphSprites sprites,
  List<ImageSlot> images,

  /// Images that needed no decoding, by their index.
  Map<int, ImageData> ready,

  /// Whether the page is so heavy that it has to be kept as an image.
  bool isHeavy,

  /// Whether the engine draws that image. Then [ops] and [sprites] are empty.
  bool isDrawnByEngine,

  /// The image of the whole page, if it is on its way already.
  RasterTicket? raster,

  /// Where pictures are that a dark page shows as they are.
  List<PhotoPlace> photos,
});

/// The answer when a page uses fonts that the engine has not been given.
final class MissingFonts {
  const MissingFonts(this.fonts, this.collections);

  final List<StandardFont> fonts;

  /// Those whose character maps are needed.
  final List<CharacterCollection> collections;
}

/// The text of a page with a box for every UTF-16 unit.
typedef PageText = ({
  String text,

  /// Left, top, right and bottom of each unit, in points.
  Float32List boxes,
});

/// A place where a document has the text that was searched for.
typedef PdfMatch = ({
  int page,

  /// Where it starts and ends in the text of the page.
  int start,
  int end,

  /// Left, top, right and bottom of each line it covers, in points.
  List<double> boxes,
});

/// What a while of searching found. [next] is the page to go on with.
typedef FoundText = ({List<PdfMatch> matches, int next});

/// Something on a page that leads somewhere.
typedef PageLink = ({
  double left,
  double top,
  double right,
  double bottom,
  String? uri,

  /// The page it leads to, or -1.
  int page,
  double? x,
  double? y,
});

/// An entry of the table of contents.
final class OutlineNode {
  const OutlineNode({
    required this.title,
    required this.page,
    this.x,
    this.y,
    this.uri,
    this.children = const [],
  });

  final String title;

  /// The page it leads to, or -1.
  final int page;

  /// The place on that page, in points from its top left corner.
  final double? x;
  final double? y;

  /// The address it leads to instead, if that is not in the document.
  final String? uri;
  final List<OutlineNode> children;
}
