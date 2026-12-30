import 'package:flutter/widgets.dart';
import 'package:pdf_bench/pdf_contestant.dart';

/// No viewer: what the app itself takes.
class EmptyPage extends PdfContestant {
  const EmptyPage();

  @override
  Widget view(
    String path, {
    required void Function(PdfBenchController controller) onReady,
    Key? key,
  }) => SizedBox.expand(key: key);
}
