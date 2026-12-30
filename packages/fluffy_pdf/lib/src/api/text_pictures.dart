import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/engine/field_appearance.dart';

/// Pixels to the point, which is sharp enough to print.
const double _scale = 4;
const double _maxSide = 4096;

/// Draws text with the fonts of the system, for forms whose own fonts lack
/// its letters.
Future<PictureMask> drawText(TextPicture picture) async {
  final scale = math.min(
    _scale,
    _maxSide / math.max(picture.width, picture.height),
  );
  final free = picture.width - 4;
  ui.Paragraph lay(double size) {
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: switch (picture.align) {
                0.5 => ui.TextAlign.center,
                1 => ui.TextAlign.right,
                _ => ui.TextAlign.left,
              },
              maxLines: switch (picture.isMultiline) {
                true => null,
                false => 1,
              },
            ),
          )
          ..pushStyle(
            ui.TextStyle(fontSize: size, color: const ui.Color(0xFF000000)),
          )
          ..addText(picture.text);
    return builder.build()..layout(ui.ParagraphConstraints(width: free));
  }

  var size = picture.size;
  if (size <= 0) {
    size = switch (picture.isMultiline) {
      true => 12,
      false => (picture.height * 0.7).clamp(4, 12).toDouble(),
    };
    while (size > 4) {
      final paragraph = lay(size);
      final fits =
          paragraph.height <= picture.height && !paragraph.didExceedMaxLines;
      paragraph.dispose();
      if (fits) break;
      size--;
    }
  }
  final paragraph = lay(size);
  final top = switch (picture.isMultiline) {
    true => 2.0,
    false => (picture.height - paragraph.height) / 2,
  };
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..scale(scale)
    ..drawParagraph(paragraph, ui.Offset(2, top));
  final drawn = recorder.endRecording();
  final width = math.max(1, (picture.width * scale).round());
  final height = math.max(1, (picture.height * scale).round());
  final image = await drawn.toImage(width, height);
  final data = await image.toByteData();
  final alpha = Uint8List(width * height);
  if (data != null) {
    for (var i = 0; i < alpha.length; i++) {
      alpha[i] = data.getUint8(i * 4 + 3);
    }
  }
  image.dispose();
  drawn.dispose();
  paragraph.dispose();
  return (width: width, height: height, alpha: alpha);
}
