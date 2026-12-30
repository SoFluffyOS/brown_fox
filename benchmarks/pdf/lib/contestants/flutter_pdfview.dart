import 'package:flutter/widgets.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:pdf_bench/pdf_contestant.dart';

class FlutterPdfview extends PdfContestant {
  const FlutterPdfview();

  @override
  Widget view(
    String path, {
    required void Function(PdfBenchController controller) onReady,
    Key? key,
  }) => PDFView(
    key: key,
    filePath: path,
    // One long column of pages, as the others show them.
    pageSnap: false,
    pageFling: false,
    autoSpacing: false,
    colorMode: PdfColorMode.light,
    onViewCreated: (controller) => onReady(_PdfviewController(controller)),
  );
}

class _PdfviewController implements PdfBenchController {
  const _PdfviewController(this._controller);

  final PDFViewController _controller;

  @override
  Future<void> jump(int index) => _controller.setPage(index);

  @override
  Future<void> zoom(double scale) => _controller.setScale(scale);
}
