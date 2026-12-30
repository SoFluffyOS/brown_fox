import 'package:fluffy_pdf/src/view/pdf_labels.dart';
import 'package:fluffy_pdf/src/view/plain_button.dart';
import 'package:flutter/widgets.dart';

/// A sheet to sign on with a finger, a pen or a mouse.
final class SignaturePad extends StatefulWidget {
  const SignaturePad({
    required this.labels,
    required this.onDone,
    super.key,
  });

  /// How many times as wide as high the sheet is.
  static const double aspect = 3;

  final PdfLabels labels;

  /// Called with the strokes, whose points go from 0 to 1 across the sheet.
  /// Without any, the field is to be cleared.
  final void Function(List<List<Offset>> strokes) onDone;

  @override
  State<SignaturePad> createState() => _SignaturePadState();
}

final class _SignaturePadState extends State<SignaturePad> {
  final List<List<Offset>> _strokes = [];
  final ValueNotifier<int> _ink = ValueNotifier(0);
  int _pointer = -1;

  @override
  void dispose() {
    _ink.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent event, Size size) {
    if (_pointer >= 0) return;
    _pointer = event.pointer;
    _strokes.add([]);
    _add(event, size);
  }

  void _add(PointerEvent event, Size size) {
    if (event.pointer != _pointer) return;
    final at = event.localPosition;
    _strokes.last.add(
      Offset(
        (at.dx / size.width).clamp(0, 1),
        (at.dy / size.height).clamp(0, 1),
      ),
    );
    _ink.value++;
  }

  void _up(PointerEvent event) {
    if (event.pointer == _pointer) _pointer = -1;
  }

  void _clear() {
    _strokes.clear();
    _ink.value++;
  }

  @override
  Widget build(BuildContext context) => PlainPanel(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  widget.labels.sign,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: panelTextStyle,
                ),
              ),
            ),
            PlainButton(widget.labels.clear, _clear),
            PlainButton(
              widget.labels.done,
              () => widget.onDone([
                for (final stroke in _strokes) [...stroke],
              ]),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: AspectRatio(
            aspectRatio: SignaturePad.aspect,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) => _down(event, size),
                  onPointerMove: (event) => _add(event, size),
                  onPointerUp: _up,
                  onPointerCancel: _up,
                  // Otherwise a drag might scroll what the view is in.
                  child: GestureDetector(
                    onPanStart: (_) {},
                    child: CustomPaint(
                      size: size,
                      painter: _InkPainter(_strokes, _ink),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    ),
  );
}

final class _InkPainter extends CustomPainter {
  _InkPainter(this.strokes, Listenable ink) : super(repaint: ink);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final pen = Paint()
      ..color = const Color(0xFF000000)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = size.height / 40 + 1;
    for (final stroke in strokes) {
      final path = Path();
      for (final (i, share) in stroke.indexed) {
        final x = share.dx * size.width;
        final y = share.dy * size.height;
        if (i == 0) {
          path
            ..moveTo(x, y)
            ..lineTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(_InkPainter oldDelegate) => true;
}
