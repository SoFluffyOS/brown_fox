import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// The vertical scroll position of an [HtmlView].
final class HtmlViewportController extends ChangeNotifier {
  double _scrollY = 0;
  double _maxScroll = 0;
  double _viewportHeight = 0;
  double _contentHeight = 0;

  double get scrollY => _scrollY;

  double get maxScroll => _maxScroll;

  double get viewportHeight => _viewportHeight;

  double get contentHeight => _contentHeight;

  /// Moves to [value], clamped to the content.
  void scrollTo(double value) {
    final next = value.clamp(0.0, _maxScroll);
    if (next == _scrollY) return;
    _scrollY = next;
    notifyListeners();
  }

  void scrollBy(double delta) => scrollTo(_scrollY + delta);

  /// Called by the render object after layout.
  void updateExtent(double contentHeight, double viewportHeight) {
    _contentHeight = contentHeight;
    _viewportHeight = viewportHeight;
    _maxScroll = math.max(0, contentHeight - viewportHeight);
    if (_scrollY > _maxScroll) _scrollY = _maxScroll;
  }
}
