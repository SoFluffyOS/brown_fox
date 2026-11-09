import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/fonts/font_clock.dart';
import 'package:lumide_html_preview/src/fonts/font_load.dart';
import 'package:lumide_html_preview/src/fonts/woff2.dart';

/// The web fonts of the page on screen: fetches them, registers them with the
/// engine and decides when each may draw, by its `font-display` schedule as
/// Chrome keeps it.
///
/// During the block period the font's family is marked blocked, so text set
/// in it takes the fallback's room without being drawn; after it, or once
/// the font arrives, the page is laid out again. A font that arrives after
/// its swap period is registered but not used: the next page that asks for
/// it finds it loaded, as a browser finds it cached.
final class PageFonts {
  PageFonts({
    required this.resolver,
    required this.clock,
    required this.namespace,
    required this.addressOf,
    required this.fetch,
    required this.changed,
    this.onScratchFreed,
  });

  final FontResolver resolver;
  final FontClock clock;

  /// Prefix of the engine names the page's fonts are registered under, so a
  /// page can never replace a family the IDE itself uses.
  final String Function() namespace;

  /// Where the file [reference] names lives, or `null` when it cannot be
  /// fetched. Two references to one file give one address.
  final String? Function(String reference) addressOf;

  /// Reads the file at an address [addressOf] gave.
  final Future<Uint8List?> Function(String address) fetch;

  /// Something the page shows changed: it is laid out and drawn again.
  final void Function() changed;

  /// Native memory was released by decoding a font.
  final void Function()? onScratchFreed;

  /// Fonts already handed to the engine, by namespaced family and address.
  /// The engine cannot forget a font, so each is registered once.
  static final Set<String> _registered = {};

  final Map<String, FontLoad> _loads = {};
  final Map<String, ({int startedAt, Future<Uint8List?> bytes})> _preloads = {};
  final Map<String, int> _blocking = {};
  final List<void Function()> _listeners = [];
  var _generation = 0;
  var _disposed = false;

  /// Whether the page on screen has been drawn once.
  var _drawn = false;

  /// Every `@font-face` rule that began loading, in the order it began.
  Iterable<FontLoad> get loads => _loads.values;

  /// Whether a font is still on its way.
  bool get hasPending =>
      _loads.values.any((load) => load.status == FontLoadStatus.loading);

  /// The load of [face], or `null` before it began.
  FontLoad? loadOf(FontFaceRule face) => _loads[keyOf(face)];

  /// Calls [listener] whenever a load starts, ends or changes period.
  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// What tells one `@font-face` rule from the page's others.
  static String keyOf(FontFaceRule face) => face.key;

  /// A new page is being fetched: the files its markup preloads start now,
  /// and what the page before preloaded is forgotten.
  void beginLoad() => _preloads.clear();

  /// Starts fetching the font [reference] names before any style asks for it,
  /// as `<link rel="preload" as="font">` does. Its time counts from here when
  /// an `@font-face` for it begins later.
  void preload(String reference) {
    final address = addressOf(reference);
    if (address == null || _preloads.containsKey(address)) return;
    _preloads[address] = (startedAt: clock.nowMs, bytes: fetch(address));
  }

  /// The page on screen was drawn for the first time: Chrome's rendering
  /// has begun, and an `optional` font that comes after it is not used.
  void pageDrawn() => _drawn = true;

  /// The page on screen changed: the loads of the one before are dropped.
  void beginPage() {
    _generation++;
    _drawn = false;
    resolver.forgetFaces();
    for (final load in _loads.values) {
      load.cancelTimer?.call();
    }
    _loads.clear();
    for (final name in _blocking.keys) {
      resolver.setBlocked(name, blocked: false);
    }
    _blocking.clear();
    _notify();
  }

  void dispose() {
    _disposed = true;
    beginPage();
    _listeners.clear();
    _preloads.clear();
  }

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Starts the fonts of [faces] that have not begun, registering them under
  /// names of the page's own, and maps the names the page's CSS uses onto
  /// them once they are ready to draw.
  void start(List<FontFaceRule> faces) {
    final fresh = [
      for (final face in faces)
        if (!_loads.containsKey(keyOf(face))) face,
    ];
    if (fresh.isEmpty) return;
    final prefix = namespace();
    final blockedBefore = _blocking.length;
    // A family split into `unicode-range` subsets shares one style set in the
    // engine, which would pick a single subset for all text. The subset with
    // the Latin letters takes the family name; the others become fallbacks.
    final groups = <String, List<FontFaceRule>>{};
    for (final face in fresh) {
      final key = '${face.family.toLowerCase()}|${face.italic}|${face.weight}';
      groups.putIfAbsent(key, () => []).add(face);
    }
    for (final group in groups.values) {
      final sorted = [
        ...group.where((face) => face.coversBasicLatin),
        ...group.where((face) => !face.coversBasicLatin),
      ];
      for (var index = 0; index < sorted.length; index++) {
        final face = sorted[index];
        final family = '$prefix${face.family}';
        final isMain = index == 0 || face.coversBasicLatin;
        switch (isMain) {
          case true:
            _begin(face, family, null);
          case false:
            final subset = '$family~${face.italic}${face.weight}~$index';
            _begin(face, subset, face.family);
        }
      }
    }
    // Text already laid out in the fallback is hidden while its font blocks.
    if (_blocking.length != blockedBefore) changed();
    _notify();
  }

  /// Starts [face] at once, as `FontFace.load()` does, whether or not any
  /// style uses it. Completes when the font is loaded or failed.
  Future<FontLoad?> load(FontFaceRule face) async {
    start([face]);
    final load = _loads[keyOf(face)];
    if (load == null) return null;
    final done = Completer<void>();
    void listener() {
      final finished =
          load.status == FontLoadStatus.loaded ||
          load.status == FontLoadStatus.error;
      if (finished && !done.isCompleted) done.complete();
    }

    addListener(listener);
    listener();
    await done.future;
    removeListener(listener);
    return load;
  }

  void _begin(FontFaceRule face, String family, String? fallbackFor) {
    final load = FontLoad(face, keyOf(face))..status = FontLoadStatus.loading;
    // The face takes part in the family's font matching; a subset of a
    // family split by `unicode-range` is a fallback of its main face.
    if (fallbackFor == null) {
      load.matchedAs = resolver.declareFace(
        face.family,
        weight: face.weight,
        weightMax: face.weightMax,
        italic: face.italic,
      );
    }
    _loads[load.key] = load;
    final candidates = _candidates(face);
    final isLoaded = candidates.any(
      (source) => _registered.contains('$family|${source.url}'),
    );
    if (isLoaded) {
      load
        ..status = FontLoadStatus.loaded
        ..isShown = true;
      _announce(face, family, fallbackFor);
      return;
    }
    int? preloadedAt;
    for (final source in candidates) {
      final address = addressOf(source.url);
      final preload = address == null ? null : _preloads[address];
      if (preload == null) continue;
      final started = preload.startedAt;
      if (preloadedAt == null || started < preloadedAt) preloadedAt = started;
    }
    load
      ..startedAt = preloadedAt ?? clock.nowMs
      ..isPreloaded = preloadedAt != null
      ..isCold = face.display == FontDisplay.optional && preloadedAt == null;
    // A page first styled more than 100 ms after its preload, its parsing
    // and scripts having held the event loop, has not drawn: the preloaded
    // optional font has its 100 ms from here, as Chrome uses one that
    // finished before rendering began.
    final held =
        clock.nowMs - load.startedAt >= FontDisplay.shortLimitMs && !_drawn;
    if (face.display == FontDisplay.optional && load.isPreloaded && held) {
      load.startedAt = clock.nowMs;
    }
    if (fallbackFor == null) _holdFor(load);
    unawaited(_fetch(load, family, fallbackFor, candidates, _generation));
  }

  /// Marks the family blocked while the schedule says so and sets the timer
  /// for the next change of period.
  void _holdFor(FontLoad load) {
    _catchUp(load);
    load.cancelTimer?.call();
    load.cancelTimer = null;
    load.dueAt = null;
    if (load.status != FontLoadStatus.loading) return;
    final display = load.face.display;
    final elapsed = clock.nowMs - load.startedAt;
    final period = _periodOf(load, elapsed);
    // Chrome draws the fallback from the first paint for a preloaded font of
    // `fallback` or `optional`: only a font nothing had begun to fetch is
    // waited for with the text undrawn.
    final showsFallbackAtOnce =
        load.isPreloaded &&
        (display == FontDisplay.fallback || display == FontDisplay.optional);
    if (period == FontPeriod.failure) _giveUp(load);
    final hides = period == FontPeriod.block && !showsFallbackAtOnce;
    _setBlocking(load, blocking: hides);
    final next = switch (load.isCold) {
      true => null,
      false => display.nextChangeMs(elapsed),
    };
    if (next == null) return;
    final generation = _generation;
    load.dueAt = load.startedAt + next;
    load.cancelTimer = clock.after(next - elapsed, () {
      if (_disposed || generation != _generation) return;
      _holdFor(load);
      changed();
      _notify();
    });
  }

  /// Restarts the period of a preloaded `optional` [load] whose timer is
  /// overdue by more than [_stallMs] on a page not drawn yet: the event
  /// loop was held, as by a script, and Chrome uses an optional font that
  /// finished before the document began rendering. The font gets its 100 ms
  /// again from when the loop is free; one that came while the loop was
  /// held is drawn. Once the page has drawn, a late font is given up on.
  void _catchUp(FontLoad load) {
    final due = load.dueAt;
    if (due == null || !load.isPreloaded || _drawn) return;
    if (load.face.display != FontDisplay.optional) return;
    if (clock.nowMs - due <= _stallMs) return;
    load.startedAt = clock.nowMs;
    load.dueAt = null;
  }

  /// Text that matches the face of [load] goes to the next family of its
  /// list from now on, once, and only for a main face: a subset that fails
  /// leaves its family as it is.
  void _giveUp(FontLoad load) {
    final id = load.matchedAs;
    if (id == null || load.isGivenUp) return;
    load.isGivenUp = true;
    resolver.giveUpFace(load.face.family, id);
  }

  /// How late a font's timer runs before the page counts as held.
  static const int _stallMs = 50;

  /// The period [load] is in [elapsedMs] after it began: an `optional`
  /// font nothing preloaded has failed already.
  static FontPeriod _periodOf(FontLoad load, int elapsedMs) {
    if (load.isCold) return FontPeriod.failure;
    return load.face.display.periodAt(elapsedMs);
  }

  void _setBlocking(FontLoad load, {required bool blocking}) {
    if (load.isBlocking == blocking) return;
    load.isBlocking = blocking;
    final name = load.face.family.toLowerCase();
    final step = switch (blocking) {
      true => 1,
      false => -1,
    };
    final count = (_blocking[name] ?? 0) + step;
    switch (count > 0) {
      case true:
        _blocking[name] = count;
      case false:
        _blocking.remove(name);
    }
    resolver.setBlocked(name, blocked: count > 0);
  }

  /// True font files first: the engine reads TrueType and OpenType.
  List<FontSource> _candidates(FontFaceRule face) =>
      [...face.sources]..sort((a, b) => _rank(a).compareTo(_rank(b)));

  int _rank(FontSource source) {
    final lower = source.url.toLowerCase().split(RegExp(r'[?#]')).first;
    final isSfnt =
        source.format == 'truetype' ||
        source.format == 'opentype' ||
        lower.endsWith('.ttf') ||
        lower.endsWith('.otf');
    return switch (isSfnt) {
      true => 0,
      false => 1,
    };
  }

  Future<void> _fetch(
    FontLoad load,
    String family,
    String? fallbackFor,
    List<FontSource> candidates,
    int generation,
  ) async {
    bool isStale() => _disposed || generation != _generation;
    for (final source in candidates) {
      final address = addressOf(source.url);
      if (address == null) continue;
      final key = '$family|${source.url}';
      if (_registered.contains(key)) {
        _arrived(load, family, fallbackFor);
        return;
      }
      var bytes = await (_preloads[address]?.bytes ?? fetch(address));
      if (isStale()) return;
      if (bytes == null || bytes.isEmpty) continue;
      // The engine reads TrueType and OpenType; WOFF2 is unpacked first.
      if (isWoff2(bytes)) {
        final unpacked = woff2ToSfnt(bytes);
        if (unpacked == null) continue;
        bytes = unpacked;
      }
      final metricScale = FontSizeAdjust.metricScale(
        bytes,
        load.face.sizeAdjust,
      );
      if (FontSizeAdjust.scaled(bytes, load.face.sizeAdjust)
          case final sized?) {
        bytes = sized;
      }
      try {
        await ui.loadFontFromList(bytes, fontFamily: family);
      } on Exception {
        continue;
      }
      if (isStale()) return;
      resolver.setMetricScale(family, metricScale);
      // `vertical-align: middle` centres boxes on the font's x-height.
      if (FontXHeight.ofSfnt(bytes) case final ems?) {
        resolver.setXHeight(family, ems);
      }
      // Text fields are as wide as that many of the font's average
      // characters.
      if (FontCharWidths.ofSfnt(bytes) case final widths?) {
        resolver.setCharWidths(family, widths);
      }
      _registered.add(key);
      _arrived(load, family, fallbackFor);
      onScratchFreed?.call();
      return;
    }
    load
      ..status = FontLoadStatus.error
      ..cancelTimer?.call();
    _giveUp(load);
    _setBlocking(load, blocking: false);
    changed();
    _notify();
  }

  /// The file is in the engine. It draws the page's text when it came within
  /// its display schedule; otherwise it waits for the next page.
  void _arrived(FontLoad load, String family, String? fallbackFor) {
    _catchUp(load);
    load.cancelTimer?.call();
    load.cancelTimer = null;
    load.dueAt = null;
    final elapsed = clock.nowMs - load.startedAt;
    final period = _periodOf(load, elapsed);
    load.status = FontLoadStatus.loaded;
    if (period != FontPeriod.failure) {
      load.isShown = true;
      _announce(load.face, family, fallbackFor);
    } else {
      _giveUp(load);
    }
    _setBlocking(load, blocking: false);
    changed();
    _notify();
  }

  void _announce(FontFaceRule face, String family, String? fallbackFor) {
    switch (fallbackFor) {
      case final name?:
        resolver.addFallback(name, family);
      case null:
        resolver.alias(face.family, family);
    }
  }
}
