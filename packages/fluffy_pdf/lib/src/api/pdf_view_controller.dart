import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/api/pdf_form.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/view/selection_driver.dart';
import 'package:fluffy_pdf/src/view/text_finder.dart';
import 'package:fluffy_pdf/src/view/view_editor.dart';
import 'package:fluffy_pdf/src/view/viewport.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';

/// What a view lets its controller do.
@internal
abstract interface class PdfViewHandle {
  PdfDocument get document;
  int get page;
  double get zoom;
  Offset get offset;
  PdfViewport? get viewport;
  ViewEditor? get editor;
  SelectionDriver? get driver;
  PdfTextFinder? get finder;

  Future<void> search(
    String query, {
    required bool matchesCase,
    required bool isWholeWord,
  });

  /// Shows the match [step] further on.
  void moveMatch(int step);

  void show(int? page, {double? x, double? y, double? zoom});

  Future<void> animate(
    int? page, {
    required Duration duration,
    required Curve curve,
    double? x,
    double? y,
    double? zoom,
  });
}

/// Moves a `PdfView` and tells where it is.
///
/// Notifies its listeners when the document opens and when the page, the
/// zoom, the selection or the matches of a search change.
final class PdfViewController extends ChangeNotifier {
  PdfViewHandle? _view;

  /// Whether a document is open, which everything else needs.
  bool get isReady => _view != null;

  /// The open document. The view closes it, unless it was given to the view.
  PdfDocument? get document => _view?.document;

  int get pageCount => _view?.document.pageCount ?? 0;

  /// The page in the middle of the view, counted from 0.
  int get page => _view?.page ?? 0;

  /// 1 is when the pages fit the view.
  double get zoom => _view?.zoom ?? 1;

  /// How far the view is into the document, in logical pixels at the current
  /// zoom.
  Offset get offset => _view?.offset ?? Offset.zero;

  /// Moves to [offset] at once, to come back to where a reader was.
  void jumpToOffset(Offset offset) => _view?.viewport?.moveTo(offset);

  /// Moves to the next page, or the next two if they are side by side.
  Future<void> nextPage() => _turn(1);

  Future<void> previousPage() => _turn(-1);

  Future<void> _turn(int step) async {
    final viewport = _view?.viewport;
    if (viewport != null) await animateToPage(viewport.pageAfter(step));
  }

  /// The page at [position] in the view, and where on it that is in points from
  /// its top left corner. Null beside the pages.
  (int page, Offset at)? toPage(Offset position) =>
      _view?.viewport?.hit(position);

  /// Where the point [at] of [page] is in the view.
  Offset? toView(int page, Offset at) => _view?.viewport?.positionOf(page, at);

  /// Shows the page at [index] at once, or the point ([x], [y]) of it.
  void jumpToPage(int index, {double? x, double? y}) =>
      _view?.show(index, x: x, y: y);

  /// Moves to the page at [index], or to the point ([x], [y]) of it.
  Future<void> animateToPage(
    int index, {
    double? x,
    double? y,
    Duration duration = const Duration(milliseconds: 300),
    Curve curve = Curves.easeInOut,
  }) async =>
      _view?.animate(index, x: x, y: y, duration: duration, curve: curve);

  /// Zooms around the middle of the view at once.
  void setZoom(double zoom) => _view?.show(null, zoom: zoom);

  /// Zooms around the middle of the view.
  Future<void> animateZoom(
    double zoom, {
    Duration duration = const Duration(milliseconds: 200),
    Curve curve = Curves.easeOut,
  }) async =>
      _view?.animate(null, zoom: zoom, duration: duration, curve: curve);

  /// Whether any text is selected.
  bool get hasSelection => !(_view?.driver?.selection.isEmpty ?? true);

  /// The selected text. Reads the pages it is on, which can take a while for
  /// a long document.
  Future<String> selectedText() async =>
      await _view?.driver?.selection.read() ?? '';

  /// The first page with selected text up to the last, each with the left, top,
  /// right and bottom of its selected lines in points. Pages whose text is
  /// still being read are left out.
  Map<int, List<double>> get selectionBoxes {
    final selection = _view?.driver?.selection;
    final start = selection?.start;
    final end = selection?.end;
    if (selection == null || start == null || end == null) return const {};
    return {
      for (var page = start.page; page <= end.page; page++)
        if (selection.boxesOn(page) case final boxes when boxes.isNotEmpty)
          page: boxes,
    };
  }

  /// Copies the selected text to the clipboard.
  Future<void> copySelection() async => _view?.driver?.copy();

  /// Selects the text of the whole document.
  Future<void> selectAll() async => _view?.driver?.selection.selectAll();

  void clearSelection() => _view?.driver?.clear();

  /// Marks the selected text, in the color of new marks unless there is a
  /// [color].
  Future<void> markSelection(PdfAnnotationKind kind, {Color? color}) async =>
      _view?.editor?.markSelection(kind, color: color);

  /// Marks all text from now on as soon as it is selected, puts a note wherever
  /// the page is tapped, or draws where it is touched. Two fingers still move
  /// and zoom the page then, and so does one once a pen has been used. Null
  /// goes back to reading.
  PdfAnnotationKind? get markMode => _view?.editor?.markMode;

  set markMode(PdfAnnotationKind? value) => _view?.editor?.markMode = value;

  /// The color of new highlights, notes and drawings.
  Color? get markColor => _view?.editor?.markColor;

  set markColor(Color? value) {
    if (value != null) _view?.editor?.markColor = value;
  }

  /// How wide the lines of new drawings are, in points.
  double? get lineWidth => _view?.editor?.lineWidth;

  set lineWidth(double? value) {
    if (value != null) _view?.editor?.lineWidth = value;
  }

  /// The field that is being filled in, or null. Set it to open another one,
  /// or to null to close it.
  PdfFormField? get openField => _view?.editor?.openField?.field;

  set openField(PdfFormField? value) {
    final editor = _view?.editor;
    if (value == null) {
      if (editor?.openField != null) editor?.close();
      return;
    }
    if (value.boxes.firstOrNull case final box?) editor?.open(value, box);
  }

  /// The annotation that was tapped, or null.
  PdfAnnotation? get selectedAnnotation => _view?.editor?.selected;

  set selectedAnnotation(PdfAnnotation? value) => _view?.editor?.select(value);

  /// Finds [query] in the document, marks it and shows the first match from
  /// the current page on. Completes when all pages have been searched; the
  /// [matches] fill up meanwhile.
  Future<void> search(
    String query, {
    bool matchesCase = false,
    bool isWholeWord = false,
  }) async => _view?.search(
    query,
    matchesCase: matchesCase,
    isWholeWord: isWholeWord,
  );

  /// What the search found so far, from the first page to the last.
  List<PdfMatch> get matches => _view?.finder?.matches ?? const [];

  /// The index of the match that is shown, or -1.
  int get currentMatch => _view?.finder?.current ?? -1;

  bool get isSearching => _view?.finder?.isSearching ?? false;

  /// Shows the match at [index].
  void showMatch(int index) => _view?.moveMatch(index - currentMatch);

  /// Shows the next match, or the first one after the last.
  void nextMatch() => _view?.moveMatch(1);

  /// Shows the match before, or the last one before the first.
  void previousMatch() => _view?.moveMatch(-1);

  /// Stops the search and removes its marks.
  void clearSearch() => _view?.finder?.clear();

  /// Called by the view.
  @internal
  void attach(PdfViewHandle view) {
    _view = view;
    notifyListeners();
  }

  /// Called by the view.
  @internal
  void detach(PdfViewHandle view) {
    if (identical(_view, view)) _view = null;
  }

  /// Called by the view.
  @internal
  void changed() => notifyListeners();
}
