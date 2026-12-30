import 'package:fluffy_pdf/src/image/jbig2_bitmap.dart';
import 'package:fluffy_pdf/src/image/jbig2_values.dart';

/// How the symbols of a text region are placed.
typedef TextStyle = ({
  bool isRefined,
  int stripBits,
  int corner,
  bool isTransposed,
  int operator,
  int background,
  int spacing,
  RefinementStyle refinement,
});

/// The style inside a symbol made of several others.
TextStyle aggregateStyle(RefinementStyle refinement) => (
  isRefined: true,
  stripBits: 0,
  corner: 1,
  isTransposed: false,
  operator: 0,
  background: 0,
  spacing: 0,
  refinement: refinement,
);

/// Decodes a text region: [count] of the [symbols], put in rows. ITU-T T.88,
/// 6.4.
Jbig2Bitmap decodeText(
  Jbig2Values values,
  List<Jbig2Bitmap> symbols,
  TextStyle style, {
  required int width,
  required int height,
  required int count,
}) {
  final region = Jbig2Bitmap(width, height);
  if (style.background == 1) region.fill(1);
  final strip = 1 << style.stripBits;
  var top = -required(values.read(Jbig2Value.stripStep)) * strip;
  var first = 0;
  var placed = 0;
  while (placed < count) {
    top += required(values.read(Jbig2Value.stripStep)) * strip;
    first += required(values.read(Jbig2Value.firstStep));
    var along = first;
    while (true) {
      final across = switch (strip) {
        1 => top,
        _ => top + values.inStrip(style.stripBits),
      };
      final symbol = _symbol(values, symbols, style);
      final right = symbol.width - 1;
      final bottom = symbol.height - 1;
      final isRight = style.corner >= 2;
      final isBottom = style.corner.isEven;
      final (extent, isFar) = switch (style.isTransposed) {
        true => (bottom, isBottom),
        false => (right, isRight),
      };
      if (isFar) along += extent;
      var (x, y) = switch (style.isTransposed) {
        true => (across, along),
        false => (along, across),
      };
      if (isRight) x -= right;
      if (isBottom) y -= bottom;
      region.combine(symbol, x, y, style.operator);
      if (!isFar) along += extent;
      placed++;
      final step = values.read(Jbig2Value.nextStep);
      if (step == null) break;
      if (placed >= count) break;
      along += step + style.spacing;
    }
  }
  return region;
}

Jbig2Bitmap _symbol(
  Jbig2Values values,
  List<Jbig2Bitmap> symbols,
  TextStyle style,
) {
  final index = values.symbol();
  if (index >= symbols.length) {
    throw const FormatException('JBIG2 symbol missing');
  }
  final symbol = symbols[index];
  if (!style.isRefined || !values.isRefined()) return symbol;
  final wider = required(values.read(Jbig2Value.refinedWidth));
  final higher = required(values.read(Jbig2Value.refinedHeight));
  final x = required(values.read(Jbig2Value.refinedX));
  final y = required(values.read(Jbig2Value.refinedY));
  return values.refine(
    symbol,
    style.refinement,
    width: symbol.width + wider,
    height: symbol.height + higher,
    // Not shifted: JavaScript has no negative results for that.
    dx: (wider / 2).floor() + x,
    dy: (higher / 2).floor() + y,
  );
}
