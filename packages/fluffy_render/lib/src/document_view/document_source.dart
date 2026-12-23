import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/document/document.dart';
import 'package:fluffy_render/src/document_view/document_images.dart';
import 'package:fluffy_render/src/document_view/document_rest.dart';
import 'package:fluffy_render/src/document_view/html_slot.dart';
import 'package:fluffy_render/src/document_view/slot_sizes.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/foundation.dart';

/// The page a document view shows, made from its markup when it is needed
/// and, for a small page, let go of between uses: a view at rest keeps the
/// picture it drew, not the engines that drew it, and parsing a message of
/// a few lines again takes well under a millisecond.
final class DocumentSource extends ChangeNotifier {
  DocumentSource({
    required String html,
    required List<String> sheets,
    required this.fonts,
    required this.atoms,
    required this.stylePool,
    this.textStyles,
    this.format,
    this.keepsRest = false,
    this.images,
  }) : _html = html,
       _sheets = sheets {
    images?.addListener(_imageArrived);
  }

  /// Where the pictures of the page come from, or `null` for none.
  final DocumentImages? images;

  void _imageArrived(String url) {
    _dropRest();
    final document = _document;
    if (document == null) {
      notifyListeners();
      return;
    }
    slotSizes.arrived(url);
    document.notifyChanged();
  }

  String _html;

  /// The markup shown, or the text in [format].
  String get html => _html;

  /// Whether it keeps what a view drew when the view goes ([rest]), as a
  /// document a host keeps between views does. A source a view made for
  /// itself goes with the view.
  final bool keepsRest;

  /// The format [html] is in when it is not HTML, such as Markdown: its
  /// builder makes the document from the text and updates it as the text
  /// changes.
  final DocumentFormat? format;

  /// The builder of the document, one per document made.
  DocumentBuilder? _builder;

  /// The builder that made the document from the text in [format], such as
  /// a `MarkdownDocument` with its source map, or `null` for HTML.
  DocumentBuilder? get builder {
    document;
    return _builder;
  }

  final FontResolver fonts;
  final AtomTable atoms;
  final StylePool stylePool;

  /// Text styles shared with the other pages over [atoms], [stylePool] and
  /// [fonts], whose computed styles are the same objects.
  final TextStyleBuilder? textStyles;

  /// Sizes the elements widgets stand in for; it outlives each document.
  late final SlotSizes slotSizes = SlotSizes(images: images);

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
    slotSizes.document = document;
    document.extraSheets.addAll(_sheets);
    final builder = format?.newBuilder();
    _builder = builder;
    switch (builder) {
      case final builder?:
        document.build(builder, html);
      case null:
        document.parse(StringSourceText(_standards(html)));
    }
    _restoreDetails(document);
    _restoreScrolls(document);
    document
      ..applyStyles()
      ..addListener(notifyListeners)
      ..repaints.addListener(_repainted);
    return document;
  }

  /// The `<details>` the reader opened or closed, by their place among the
  /// page's `<details>`: the page is made again from its markup when it was
  /// let go of at rest, and from the first change on when the markup
  /// changes, and each keeps what the reader chose.
  final Set<int> _toggledDetails = {};

  /// Where the reader scrolled boxes to, by their node: the page made again
  /// after it was let go of at rest shows them where they were, as do the
  /// nodes before the first an update changes.
  final Map<int, ui.Offset> _scrolls = {};

  /// Keeps the scroll the reader gave the box [node].
  void noteScroll(int node, ui.Offset offset) {
    if (offset == ui.Offset.zero) {
      _scrolls.remove(node);
      return;
    }

    _scrolls[node] = offset;
  }

  void _restoreScrolls(FluffyDocument document) {
    final scrolls = document.layout.scrollOffsets;
    for (final MapEntry(key: node, value: offset) in _scrolls.entries) {
      if (node < document.arena.length) scrolls[node] = offset;
    }
  }

  bool? _mentionsDetails;

  /// Whether the markup may hold a `<details>`, so a view at rest makes its
  /// page again for a click only when the click may open one.
  bool get mayHaveDetails =>
      _mentionsDetails ??= _html.toLowerCase().contains('<details');

  /// Opens or closes the `<details>` whose summary is [summary], as a click
  /// on it does in a browser. Returns whether it was one's summary.
  bool toggleDetails(int summary) {
    final document = this.document;
    final arena = document.arena;
    final details = arena.parentIdx[summary];
    final isSummary =
        details > 0 &&
        arena.tagAtom[details] == Atoms.details &&
        _summaryOf(arena, details) == summary;
    if (!isSummary) return false;
    var ordinal = 0;
    for (final node in arena.descendants(0)) {
      if (node == details) break;
      if (arena.isElement(node) && arena.tagAtom[node] == Atoms.details) {
        ordinal++;
      }
    }
    if (!_toggledDetails.remove(ordinal)) _toggledDetails.add(ordinal);
    _dropRest();
    _flipDetails(arena, details);
    document.notifyChanged();
    return true;
  }

  /// The summary that opens [details]: its first `<summary>` child.
  static int _summaryOf(DocumentArena arena, int details) {
    for (final node in arena.descendants(details)) {
      final isSummary =
          arena.parentIdx[node] == details &&
          arena.isElement(node) &&
          arena.tagAtom[node] == Atoms.summary;
      if (isSummary) return node;
    }
    return DocumentArena.noNode;
  }

  void _flipDetails(DocumentArena arena, int details) {
    final open = atoms.intern('open');
    switch (arena.hasAttribute(details, open)) {
      case true:
        arena.removeAttribute(details, open);
      case false:
        arena.setAttribute(details, open, '');
    }
    arena.markDirty(
      details,
      DirtyFlags.style | DirtyFlags.layout | DirtyFlags.paint,
    );
  }

  /// Opens or closes again the `<details>` the reader toggled, from node
  /// [from] on: the nodes before it kept their state.
  void _restoreDetails(FluffyDocument document, {int from = 0}) {
    if (_toggledDetails.isEmpty) return;
    final arena = document.arena;
    var ordinal = 0;
    for (final node in arena.descendants(0)) {
      if (!arena.isElement(node) || arena.tagAtom[node] != Atoms.details) {
        continue;
      }
      final toggled = _toggledDetails.contains(ordinal);
      ordinal++;
      if (toggled && node >= from) _flipDetails(arena, node);
    }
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

  /// Whether the markup was updated since the document was last let go of,
  /// as a streamed reply is: a view keeps the document while updates may
  /// follow, so each parses only what changed.
  bool get streaming => _streaming;
  var _streaming = false;

  /// Shows [html] in place of the markup. When it starts as the markup
  /// did, as a reply streamed into the page grows, the elements before the
  /// first that changed keep their nodes, styles, boxes and paragraphs
  /// ([FluffyDocument.reparseTail]), and only what follows is parsed,
  /// styled and laid out again.
  ///
  /// Returns the first node made again: the nodes before it are the same
  /// elements as before. `0` means the page is made again whole, and
  /// [generation] moves on when it is.
  int update(String html) {
    if (html == _html) return _document?.arena.length ?? 0;
    _html = html;
    _dropRest();
    _slotsKept = null;
    _mentionsDetails = null;
    _streaming = true;
    final document = _document;
    if (document == null) {
      _scrolls.clear();
      _noteChange(0);
      notifyListeners();
      return 0;
    }
    final cut = switch (_builder) {
      final builder? => document.rebuildTail(builder, html),
      null => document.reparseTail(StringSourceText(_standards(html))),
    };
    if (cut == DocumentArena.noNode) {
      _scrolls.clear();
      _dropDocument(document);
      _noteChange(0);
      notifyListeners();
      return 0;
    }
    _noteChange(cut);
    _scrolls.removeWhere((node, _) => node >= cut);
    _restoreDetails(document, from: cut);
    _changedFrom = cut;
    _patchedNodes = document.lastPatch;
    document.notifyChanged();
    _changedFrom = 0;
    _patchedNodes = null;
    return cut;
  }

  /// [takeChangedSince]'s answer when no [update] changed the markup.
  static const int unchanged = 1 << 30;

  var _changedSince = unchanged;

  void _noteChange(int cut) {
    if (cut < _changedSince) _changedSince = cut;
  }

  /// The first node the updates since the last call made again, `0` when
  /// one made the page again whole, or [unchanged]; for a view shown a
  /// document its host updates.
  int takeChangedSince() {
    final changed = _changedSince;
    _changedSince = unchanged;
    return changed;
  }

  /// While listeners hear of an [update] that kept the first nodes of the
  /// page, the first node it made again; `0` while they hear of any other
  /// change, which may reach anywhere in the page.
  int get changedFrom => _changedFrom;
  var _changedFrom = 0;

  /// While listeners hear of an [update] that kept every node and changed
  /// only the text of some, those text nodes; `null` otherwise.
  List<int>? get patchedNodes => _patchedNodes;
  List<int>? _patchedNodes;

  /// Restyles the page with [sheets], without parsing it again.
  void setSheets(List<String> sheets) {
    if (listEquals(sheets, _sheets)) return;
    _sheets = sheets;
    _dropRest();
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

  ({Object builder, List<({int node, HtmlSlot slot})> slots})? _slotsKept;

  /// The widgets [builder] gave for the elements of the page, when a view
  /// asked it since the text last changed: a view shown the page again
  /// with the same builder takes them without making the document.
  List<({int node, HtmlSlot slot})>? slotsOf(Object builder) =>
      switch (_slotsKept) {
        (builder: final kept, :final slots) when identical(kept, builder) =>
          slots,
        _ => null,
      };

  /// Keeps the widgets [builder] gave for the page's elements.
  void keepSlots(Object builder, List<({int node, HtmlSlot slot})> slots) {
    _slotsKept = (builder: builder, slots: slots);
  }

  DocumentRest? _rest;

  /// What the last view showed of the page at rest, held while no view
  /// shows it; `null` when none was kept or the page changed since.
  DocumentRest? get rest => _rest;

  /// Holds [rest], given by a view at rest that goes, in place of any
  /// held before.
  void keepRest(DocumentRest rest) {
    _rest?.dispose();
    _rest = rest;
  }

  /// Hands what is held to a view that shows it from now on.
  DocumentRest? takeRest() {
    final rest = _rest;
    _rest = null;
    return rest;
  }

  void _dropRest() {
    _rest?.dispose();
    _rest = null;
  }

  /// Lets the document go; the next use makes it again. What a view kept
  /// of it at rest stays.
  void release() {
    _streaming = false;
    final document = _document;
    if (document == null) return;
    _dropDocument(document);
  }

  void _dropDocument(FluffyDocument document) {
    _document = null;
    _builder = null;
    slotSizes.document = null;
    document
      ..removeListener(notifyListeners)
      ..repaints.removeListener(_repainted)
      ..dispose();
  }

  @override
  void dispose() {
    images?.removeListener(_imageArrived);
    release();
    _dropRest();
    repaints.dispose();
    super.dispose();
  }
}

final class _Repaints extends ChangeNotifier {
  void notify() => notifyListeners();
}
