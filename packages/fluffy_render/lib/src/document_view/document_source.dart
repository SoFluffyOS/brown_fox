import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/slot_sizes.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/foundation.dart';

/// The page a document view shows, made from its markup when it is needed
/// and, for a small page, let go of between uses: a view at rest keeps the
/// picture it drew, not the engines that drew it, and parsing a message of
/// a few lines again takes well under a millisecond.
final class DocumentSource extends ChangeNotifier {
  DocumentSource({
    required this.html,
    required List<String> sheets,
    required this.fonts,
    required this.atoms,
    required this.stylePool,
    this.textStyles,
  }) : _sheets = sheets;

  final String html;
  final FontResolver fonts;
  final AtomTable atoms;
  final StylePool stylePool;

  /// Text styles shared with the other pages over [atoms], [stylePool] and
  /// [fonts], whose computed styles are the same objects.
  final TextStyleBuilder? textStyles;

  /// Sizes the elements widgets stand in for; it outlives each document.
  final SlotSizes slotSizes = SlotSizes();

  List<String> _sheets;

  /// The largest markup let go of at rest, in characters.
  static const int releasableLength = 16 * 1024;

  /// Whether the page is small enough to be made again when needed.
  bool get releasable => html.length <= releasableLength;

  FluffyDocument? _document;

  /// How many documents were made, so a holder can tell a new one.
  int generation = 0;

  /// Repaints of the page that need no layout.
  final ChangeNotifier repaints = _Repaints();

  bool get isLoaded => _document != null;

  /// The document, made from the markup if it was let go of.
  FluffyDocument get document => _document ??= _make();

  FluffyDocument _make() {
    generation++;
    final document = FluffyDocument(
      fonts: fonts,
      replacedSizes: slotSizes,
      styleOnDemand: false,
      capacity: (html.length ~/ 12).clamp(64, 1024),
      atoms: atoms,
      stylePool: stylePool,
      textStyles: textStyles,
    );
    document.extraSheets.addAll(_sheets);
    document
      ..parse(StringSourceText(_standards(html)))
      ..applyStyles()
      ..addListener(notifyListeners)
      ..repaints.addListener(_repainted);
    return document;
  }

  /// A fragment without a doctype is laid out in standards mode, as the
  /// page a host writes is, not in the quirks a browser keeps for old
  /// pages: a table there would not take the size of its text.
  static String _standards(String html) {
    final start = html.trimLeft();
    if (start.length >= 9 &&
        start.substring(0, 9).toLowerCase() == '<!doctype') {
      return html;
    }
    return '<!doctype html>$html';
  }

  void _repainted() => (repaints as _Repaints).notify();

  /// Restyles the page with [sheets], without parsing it again.
  void setSheets(List<String> sheets) {
    if (listEquals(sheets, _sheets)) return;
    _sheets = sheets;
    final document = _document;
    if (document == null) {
      notifyListeners();
      return;
    }
    document.extraSheets
      ..clear()
      ..addAll(sheets);
    document
      ..reloadStyles()
      ..notifyChanged();
  }

  /// Lets the document go; the next use makes it again.
  void release() {
    final document = _document;
    if (document == null) return;
    _document = null;
    document
      ..removeListener(notifyListeners)
      ..repaints.removeListener(_repainted)
      ..dispose();
  }

  @override
  void dispose() {
    release();
    repaints.dispose();
    super.dispose();
  }
}

final class _Repaints extends ChangeNotifier {
  void notify() => notifyListeners();
}
