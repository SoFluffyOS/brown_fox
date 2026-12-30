import 'package:flutter/widgets.dart';

/// What the benchmark asks of a viewer once it shows a document.
abstract interface class PdfBenchController {
  /// Shows the page with [index], counted from 0, without an animation.
  Future<void> jump(int index);

  /// Shows the page at [scale] times the width of the view.
  Future<void> zoom(double scale);
}

/// A viewer in the PDF benchmark.
///
/// Set it up as its own documentation recommends. Each gets an app of its
/// own, so none carries the code of another.
abstract class PdfContestant {
  const PdfContestant();

  /// Shows the file at [path], and calls [onReady] once it can be moved.
  Widget view(
    String path, {
    required void Function(PdfBenchController controller) onReady,
    Key? key,
  });
}
