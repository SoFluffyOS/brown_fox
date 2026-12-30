import 'package:fluffy_pdf/src/api/same_list.dart';

/// What an annotation is.
enum PdfAnnotationKind {
  highlight,
  underline,
  strikeout,
  squiggly,

  /// A note that opens when it is tapped.
  note,

  /// Lines drawn by hand.
  ink,
  rectangle,
  ellipse,
  line,

  /// A line that points to where it ends.
  arrow,

  /// Any other, which can be removed but not made.
  other;

  /// Whether it is drawn, instead of marking text or being a note.
  bool get isDrawing => switch (this) {
    ink || rectangle || ellipse || line || arrow => true,
    _ => false,
  };
}

/// Something that was added on top of a page, as it was when it was read.
final class PdfAnnotation {
  const PdfAnnotation({
    required this.id,
    required this.page,
    required this.kind,
    required this.boxes,
    this.color = 0xFFFFFF00,
    this.opacity = 1,
    this.text = '',
    this.author = '',
    this.modified,
    this.strokes = const [],
    this.lineWidth = 2,
    this.fillColor,
  });

  /// Tells it apart from the others of its document.
  final int id;
  final int page;
  final PdfAnnotationKind kind;

  /// Left, top, right and bottom of each line it covers, in points from the
  /// top left corner of the page. Of a drawing, the box that its lines run
  /// in.
  final List<double> boxes;

  /// The lines of ink as x and y in turn, or the two ends of a line or an
  /// arrow.
  final List<List<double>> strokes;

  /// How wide the lines of a drawing are, in points.
  final double lineWidth;

  /// What a rectangle or an ellipse is filled with, as 0xAARRGGBB.
  final int? fillColor;

  /// The color as 0xAARRGGBB, always opaque.
  final int color;
  final double opacity;

  /// What a note says, or a comment on marked text.
  final String text;
  final String author;
  final DateTime? modified;

  /// The box around all of it: left, top, right and bottom.
  List<double> get bounds {
    var [left, top, right, bottom, ...] = boxes;
    for (var i = 4; i + 3 < boxes.length; i += 4) {
      if (boxes[i] < left) left = boxes[i];
      if (boxes[i + 1] < top) top = boxes[i + 1];
      if (boxes[i + 2] > right) right = boxes[i + 2];
      if (boxes[i + 3] > bottom) bottom = boxes[i + 3];
    }
    return [left, top, right, bottom];
  }

  @override
  bool operator ==(Object other) =>
      other is PdfAnnotation &&
      other.id == id &&
      other.page == page &&
      other.kind == kind &&
      isSameList(other.boxes, boxes) &&
      _hasSameStrokes(other) &&
      other.lineWidth == lineWidth &&
      other.fillColor == fillColor &&
      other.color == color &&
      other.opacity == opacity &&
      other.text == text &&
      other.author == author;

  /// The same annotation [dx] further to the right and [dy] further down, in
  /// points. Nothing in the document changes.
  PdfAnnotation movedBy(double dx, double dy) {
    List<double> moved(List<double> points) => [
      for (final (i, value) in points.indexed)
        switch (i.isEven) {
          true => value + dx,
          false => value + dy,
        },
    ];
    return PdfAnnotation(
      id: id,
      page: page,
      kind: kind,
      boxes: moved(boxes),
      strokes: [for (final stroke in strokes) moved(stroke)],
      lineWidth: lineWidth,
      fillColor: fillColor,
      color: color,
      opacity: opacity,
      text: text,
      author: author,
      modified: modified,
    );
  }

  bool _hasSameStrokes(PdfAnnotation other) {
    if (other.strokes.length != strokes.length) return false;
    for (final (i, stroke) in strokes.indexed) {
      if (!isSameList(other.strokes[i], stroke)) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(id, page, kind, color, opacity, text);
}
