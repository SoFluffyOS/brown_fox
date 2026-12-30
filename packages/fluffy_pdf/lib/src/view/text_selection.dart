import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/text/page_lines.dart';
import 'package:flutter/foundation.dart';

/// A place between two letters: the page, and the letters before it there.
typedef TextPlace = ({int page, int index});

bool _isBefore(TextPlace a, TextPlace b) =>
    a.page < b.page || a.page == b.page && a.index < b.index;

/// The part of the text that is selected, and the texts of the pages in use.
final class PdfTextSelection extends ChangeNotifier {
  PdfTextSelection(this._document);

  final PdfDocument _document;

  /// Texts of pages, the ones used last at the end.
  final Map<int, PageText> _texts = {};
  final Map<int, Future<PageText?>> _loading = {};

  /// More than fit a view, or they would push each other out for ever.
  static const int _keptTexts = 64;

  /// What was selected first, such as a word. It stays selected when the
  /// selection grows to either side.
  (TextPlace, TextPlace)? _origin;
  TextPlace? _start;
  TextPlace? _end;
  bool _isDisposed = false;

  /// Counts the changes, so that an answer that comes too late is dropped.
  int _turn = 0;

  bool get isEmpty => _start == null;

  TextPlace? get start => _start;

  TextPlace? get end => _end;

  /// The text of [page] if it has been read. Reads it otherwise, and tells
  /// the listeners when that is done.
  PageText? textOf(int page) {
    final text = _texts.remove(page);
    if (text != null) return _texts[page] = text;
    unawaited(load(page));
    return null;
  }

  Future<PageText?> load(int page) async {
    final known = _texts[page];
    if (known != null) return known;
    return _loading[page] ??= _read(page);
  }

  Future<PageText?> _read(int page) async {
    try {
      final text = await _document.text(page);
      if (_isDisposed) return null;
      _texts[page] = text;
      if (_texts.length > _keptTexts) _texts.remove(_texts.keys.first);
      notifyListeners();
      return text;
    } on Object {
      // A page that cannot be read has no text to select. This also happens
      // when the document is closed meanwhile.
      return null;
    } finally {
      unawaited(_loading.remove(page));
    }
  }

  /// Selects the word at ([x], [y]) on [page]. Returns whether there is one
  /// within [slack] points.
  Future<bool> selectWord(int page, double x, double y, double slack) async {
    final turn = ++_turn;
    final text = await load(page);
    if (text == null || turn != _turn || _isDisposed) return false;
    final letter = text.letterAt(x, y, slack: slack);
    if (letter < 0) return false;
    final (start, end) = text.wordAt(letter);
    _begin((page: page, index: start), (page: page, index: end));
    return true;
  }

  /// Starts to select at ([x], [y]) on [page].
  Future<void> startAt(int page, double x, double y) async {
    final turn = ++_turn;
    final text = await load(page);
    if (text == null || turn != _turn || _isDisposed) return;
    final place = (page: page, index: text.placeAt(x, y));
    _begin(place, place);
  }

  void _begin(TextPlace start, TextPlace end) {
    _origin = (start, end);
    _set(start, end);
  }

  /// Keeps one end while the other is dragged by its handle.
  void holdEnd({required bool isStart}) {
    final kept = switch (isStart) {
      true => _end,
      false => _start,
    };
    if (kept != null) _origin = (kept, kept);
  }

  /// Extends the selection to ([x], [y]) on [page]. Until the text of that
  /// page has been read, nothing changes.
  void extendTo(int page, double x, double y) {
    final origin = _origin;
    final text = textOf(page);
    if (origin == null || text == null) return;
    final place = (page: page, index: text.placeAt(x, y));
    final (from, to) = origin;
    var start = from;
    var end = to;
    if (_isBefore(place, start)) start = place;
    if (_isBefore(end, place)) end = place;
    _set(start, end);
  }

  /// Selects the whole document.
  Future<void> selectAll() async {
    final turn = ++_turn;
    final last = _document.pageCount - 1;
    if (last < 0) return;
    final text = await load(last);
    if (turn != _turn || _isDisposed) return;
    _begin(
      (page: 0, index: 0),
      (page: last, index: text?.text.length ?? 0),
    );
  }

  void clear() {
    _turn++;
    _origin = null;
    if (_start == null) return;
    _start = null;
    _end = null;
    notifyListeners();
  }

  void _set(TextPlace start, TextPlace end) {
    if (start == _start && end == _end) return;
    _start = start;
    _end = end;
    notifyListeners();
  }

  /// Which letters of [page] are selected, if its text has [length] of them.
  (int, int)? rangeOn(int page, int length) {
    final start = _start;
    final end = _end;
    if (start == null || end == null) return null;
    if (page < start.page || page > end.page) return null;
    final from = switch (page == start.page) {
      true => start.index,
      false => 0,
    };
    final to = switch (page == end.page) {
      true => math.min(end.index, length),
      false => length,
    };
    if (from >= to) return null;
    return (from, to);
  }

  /// The selected part of [page] line by line, in points.
  List<double> boxesOn(int page) {
    final start = _start;
    final end = _end;
    if (start == null || end == null) return const [];
    if (page < start.page || page > end.page) return const [];
    final text = textOf(page);
    if (text == null) return const [];
    final range = rangeOn(page, text.text.length);
    if (range == null) return const [];
    return text.boxesOf(range.$1, range.$2);
  }

  /// The selected text, read page by page.
  Future<String> read() async {
    final start = _start;
    final end = _end;
    if (start == null || end == null) return '';
    final all = StringBuffer();
    for (var page = start.page; page <= end.page && !_isDisposed; page++) {
      // Not through [load], which would push out the pages in view.
      final text = (_texts[page] ?? await _document.text(page)).text;
      final from = switch (page == start.page) {
        true => math.min(start.index, text.length),
        false => 0,
      };
      final to = switch (page == end.page) {
        true => math.min(end.index, text.length),
        false => text.length,
      };
      if (page > start.page) all.write('\n');
      if (from < to) all.write(text.substring(from, to));
    }
    return all.toString();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
