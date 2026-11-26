import 'dart:collection';

import 'package:fluffy_svg/src/widgets/svg_loader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The text of pictures whose loaders had to wait (assets, files, URLs), by
/// loader and asset bundle: a picture shown again, as an icon scrolled back
/// into a list, is drawn at once, and the widgets that ask for the same text
/// while it loads share one load. The least recently used go first.
final class SvgSourceCache {
  /// A cache holding the text of at most [maxEntries] pictures.
  SvgSourceCache({this.maxEntries = 256});

  /// The cache the widgets of this process share.
  static final SvgSourceCache shared = SvgSourceCache();

  /// The most texts the cache keeps.
  final int maxEntries;

  final LinkedHashMap<(Object, AssetBundle), String> _texts = LinkedHashMap();
  final Map<(Object, AssetBundle), Future<String>> _pending = {};

  /// The number of texts held.
  int get length => _texts.length;

  /// The text [loader] gave from [bundle] before, or `null`.
  String? textOf(SvgLoader loader, AssetBundle bundle) {
    final key = (loader.cacheKey, bundle);
    final text = _texts.remove(key);
    if (text != null) _texts[key] = text;
    return text;
  }

  /// The text of [loader], read from [bundle] once: kept after that, and
  /// shared by every caller while it loads.
  Future<String> load(SvgLoader loader, AssetBundle bundle) {
    if (textOf(loader, bundle) case final text?) return SynchronousFuture(text);
    final key = (loader.cacheKey, bundle);
    if (_pending[key] case final pending?) return pending;
    Future<String>? loading;
    var done = false;
    void settle() {
      done = true;
      if (identical(_pending[key], loading)) _pending.remove(key);
    }

    final started = loader
        .load(bundle)
        .then(
          (text) {
            settle();
            _texts[key] = text;
            if (_texts.length > maxEntries) _texts.remove(_texts.keys.first);
            return text;
          },
          onError: (Object error, StackTrace stackTrace) {
            settle();
            Error.throwWithStackTrace(error, stackTrace);
          },
        );
    loading = started;
    // A loader that answered at once has nothing left to share.
    if (!done) _pending[key] = started;
    return started;
  }

  /// Forgets the text of [loader] from [bundle], so the next [load] reads
  /// it again, as after the asset changed on a hot reload.
  void evict(SvgLoader loader, AssetBundle bundle) =>
      _texts.remove((loader.cacheKey, bundle));

  /// Forgets every text.
  void clear() {
    _texts.clear();
    _pending.clear();
  }
}
