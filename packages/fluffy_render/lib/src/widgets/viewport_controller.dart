import 'dart:math' as math;

import 'package:fluffy_render/src/widgets/scroll_animation.dart';
import 'package:flutter/foundation.dart';

/// The vertical scroll position of an [HtmlView].
final class HtmlViewportController extends ChangeNotifier {
  double _scrollY = 0;
  double _maxScroll = 0;
  double _viewportHeight = 0;
  double _contentHeight = 0;
  double _zoom = 1;
  double? _wantedScroll;

  /// The smallest and largest [zoom].
  static const minZoom = 0.25;
  static const maxZoom = 5.0;

  double get scrollY => _scrollY;

  double get maxScroll => _maxScroll;

  double get viewportHeight => _viewportHeight;

  double get contentHeight => _contentHeight;

  /// The page scale: `2` draws everything twice as large and lays the page
  /// out for half the width, as a browser's zoom does. Scroll positions and
  /// extents stay in page units.
  double get zoom => _zoom;

  set zoom(double value) {
    final next = value.clamp(minZoom, maxZoom);
    if (next == _zoom) return;
    _zoom = next;
    notifyListeners();
  }

  /// Scrolls to [value] once the content is tall enough, for a page that
  /// has not been laid out yet, such as one restored from a saved session.
  void restoreScroll(double value) {
    scrollTo(value);
    _wantedScroll = value;
  }

  ScrollAnimation? _animation;

  /// Whether a smooth scroll is on its way.
  bool get isAnimating => _animation?.isActive ?? false;

  /// Moves to [value] over a few frames, as a page's smooth scroll does. A
  /// later [scrollTo] or [animateTo] takes over from it.
  void animateTo(double value) {
    _animation?.cancel();
    _wantedScroll = null;
    final from = _scrollY;
    final animation = ScrollAnimation(
      onStep: (fraction) => _moveTo(from + (value - from) * fraction),
    );
    _animation = animation;
    animation.start();
  }

  /// Moves to [value], clamped to the content.
  void scrollTo(double value) {
    _animation?.cancel();
    _animation = null;
    _moveTo(value);
  }

  void _moveTo(double value) {
    _wantedScroll = null;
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
    if (_wantedScroll case final wanted? when _maxScroll > 0) {
      _wantedScroll = null;
      _scrollY = wanted.clamp(0.0, _maxScroll);
    }
    if (_scrollY > _maxScroll) _scrollY = _maxScroll;
  }

  @override
  void dispose() {
    _animation?.cancel();
    _animation = null;
    super.dispose();
  }
}
