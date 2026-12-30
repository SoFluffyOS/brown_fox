import 'package:fluffy_pdf/src/api/pdf_view_controller.dart';
import 'package:fluffy_pdf/src/view/plain_text_input.dart';
import 'package:flutter/widgets.dart';

/// Drags through the pages of the view that [controller] is for. The number
/// follows the finger, and the view goes there when it is lifted.
final class PdfPageSlider extends StatefulWidget {
  const PdfPageSlider(
    this.controller, {
    this.color = const Color(0xFF2F7CF6),
    this.trackColor = const Color(0x33000000),
    this.textStyle = const TextStyle(color: Color(0xFF404040), fontSize: 13),
    super.key,
  });

  final PdfViewController controller;
  final Color color;
  final Color trackColor;
  final TextStyle textStyle;

  @override
  State<PdfPageSlider> createState() => _PdfPageSliderState();
}

final class _PdfPageSliderState extends State<PdfPageSlider> {
  /// The page under the finger, or -1.
  int _dragged = -1;

  void _drag(Offset at, double width) {
    final last = widget.controller.pageCount - 1;
    if (last < 1) return;
    final share = (at.dx / width).clamp(0.0, 1.0);
    setState(() => _dragged = (share * last).round());
  }

  void _drop() {
    if (_dragged < 0) return;
    widget.controller.jumpToPage(_dragged);
    setState(() => _dragged = -1);
  }

  void _step(int by) =>
      widget.controller.jumpToPage(widget.controller.page + by);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final count = widget.controller.pageCount;
      final page = switch (_dragged) {
        < 0 => widget.controller.page,
        final dragged => dragged,
      };
      final label = switch (count) {
        0 => '',
        _ => '${page + 1} / $count',
      };
      return Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Semantics(
                  slider: true,
                  value: label,
                  textDirection: TextDirection.ltr,
                  increasedValue: switch (page + 1 < count) {
                    true => '${page + 2} / $count',
                    false => null,
                  },
                  decreasedValue: switch (page > 0 && count > 0) {
                    true => '$page / $count',
                    false => null,
                  },
                  onIncrease: switch (page + 1 < count) {
                    true => () => _step(1),
                    false => null,
                  },
                  onDecrease: switch (page > 0 && count > 0) {
                    true => () => _step(-1),
                    false => null,
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapDown: (details) => _drag(details.localPosition, width),
                    onTapUp: (_) => _drop(),
                    onHorizontalDragStart: (details) =>
                        _drag(details.localPosition, width),
                    onHorizontalDragUpdate: (details) =>
                        _drag(details.localPosition, width),
                    onHorizontalDragEnd: (_) => _drop(),
                    child: CustomPaint(
                      size: Size(width, 40),
                      painter: _TrackPainter(
                        share: switch (count) {
                          < 2 => 0,
                          _ => page / (count - 1),
                        },
                        color: widget.color,
                        trackColor: widget.trackColor,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 12),
            child: ExcludeSemantics(
              child: Text(label, style: widget.textStyle),
            ),
          ),
        ],
      );
    },
  );
}

final class _TrackPainter extends CustomPainter {
  const _TrackPainter({
    required this.share,
    required this.color,
    required this.trackColor,
  });

  final double share;
  final Color color;
  final Color trackColor;

  static const double _radius = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final from = Offset(_radius, y);
    final to = Offset(size.width - _radius, y);
    final at = Offset.lerp(from, to, share) ?? from;
    final line = Paint()
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(from, to, line..color = trackColor)
      ..drawLine(from, at, line..color = color)
      ..drawCircle(at, _radius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.share != share || old.color != color || old.trackColor != trackColor;
}

/// The number of the page, which can be tapped to type another one.
final class PdfPageField extends StatefulWidget {
  const PdfPageField(
    this.controller, {
    this.textStyle = const TextStyle(color: Color(0xFF404040), fontSize: 14),
    super.key,
  });

  final PdfViewController controller;
  final TextStyle textStyle;

  @override
  State<PdfPageField> createState() => _PdfPageFieldState();
}

final class _PdfPageFieldState extends State<PdfPageField> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_follow);
    _focus.addListener(_focusChanged);
    _follow();
  }

  @override
  void didUpdateWidget(PdfPageField old) {
    super.didUpdateWidget(old);
    if (identical(old.controller, widget.controller)) return;
    old.controller.removeListener(_follow);
    widget.controller.addListener(_follow);
    _follow();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_follow);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _follow() {
    if (_focus.hasFocus) return;
    final text = switch (widget.controller.pageCount) {
      0 => '',
      _ => '${widget.controller.page + 1}',
    };
    if (text != _text.text) _text.text = text;
  }

  void _focusChanged() {
    if (!_focus.hasFocus) return _follow();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  void _go(String text) {
    final page = int.tryParse(text.trim());
    if (page != null) {
      widget.controller.jumpToPage(
        page.clamp(1, widget.controller.pageCount) - 1,
      );
    }
    _focus.unfocus();
    _follow();
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 52,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x40000000)),
          borderRadius: BorderRadius.circular(6),
        ),
        child: PlainTextInput(
          controller: _text,
          focusNode: _focus,
          style: widget.textStyle,
          align: TextAlign.center,
          isNumber: true,
          onSubmitted: _go,
        ),
      ),
      ListenableBuilder(
        listenable: widget.controller,
        builder: (context, _) =>
            Text(' / ${widget.controller.pageCount}', style: widget.textStyle),
      ),
    ],
  );
}
