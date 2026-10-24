import 'dart:async';
import 'dart:math' as math;

import 'package:fluffy_render/fluffy_render.dart';

/// Find in page for one session: runs the search, keeps the matches painted
/// over the page, and moves the scroll to the match in focus.
final class PageFind {
  PageFind({required this.document, required this.controller}) {
    highlights.onStale = () => scheduleMicrotask(refresh);
  }

  final FluffyDocument Function() document;
  final HtmlViewportController controller;

  /// What the view paints; listen to it for the count and the position.
  final FindHighlights highlights = FindHighlights();

  var _query = '';
  var _disposed = false;

  String get query => _query;

  /// How many matches the page has.
  int get count => highlights.matches.length;

  /// The match in focus, counting from `0`, or `-1`.
  int get index => highlights.current;

  /// Finds [query] and moves to its first match; returns how many there are.
  int search(String query) {
    _query = query;
    return _run(0, scroll: true);
  }

  /// Goes to the next match, wrapping around the page.
  void next() => _move(1);

  /// Goes to the previous match, wrapping around the page.
  void previous() => _move(-1);

  /// Stops finding and removes the highlights.
  void clear() {
    _query = '';
    highlights.clear();
  }

  /// Finds the same text again after the page changed, staying on the
  /// match that was in focus when it is still there.
  void refresh() {
    if (_disposed || _query.isEmpty) return;
    _run(math.max(0, index), scroll: false);
  }

  void _move(int step) {
    final total = count;
    if (total == 0) return;
    final target = (index + step) % total;
    highlights.focus(target);
    _reveal();
  }

  int _run(int focus, {required bool scroll}) {
    final page = document();
    if (_query.trim().isEmpty) {
      highlights.clear();
      return 0;
    }
    page.pump(page.layout.viewportWidth, page.layout.viewportHeight);
    final matches = TextFinder(page).find(_query);
    highlights.show(
      matches,
      focus,
      layout: (page.layout.viewportWidth, controller.zoom),
    );
    if (scroll) _reveal();
    return matches.length;
  }

  void _reveal() {
    final bounds = highlights.currentBounds;
    if (bounds == null) return;
    final top = controller.scrollY;
    final height = controller.viewportHeight;
    const margin = 24.0;
    final isVisible =
        bounds.top >= top + margin && bounds.bottom <= top + height - margin;
    if (isVisible) return;
    controller.scrollTo(bounds.center.dy - height / 2);
  }

  void dispose() {
    _disposed = true;
    highlights.dispose();
  }
}
