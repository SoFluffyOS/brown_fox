import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf_bench/pdf_contestant.dart';

class FluffyPdf extends PdfContestant {
  const FluffyPdf();

  @override
  Widget view(
    String path, {
    required void Function(PdfBenchController controller) onReady,
    Key? key,
  }) => _FluffyPdfView(key: key, path: path, onReady: onReady);
}

class _FluffyPdfView extends StatefulWidget {
  const _FluffyPdfView({required this.path, required this.onReady, super.key});

  final String path;
  final void Function(PdfBenchController controller) onReady;

  @override
  State<_FluffyPdfView> createState() => _FluffyPdfViewState();
}

class _FluffyPdfViewState extends State<_FluffyPdfView>
    implements PdfBenchController {
  final PdfViewController _controller = PdfViewController();
  bool _isReady = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_check);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _check() {
    if (_isReady || !_controller.isReady) return;
    _isReady = true;
    widget.onReady(this);
  }

  @override
  Future<void> jump(int index) async => _controller.jumpToPage(index);

  @override
  Future<void> zoom(double scale) async => _controller.setZoom(scale);

  @override
  Widget build(BuildContext context) =>
      PdfView(PdfSourceRef.file(widget.path), controller: _controller);
}
