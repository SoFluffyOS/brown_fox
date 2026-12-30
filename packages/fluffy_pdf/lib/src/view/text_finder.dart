import 'dart:collection';

import 'package:fluffy_pdf/src/api/pdf_document.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:flutter/foundation.dart';

/// Searches a document and keeps what was found, in the order of the pages.
final class PdfTextFinder extends ChangeNotifier {
  PdfTextFinder(this._document);

  final PdfDocument _document;
  final List<PdfMatch> _matches = [];
  int _current = -1;
  bool _isSearching = false;
  bool _isDisposed = false;

  /// Counts the searches, so that an older one stops.
  int _turn = 0;

  List<PdfMatch> get matches => UnmodifiableListView(_matches);

  int get count => _matches.length;

  /// The match that is shown, or -1.
  int get current => _current;

  PdfMatch? get currentMatch => switch (_current) {
    < 0 => null,
    final index => _matches[index],
  };

  bool get isSearching => _isSearching;

  /// Looks for [query] from [page] on to the end, then in the pages before.
  /// Calls [onFirst] with the first match.
  Future<void> search(
    String query, {
    required int page,
    required bool matchesCase,
    required bool isWholeWord,
    required void Function(PdfMatch match) onFirst,
  }) async {
    clear();
    if (query.trim().isEmpty) return;
    final turn = _turn;
    _isSearching = true;
    notifyListeners();
    try {
      await _run(
        turn,
        query,
        page: page,
        matchesCase: matchesCase,
        isWholeWord: isWholeWord,
        onFirst: onFirst,
      );
    } on Object {
      // Nobody waits for a search of a document that was closed.
      if (turn == _turn && !_isDisposed) rethrow;
    } finally {
      if (turn == _turn && !_isDisposed) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  Future<void> _run(
    int turn,
    String query, {
    required int page,
    required bool matchesCase,
    required bool isWholeWord,
    required void Function(PdfMatch match) onFirst,
  }) async {
    var before = 0;
    for (final (from, to) in [(page, _document.pageCount), (0, page)]) {
      final parts = _document.searchParts(
        query,
        from: from,
        to: to,
        matchesCase: matchesCase,
        isWholeWord: isWholeWord,
      );
      await for (final part in parts) {
        if (turn != _turn || _isDisposed) return;
        if (part.isEmpty) continue;
        if (from == page) {
          _matches.addAll(part);
        } else {
          _matches.insertAll(before, part);
          before += part.length;
          if (_current >= 0) _current += part.length;
        }
        if (_current < 0) {
          _current = 0;
          onFirst(part.first);
        }
        notifyListeners();
      }
      if (page == 0) break;
    }
  }

  /// Goes to the match [step] further on, and around at the ends.
  PdfMatch? move(int step) {
    if (_matches.isEmpty) return null;
    _current = (_current + step) % _matches.length;
    notifyListeners();
    return _matches[_current];
  }

  void clear() {
    _turn++;
    _isSearching = false;
    if (_matches.isEmpty) return;
    _matches.clear();
    _current = -1;
    notifyListeners();
  }

  /// Calls [visit] for each match on [page].
  void visitPage(
    int page,
    void Function(PdfMatch match, {required bool isCurrent}) visit,
  ) {
    var low = 0;
    var high = _matches.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_matches[middle].page < page) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    for (var i = low; i < _matches.length && _matches[i].page == page; i++) {
      visit(_matches[i], isCurrent: i == _current);
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
