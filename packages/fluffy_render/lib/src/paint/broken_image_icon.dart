import 'dart:ui' as ui;

/// The side of the broken-image icon.
const double brokenImageIconSize = 16;

/// Draws the 16px picture-with-a-fold icon a browser puts before the `alt`
/// text of an image that did not load, at [origin].
void paintBrokenImageIcon(ui.Canvas canvas, ui.Offset origin) {
  canvas
    ..save()
    ..translate(origin.dx, origin.dy);
  final page = ui.Path()
    ..moveTo(1.5, 1.5)
    ..lineTo(10.5, 1.5)
    ..lineTo(14.5, 5.5)
    ..lineTo(14.5, 14.5)
    ..lineTo(1.5, 14.5)
    ..close();
  canvas.drawPath(page, ui.Paint()..color = const ui.Color(0xFFE8F0FA));
  canvas.drawPath(
    ui.Path()
      ..moveTo(1.5, 14.5)
      ..lineTo(1.5, 11)
      ..lineTo(6, 8.5)
      ..lineTo(14.5, 14.5)
      ..close(),
    ui.Paint()..color = const ui.Color(0xFF4CAF50),
  );
  canvas.drawPath(
    page,
    ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const ui.Color(0xFF9A9A9A),
  );
  canvas.restore();
}
