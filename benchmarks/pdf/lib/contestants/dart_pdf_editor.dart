import 'dart:async';
import 'dart:io';

import 'package:dart_pdf_editor/dart_pdf_editor.dart';
import 'package:flutter/widgets.dart';
import 'package:pdf_bench/pdf_contestant.dart';

class DartPdfEditor extends PdfContestant {
  const DartPdfEditor();

  @override
  Widget view(
    String path, {
    required void Function(PdfBenchController controller) onReady,
    Key? key,
  }) => _DartPdfEditorView(key: key, path: path, onReady: onReady);
}

class _DartPdfEditorView extends StatefulWidget {
  const _DartPdfEditorView({
    required this.path,
    required this.onReady,
    super.key,
  });

  final String path;
  final void Function(PdfBenchController controller) onReady;

  @override
  State<_DartPdfEditorView> createState() => _DartPdfEditorViewState();
}

class _DartPdfEditorViewState extends State<_DartPdfEditorView>
    implements PdfBenchController {
  final PdfViewerController _controller = PdfViewerController();
  PdfDocument? _document;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final bytes = await File(widget.path).readAsBytes();
    if (!mounted) return;
    setState(() => _document = PdfDocument.open(bytes));
    widget.onReady(this);
  }

  @override
  Future<void> jump(int index) =>
      _controller.animateToPage(index, duration: Duration.zero);

  @override
  Future<void> zoom(double scale) async => _controller.setZoom(scale);

  @override
  Widget build(BuildContext context) {
    final document = _document;
    if (document == null) return const SizedBox.expand();
    return PdfViewer(
      document: document,
      controller: _controller,
      initialFit: PdfViewerFit.width,
    );
  }
}
