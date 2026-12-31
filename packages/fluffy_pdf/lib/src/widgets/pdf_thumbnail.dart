import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_view_controller.dart';
import 'package:flutter/widgets.dart';

/// A small picture of a page, as large as its box allows. It is drawn again
/// when the page changes.
final class PdfThumbnail extends StatefulWidget {
  const PdfThumbnail(
    this.document,
    this.page, {
    this.color = const Color(0xFFFFFFFF),
    this.isDark,
    this.border,
    super.key,
  });

  final PdfDocument document;

  /// Counted from 0.
  final int page;

  /// The color of the paper.
  final Color color;

  /// Shows the page light on dark, as `PdfView.isDark` does. Null does what
  /// the system is set to.
  final bool? isDark;

  /// Drawn over the edge of the page.
  final BoxBorder? border;

  @override
  State<PdfThumbnail> createState() => _PdfThumbnailState();
}

final class _PdfThumbnailState extends State<PdfThumbnail> {
  ui.Image? _image;
  int _width = 0;
  bool _isDark = false;

  /// How many times as wide as high the page is.
  double _aspect = 0.7;
  int _turn = 0;
  StreamSubscription<Set<int>>? _changes;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _findBrightness();
  }

  void _findBrightness() {
    final isDark =
        widget.isDark ??
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    if (isDark == _isDark) return;
    _isDark = isDark;
    _width = 0;
  }

  @override
  void didUpdateWidget(PdfThumbnail old) {
    super.didUpdateWidget(old);
    _findBrightness();
    final isSame =
        identical(old.document, widget.document) &&
        old.page == widget.page &&
        old.color == widget.color;
    if (isSame) return;
    _width = 0;
    _listen();
  }

  void _listen() {
    unawaited(_changes?.cancel());
    _changes = widget.document.changedPages.listen((pages) {
      if (pages.contains(widget.page)) setState(() => _width = 0);
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    _image?.dispose();
    super.dispose();
  }

  Future<void> _draw(Size box, double pixelRatio) async {
    final turn = ++_turn;
    try {
      final size = await widget.document.pageSize(widget.page);
      if (turn != _turn || !mounted) return;
      final scale = math.min(box.width / size.width, box.height / size.height);
      final image = await widget.document.render(
        widget.page,
        width: math.max(1, (size.width * scale * pixelRatio).round()),
        background: widget.color,
        isDark: _isDark,
      );
      if (turn != _turn || !mounted) return image.dispose();
      setState(() {
        _aspect = size.width / size.height;
        _image?.dispose();
        _image = image;
      });
    } on Object {
      // The document was closed, or the page cannot be read: the box stays
      // empty.
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.constrain(const Size(120, 160));
      final pixelRatio = MediaQuery.devicePixelRatioOf(context);
      final width = (box.width * pixelRatio).round();
      if (width != _width && !box.isEmpty) {
        _width = width;
        unawaited(_draw(box, pixelRatio));
      }
      return Semantics(
        image: true,
        label: '${widget.page + 1}',
        textDirection: TextDirection.ltr,
        child: SizedBox.fromSize(
          size: box,
          child: Center(
            child: AspectRatio(
              aspectRatio: _aspect,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(border: widget.border),
                child: RawImage(image: _image, fit: BoxFit.fill),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// All the pages as thumbnails to scroll through. A tap goes to a page of the
/// view that [controller] is for.
final class PdfThumbnails extends StatelessWidget {
  const PdfThumbnails(
    this.controller, {
    this.scrollDirection = Axis.vertical,
    this.extent = 160,
    this.isDark,
    this.selectedColor = const Color(0xFF2F7CF6),
    this.textStyle = const TextStyle(color: Color(0xFF606060), fontSize: 12),
    super.key,
  });

  final PdfViewController controller;
  final Axis scrollDirection;

  /// How much room each has along the list.
  final double extent;

  /// Shows the pages light on dark: the same as the `PdfView`'s `isDark`.
  /// Null does what the system is set to.
  final bool? isDark;

  /// The color of the frame around the page that is shown.
  final Color selectedColor;

  /// For the page numbers.
  final TextStyle textStyle;

  Widget _page(PdfDocument document, int index) {
    final isShown = index == controller.page;
    return Semantics(
      button: true,
      selected: isShown,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => controller.jumpToPage(index),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              Expanded(
                child: PdfThumbnail(
                  document,
                  index,
                  isDark: isDark,
                  border: Border.all(
                    color: switch (isShown) {
                      true => selectedColor,
                      false => const Color(0x30000000),
                    },
                    width: switch (isShown) {
                      true => 2,
                      false => 1,
                    },
                  ),
                ),
              ),
              const SizedBox(height: 4),
              ExcludeSemantics(
                child: Text('${index + 1}', style: textStyle),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final document = controller.document;
      if (document == null) return const SizedBox.expand();
      return ListView.builder(
        scrollDirection: scrollDirection,
        itemExtent: extent,
        itemCount: controller.pageCount,
        itemBuilder: (context, index) => _page(document, index),
      );
    },
  );
}
