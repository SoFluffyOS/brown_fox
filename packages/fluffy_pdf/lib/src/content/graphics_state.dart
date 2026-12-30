import 'package:fluffy_pdf/src/fonts/pdf_font.dart';
import 'package:fluffy_pdf/src/graphics/color_space.dart';
import 'package:fluffy_pdf/src/graphics/transfer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';

/// A soft mask that applies to what is drawn.
final class SoftMask {
  const SoftMask(this.dict, this.matrix);

  final PdfDict dict;

  /// The matrix that was in effect when the mask was set.
  final List<double> matrix;
}

/// Everything that `q` saves and `Q` brings back.
final class GraphicsState {
  GraphicsState();

  // From user space to points from the top left of the page.
  double a = 1, b = 0, c = 0, d = 1, e = 0, f = 0;

  int fillColor = 0;
  int strokeColor = 0;
  PdfColorSpace fillSpace = PdfColorSpace.gray;
  PdfColorSpace strokeSpace = PdfColorSpace.gray;
  Object? fillPattern;
  Object? strokePattern;
  double fillAlpha = 1;
  double strokeAlpha = 1;
  int blend = 0;
  SoftMask? mask;
  Transfer? transfer;

  /// Whether the clip leaves nothing to draw on.
  bool isClippedAway = false;

  double lineWidth = 1;
  int lineCap = 0;
  int lineJoin = 0;
  double miterLimit = 10;
  List<double> dash = const [];
  double dashPhase = 0;

  PdfFont? font;
  double fontSize = 0;
  double charSpace = 0;
  double wordSpace = 0;
  double horizontalScale = 1;
  double leading = 0;
  double rise = 0;
  int textMode = 0;

  GraphicsState copy() => GraphicsState()
    ..a = a
    ..b = b
    ..c = c
    ..d = d
    ..e = e
    ..f = f
    ..fillColor = fillColor
    ..strokeColor = strokeColor
    ..fillSpace = fillSpace
    ..strokeSpace = strokeSpace
    ..fillPattern = fillPattern
    ..strokePattern = strokePattern
    ..fillAlpha = fillAlpha
    ..strokeAlpha = strokeAlpha
    ..blend = blend
    ..mask = mask
    ..transfer = transfer
    ..isClippedAway = isClippedAway
    ..lineWidth = lineWidth
    ..lineCap = lineCap
    ..lineJoin = lineJoin
    ..miterLimit = miterLimit
    ..dash = dash
    ..dashPhase = dashPhase
    ..font = font
    ..fontSize = fontSize
    ..charSpace = charSpace
    ..wordSpace = wordSpace
    ..horizontalScale = horizontalScale
    ..leading = leading
    ..rise = rise
    ..textMode = textMode;

  List<double> get matrix => [a, b, c, d, e, f];

  /// Applies the matrix before the one there is.
  void concat(
    double ma,
    double mb,
    double mc,
    double md,
    double me,
    double mf,
  ) {
    final na = ma * a + mb * c;
    final nb = ma * b + mb * d;
    final nc = mc * a + md * c;
    final nd = mc * b + md * d;
    final ne = me * a + mf * c + e;
    final nf = me * b + mf * d + f;
    a = na;
    b = nb;
    c = nc;
    d = nd;
    e = ne;
    f = nf;
  }
}
