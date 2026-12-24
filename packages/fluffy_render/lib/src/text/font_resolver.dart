import 'dart:ui' as ui;

import 'package:fluffy_render/src/text/font_char_widths.dart';
import 'package:fluffy_render/src/text/font_underline.dart';
import 'package:fluffy_render/src/text/font_x_height.dart';
import 'package:fluffy_render/src/text/system_fonts/system_fonts.dart';
import 'package:fluffy_svg/engine.dart' show platformMonospace;

/// A resolved CSS `font-family` list for Flutter: a primary family and the
/// rest as fallbacks.
final class ResolvedFont {
  const ResolvedFont(
    this.family,
    this.fallbacks, {
    this.blocked = false,
    this.isWebFont = false,
    this.lacksBold = false,
    this.lacksItalic = false,
    this.heaviestFace = 0,
    String? metricsFamily,
  }) : _metricsFamily = metricsFamily;

  final String? family;
  final List<String> fallbacks;

  final String? _metricsFamily;

  /// The family whose ascent and descent the text's boxes take, Chrome's
  /// primary font: [family], unless that is a subset of a page font whose
  /// Latin face did not load, which Chrome passes over for the next family
  /// of the list.
  String? get metricsFamily => _metricsFamily ?? family;

  /// Whether the first family of the list that is in use is a web font still
  /// in its block period: the text takes the fallback's room but is not
  /// drawn.
  final bool blocked;

  /// Whether the first family of the list that is in use is one the page
  /// defines with `@font-face`: Chrome applies `font-variation-settings` to
  /// such a font alone, not to a font of the system.
  final bool isWebFont;

  /// Whether that web font defines no bold face (of weight 600 or more),
  /// or no italic one, which the text engine would make up.
  final bool lacksBold;
  final bool lacksItalic;

  /// The weight of the heaviest face of that family, a web font's or the
  /// system's, or 0 when it is not known.
  final double heaviestFace;
}

/// Maps CSS font-family lists to Flutter font families. The host decides what
/// `monospace` and `sans-serif` mean, so the preview can use the editor font.
final class FontResolver {
  FontResolver({
    String? monospace,
    this.sansSerif,
    this.systemUi,
    this.serif = 'serif',
    this.fallbacks = const [],
    Map<String, String> aliases = const {},
    this.installed,
  }) : monospace = monospace ?? platformMonospace,
       aliases = Map.of(aliases);

  /// Family used for the `monospace` generic: unless the host names one, the
  /// one the platform has for it, such as Menlo on macOS.
  final String monospace;

  /// Family for `sans-serif` and `system-ui`; `null` is the platform default.
  final String? sansSerif;

  /// Family for `system-ui` and the platform UI names; `null` uses
  /// [sansSerif].
  final String? systemUi;
  final String serif;

  /// Extra fallbacks appended to every list, such as an emoji font.
  final List<String> fallbacks;

  /// Family names that stand for another family, by lower-case name, such as
  /// `arial` for a metric-compatible font the host has.
  final Map<String, String> aliases;

  /// Makes the lower-case family [name] stand for [family], for fonts a page
  /// defines with `@font-face`.
  void alias(String name, String family) {
    aliases[name.toLowerCase()] = family;
    _webFonts.add(name.toLowerCase());
    version++;
    _cache.clear();
  }

  final Set<String> _blocked = {};

  /// The lower-case names of the families pages define, of [aliases].
  final Set<String> _webFonts = {};

  /// Marks the web font family [name] as in its block period, or out of it
  /// with [blocked] off: text set in it is not drawn meanwhile.
  void setBlocked(String name, {required bool blocked}) {
    final lower = name.toLowerCase();
    final changed = switch (blocked) {
      true => _blocked.add(lower),
      false => _blocked.remove(lower),
    };
    if (changed) _changed();
  }

  /// Whether any web font is in its block period.
  bool get hasBlocked => _blocked.isNotEmpty;

  /// The `@font-face` rules of each web font family, by lower-case name:
  /// the weight and style of each, and whether it was given up on.
  final Map<String, List<DeclaredFace>> _faces = {};

  /// Whether some face of a web font family was given up on.
  bool get hasFacesGivenUp => _givenUp > 0;
  var _givenUp = 0;

  /// Notes a face of the web font family [name], of [weight] and [italic],
  /// that the page began to load, and returns what [giveUpFace] takes to
  /// give up on that face and no other.
  int declareFace(
    String name, {
    required double weight,
    required bool italic,
    double? weightMax,
  }) {
    final faces = _faces.putIfAbsent(name.toLowerCase(), () => []);
    faces.add((
      weight: weight,
      weightMax: weightMax ?? weight,
      italic: italic,
      givenUp: false,
    ));
    return faces.length - 1;
  }

  /// Notes that the face [declareFace] gave [id] for, of the family
  /// [name], failed or was given up on: text that matches it goes to the
  /// next family of its list, as in Chrome, not to another face of the
  /// family. A face given up on already stays as it is.
  void giveUpFace(String name, int id) {
    final faces = _faces[name.toLowerCase()];
    if (faces == null || id < 0 || id >= faces.length) return;
    final face = faces[id];
    if (face.givenUp) return;
    faces[id] = (
      weight: face.weight,
      weightMax: face.weightMax,
      italic: face.italic,
      givenUp: true,
    );
    _givenUp++;
    _changed();
  }

  /// Forgets the faces of the page before.
  void forgetFaces() {
    _faces.clear();
    if (_givenUp == 0) return;
    _givenUp = 0;
    _changed();
  }

  /// [cssList] without the web font families whose face for [weight] and
  /// [italic], as CSS matches it among their `@font-face` rules, was given
  /// up on.
  String? withoutGivenUp(String? cssList, double weight, bool italic) {
    if (cssList == null || _givenUp == 0) return cssList;
    final names = cssList.split(',');
    final kept = [
      for (final raw in names)
        if (!_matchesGivenUp(raw, weight, italic)) raw,
    ];
    if (kept.length == names.length) return cssList;
    return kept.join(',');
  }

  bool _matchesGivenUp(String raw, double weight, bool italic) {
    final name = raw.trim().replaceAll('"', '').replaceAll("'", '');
    final faces = _faces[name.toLowerCase()];
    if (faces == null || faces.isEmpty) return false;
    return FaceMatch.givenUp(faces, weight, italic);
  }

  /// Raised whenever a family list may resolve differently than before, so
  /// what was worked out from fonts can be told stale.
  int version = 0;

  final Map<String, List<String>> _extras = {};

  final Map<String, double> _xHeights = {};

  final Map<String, double> _metricScales = {};

  /// Records that the vertical metrics the text engine reads from the font
  /// loaded as [family] are to be taken [scale] times, as for a face its
  /// `size-adjust` was written into (see FontSizeAdjust.metricScale).
  void setMetricScale(String family, double scale) {
    if (scale == 1) {
      _metricScales.remove(family);
      return;
    }
    _metricScales[family] = scale;
  }

  /// The factor the vertical metrics of [family] are taken at, 1 for most.
  double metricScaleOf(String? family) => switch (family) {
    null => 1,
    final name => _metricScales[name] ?? 1,
  };

  /// Records the x-height of the font loaded as [family], in ems, as read
  /// from its bytes.
  void setXHeight(String family, double ems) {
    _xHeights[FontXHeight.keyOf(family)] = ems;
  }

  /// The x-height of [family] in ems: as recorded for it, as known for a
  /// common font, or [FontXHeight.fallback].
  double xHeightOf(String family) {
    final key = FontXHeight.keyOf(family);
    return _xHeights[key] ??
        platform?.loader.xHeightOf(family) ??
        FontXHeight.known[key] ??
        FontXHeight.fallback;
  }

  /// The underline thickness of [family] in ems, as read from the loaded
  /// face or known for a common font, or `null`.
  double? underlineOf(String family) =>
      platform?.loader.underlineOf(family) ??
      FontUnderline.known[FontXHeight.keyOf(family)];

  final Map<String, CharWidths> _charWidths = {};

  /// Records the average and widest character of the font loaded as
  /// [family], in ems, as read from its bytes.
  void setCharWidths(String family, CharWidths widths) {
    _charWidths[FontCharWidths.keyOf(family)] = widths;
  }

  /// The average and widest character of [family] in ems: as recorded for
  /// it, as known for a common font, or [FontCharWidths.fallback].
  CharWidths charWidthsOf(String family) {
    final key = FontCharWidths.keyOf(family);
    return _charWidths[key] ??
        platform?.loader.charWidthsOf(family) ??
        FontCharWidths.known[key] ??
        FontCharWidths.fallback;
  }

  /// Adds [family] as a fallback right after the family [name] stands for, so
  /// a page font split into `unicode-range` subsets covers every script.
  void addFallback(String name, String family) {
    final list = _extras.putIfAbsent(name.toLowerCase(), () => []);
    if (!list.contains(family)) list.add(family);
    version++;
    _cache.clear();
  }

  /// Lower-case names of the families the host really has. When set, a name
  /// that is neither installed nor aliased is skipped, so the next family in
  /// the CSS list is used, as a browser does, instead of the engine's
  /// last-resort font. `null` trusts every name.
  final Set<String>? installed;

  final Map<String, ResolvedFont> _cache = {};

  /// Resolves a raw family list like `"Helvetica Neue", Arial, sans-serif`
  /// for text in [lang], the document's language when `null`.
  ResolvedFont resolve(String? cssList, {String? lang}) {
    final list = cssList ?? '';
    final language = _languageOf(lang);
    final key = _keyOf(list, lang);
    if (_cache[key] case final known?) return known;
    return _cache[key] = _build(list, language);
  }

  /// The first family [resolve] gives [cssList], found without loading
  /// the families after it, which text in the list may never draw with: a
  /// measure of the first font alone, as the `0` that `ch` stands for, is
  /// taken in its [ResolvedFont.metricsFamily]. Its fallbacks are empty.
  ResolvedFont primary(String? cssList, {String? lang}) {
    if (_cache[_keyOf(cssList ?? '', lang)] case final known?) return known;
    return _build(cssList ?? '', _languageOf(lang), firstOnly: true);
  }

  static String _keyOf(String cssList, String? lang) => switch (lang) {
    null => cssList,
    final language => '$language\u0000$cssList',
  };

  /// [lang], or the document's language when `null`; a language seen for
  /// the first time starts the platform learning what its text needs.
  String _languageOf(String? lang) {
    if (lang == null) return this.lang;
    if (_prepared.add(lang)) _choices?.fonts.catalog.prepare(lang);
    return lang;
  }

  final Set<String> _prepared = {};

  /// The locale text in [lang] is shaped in, the document's when `null`.
  ui.Locale? localeFor(String? lang) => switch (lang) {
    null => _locale,
    final language => _locales[language] ??= _localeOf(language),
  };

  final Map<String, ui.Locale?> _locales = {};

  ResolvedFont _build(String cssList, String lang, {bool firstOnly = false}) {
    final names = <String>[];
    var blocked = false;
    var decided = false;
    var isWebFont = false;
    String? webFont;
    // The first family a name of the list maps to, past the subsets added
    // after a name whose own face did not load.
    String? firstOwn;
    for (final raw in cssList.split(',')) {
      final hasFirst = decided && names.any((name) => name.isNotEmpty);
      if (firstOnly && hasFirst) break;
      final name = raw.trim().replaceAll('"', '').replaceAll("'", '');
      if (name.isEmpty) continue;
      // The families after the first that loads are loaded as characters of
      // a text need them (see [prepareText]).
      final mapped = _map(
        name,
        lang,
        lazily: names.any((name) => name.isNotEmpty),
      );
      names.add(mapped);
      if (mapped.isNotEmpty) firstOwn ??= mapped;
      final lower = name.toLowerCase();
      if (!decided) {
        final isWaiting =
            _blocked.contains(lower) && !aliases.containsKey(lower);
        blocked = isWaiting;
        decided = isWaiting || mapped.isNotEmpty;
        isWebFont = decided && _webFonts.contains(lower);
        if (isWebFont) webFont = lower;
      }
      if (_extras[lower] case final extras?) names.addAll(extras);
    }
    final real = [
      for (final name in names)
        if (name.isNotEmpty) name,
    ];
    final ownFirst = real.isEmpty || real.first == firstOwn;
    final metricsFamily = switch (ownFirst) {
      true => null,
      false => firstOwn ?? _standard(lang),
    };
    if (firstOnly) {
      return ResolvedFont(
        switch (real.isEmpty) {
          true => _standard(lang),
          false => metricsFamily ?? real.first,
        },
        const [],
        blocked: blocked,
        isWebFont: isWebFont,
      );
    }
    final faces = _faces[webFont] ?? const <DeclaredFace>[];
    final lacksBold =
        faces.isNotEmpty && !faces.any((face) => face.weightMax >= 600);
    final lacksItalic = faces.isNotEmpty && !faces.any((face) => face.italic);
    var heaviestFace = 0.0;
    for (final face in faces) {
      if (face.weightMax > heaviestFace) heaviestFace = face.weightMax;
    }
    if (faces.isEmpty && real.isNotEmpty) {
      heaviestFace = _choices?.heaviestWeightOf(real.first) ?? 0;
    }
    final platformFallbacks = _platformFallbacks(lang);
    if (real.isEmpty) {
      return ResolvedFont(_standard(lang), [
        ...fallbacks,
        ...platformFallbacks,
      ], blocked: blocked);
    }
    return ResolvedFont(
      real.first,
      [...real.skip(1), ...fallbacks, ...platformFallbacks],
      blocked: blocked,
      isWebFont: isWebFont,
      lacksBold: lacksBold,
      lacksItalic: lacksItalic,
      heaviestFace: heaviestFace,
      metricsFamily: metricsFamily,
    );
  }

  /// The family of a list none of whose names the system has: the
  /// browser's standard font.
  String _standard(String lang) {
    final choices = _choices;
    if (choices == null) return _map('serif', lang);
    final family = choices.fonts.catalog.genericFamily('standard', lang);
    if (family == null) return _map('serif', lang);
    return choices.use(family);
  }

  PlatformFontChoices? _choices;

  /// The fonts of the system pages are drawn with, once given.
  PlatformFonts? get platform => _choices?.fonts;

  /// Called when the fonts of a family list may have changed because the
  /// platform answered something late, so the page is laid out again.
  void Function()? onChange;

  /// Resolves names, generic families and characters no font of a text has
  /// as Chrome does with the fonts of [fonts]: from here on, family names
  /// are the families of the system's font files, loaded when first used.
  void usePlatformFonts(PlatformFonts fonts) {
    if (identical(platform, fonts)) return;
    platform?.catalog.removeListener(_platformChanged);
    _choices = PlatformFontChoices(fonts);
    fonts.catalog
      ..addListener(_platformChanged)
      ..prepare(lang);
    _prepared.forEach(fonts.catalog.prepare);
    _changed();
  }

  /// Stops listening to the platform's late answers.
  void dispose() {
    platform?.catalog.removeListener(_platformChanged);
  }

  void _platformChanged() {
    _choices?.clear();
    _changed();
    onChange?.call();
  }

  void _changed() {
    version++;
    _cache.clear();
  }

  /// The language of the document, which picks the fonts generic families
  /// and characters no font of a text has fall back to; the browser's own
  /// when the document names none.
  String get lang => _lang ?? _platformLang;
  String? _lang;

  String get _platformLang => switch (platform?.catalog) {
    final FontconfigCatalog fontconfig => fontconfig.defaultLang,
    _ => 'en-us',
  };

  /// The language the document names, if any.
  String? get documentLang => _lang;

  /// The locale text is shaped in, the language the document names: a font
  /// that writes a language its own way, as the Korean forms of the Noto
  /// CJK fonts with their wider space, is shaped so, as Chrome shapes it.
  ui.Locale? get documentLocale => _locale;
  ui.Locale? _locale;

  static ui.Locale? _localeOf(String? tag) {
    if (tag == null) return null;
    final parts = tag.split('-');
    final language = parts.first;
    if (language.length < 2 || language.length > 3) return null;
    String? script;
    String? country;
    for (final part in parts.skip(1)) {
      switch (part.length) {
        case 4 when script == null && country == null:
          script = '${part[0].toUpperCase()}${part.substring(1)}';
        case 2 || 3 when country == null:
          country = part.toUpperCase();
      }
    }
    return ui.Locale.fromSubtags(
      languageCode: language,
      scriptCode: script,
      countryCode: country,
    );
  }

  set documentLang(String? value) {
    final normalized = switch (value?.trim().toLowerCase()) {
      null || '' => null,
      final tag => tag.replaceAll('_', '-'),
    };
    if (normalized == _lang) return;
    _lang = normalized;
    _locale = _localeOf(normalized);
    final choices = _choices;
    if (choices == null) return;
    choices.fonts.catalog.prepare(lang);
    choices.forgetCharacters();
    _changed();
  }

  List<String> _platformFallbacks(String lang) =>
      _choices?.fallbacksFor(lang) ?? const [];

  /// Loads the faces that draw the characters of [text] in [lang] none of
  /// the fonts of [cssList] has, as Chrome falls back for them, so
  /// paragraphs built after it draw them as Chrome does. Cheap for text
  /// that needs none.
  void prepareText(String text, String? cssList, {String? lang}) {
    final choices = _choices;
    if (choices == null) return;
    final font = resolve(cssList, lang: lang);
    final language = _languageOf(lang);
    final added = choices.prepare(
      text,
      key: cssList ?? '',
      ownFamilies: _namedOf(font, language),
      lang: language,
      list: font,
    );
    if (!added) return;
    // A face added for characters never draws one already laid out: each
    // character keeps the first face of the order that has it. So what was
    // measured stands, and only the font lists of text styles go stale.
    fallbackVersion++;
    _cache.clear();
  }

  /// Raised when characters fell back to a face no text used before, which
  /// the font lists of text styles made from now on name.
  int fallbackVersion = 0;

  /// The engine names of the families [cssList] resolves to, without the
  /// faces characters fell back to.
  Iterable<String> _namedFamilies(String? cssList, String? lang) sync* {
    final font = resolve(cssList, lang: lang);
    if (font.family case final family?) yield family;
    final named =
        font.fallbacks.length - _platformFallbacks(_languageOf(lang)).length;
    yield* font.fallbacks.take(named);
  }

  /// The engine names of the families [font] names, its first first.
  final Expando<List<String>> _named = Expando();

  List<String> _namedOf(ResolvedFont font, String lang) => _named[font] ??= [
    ?font.family,
    ...font.fallbacks.take(
      font.fallbacks.length - _platformFallbacks(lang).length,
    ),
  ];

  /// What [cssList] resolves to for emoji: the families it names, then the
  /// faces emoji fell back to ahead of the other fallbacks, as Chrome looks
  /// for an emoji in the color emoji font before the fonts of other text.
  /// `null` when no emoji fell back.
  ResolvedFont? resolveEmoji(String? cssList, {String? lang}) {
    final choices = _choices;
    if (choices == null) return null;
    final platformFallbacks = _platformFallbacks(_languageOf(lang));
    final reordered = choices.emojiFirst(platformFallbacks);
    if (reordered == null) return null;
    final font = resolve(cssList, lang: lang);
    final named = (font.fallbacks.length - platformFallbacks.length).clamp(
      0,
      font.fallbacks.length,
    );
    return ResolvedFont(font.family, [
      ...font.fallbacks.take(named),
      ...reordered,
    ], blocked: font.blocked);
  }

  /// The engine name of the color emoji face, which draws the emoji form a
  /// variation selector asks for ahead of the page's fonts, or `null` while
  /// no text asked for one.
  String? get emojiFormFamily => _choices?.emojiFormFamily;

  /// The stretches of [text], in the fonts of [cssList], that Chrome draws
  /// with another face than the font list of [resolve] gives them, each
  /// with that face's engine name (see [PlatformFontChoices.hintedFaces]).
  List<(int, int, String)> hintedFaces(
    String text,
    String? cssList, {
    String? lang,
  }) {
    final choices = _choices;
    if (choices == null) return const [];
    final (stretches, added) = choices.hintedFaces(
      text,
      ownFamilies: _namedFamilies(cssList, lang),
      lang: _languageOf(lang),
    );
    if (added) {
      fallbackVersion++;
      _cache.clear();
    }
    return stretches;
  }

  /// What [cssList] resolves to for characters Chrome draws with the face
  /// [face]: the families it names, then [face] ahead of the other faces
  /// characters fell back to.
  ResolvedFont resolveFaced(String? cssList, String face, {String? lang}) {
    final font = resolve(cssList, lang: lang);
    final platformFallbacks = _platformFallbacks(_languageOf(lang));
    final named = (font.fallbacks.length - platformFallbacks.length).clamp(
      0,
      font.fallbacks.length,
    );
    return ResolvedFont(font.family, [
      ...font.fallbacks.take(named),
      face,
      for (final family in platformFallbacks)
        if (family != face) family,
    ], blocked: font.blocked);
  }

  String _map(String name, String lang, {bool lazily = false}) {
    if (_choices case final choices?) {
      return _mapPlatform(choices, name, lang, lazily: lazily);
    }
    final lower = name.toLowerCase();
    final mapped = _generic(name);
    // Platform UI font names exist only where the host says they do.
    if (lower == '-apple-system' || lower == 'blinkmacsystemfont') {
      final available = installed;
      if (available != null && !available.contains(lower)) return '';
      return mapped;
    }
    if (_genericNames.contains(lower)) return mapped;
    if (aliases.isEmpty && installed == null) {
      // Told only the generic families, Arial is the sans-serif one, as it
      // is on Windows and as fontconfig gives it the sans-serif font that
      // takes its widths: the font form controls take in Chrome.
      if (lower == 'arial') return _generic('sans-serif');
      return mapped;
    }
    if (aliases[lower] case final alias?) return alias;
    final available = installed;
    if (available == null || available.contains(lower)) return mapped;
    return '';
  }

  String _mapPlatform(
    PlatformFontChoices choices,
    String name,
    String lang, {
    required bool lazily,
  }) {
    final catalog = choices.fonts.catalog;
    final lower = name.toLowerCase();
    String use(String family) => switch (lazily) {
      true => choices.useLazily(family),
      false => choices.use(family),
    };
    if (_cssGenerics.contains(lower)) {
      return switch (catalog.genericFamily(lower, lang)) {
        null => '',
        final family => use(family),
      };
    }
    if (aliases[lower] case final alias?) return alias;
    final family =
        catalog.familyFor(name) ??
        switch (FontNameRules.alternateOf(lower)) {
          null => null,
          final alternate => catalog.familyFor(alternate),
        };
    if (family == null) return '';
    return use(family);
  }

  /// The generic family keywords of CSS the platform resolves itself.
  static const _cssGenerics = {
    'serif',
    'sans-serif',
    'monospace',
    'cursive',
    'fantasy',
    'system-ui',
    'emoji',
  };

  static const _genericNames = {
    'monospace',
    'ui-monospace',
    'serif',
    'ui-serif',
    'sans-serif',
    'system-ui',
    'ui-sans-serif',
    '-apple-system',
    'blinkmacsystemfont',
  };

  String _generic(String name) => switch (name.toLowerCase()) {
    'monospace' || 'ui-monospace' => monospace,
    'serif' || 'ui-serif' => serif,
    'sans-serif' => sansSerif ?? '',
    'system-ui' ||
    'ui-sans-serif' ||
    '-apple-system' ||
    'blinkmacsystemfont' => systemUi ?? sansSerif ?? '',
    _ => name,
  };
}

/// The weights and style of an `@font-face` rule, and whether its font was
/// given up on.
typedef DeclaredFace = ({
  double weight,
  double weightMax,
  bool italic,
  bool givenUp,
});

/// CSS font matching among the `@font-face` rules of one family, loaded or
/// not.
abstract final class FaceMatch {
  /// Whether every face that CSS matches for [weight] and [italic] among
  /// [faces] was given up on: the faces of the style asked for (else the
  /// others) whose weights take it in, else those nearest it: the heavier
  /// first over 500, the lighter first under 400, and between them the
  /// weights up to 500, then the lighter, then the heavier. Faces alike are
  /// tried in turn, as Chrome tries them, so one that loaded keeps them.
  static bool givenUp(List<DeclaredFace> faces, double weight, bool italic) {
    final styled = [
      for (final face in faces)
        if (face.italic == italic) face,
    ];
    final pool = switch (styled.isEmpty) {
      true => faces,
      false => styled,
    };
    if (pool.isEmpty) return false;
    bool all(Iterable<DeclaredFace> chosen) =>
        chosen.isNotEmpty && chosen.every((face) => face.givenUp);
    final taking = [
      for (final face in pool)
        if (face.weight <= weight && weight <= face.weightMax) face,
    ];
    if (taking.isNotEmpty) return all(taking);
    // The nearest weight below or above, and the faces that reach it.
    double? lighter;
    double? heavier;
    double? heavierUpTo500;
    for (final face in pool) {
      if (face.weightMax < weight) {
        final top = face.weightMax;
        if (lighter == null || top > lighter) lighter = top;
      }
      if (face.weight > weight) {
        final bottom = face.weight;
        if (heavier == null || bottom < heavier) heavier = bottom;
        if (bottom <= 500 &&
            (heavierUpTo500 == null || bottom < heavierUpTo500)) {
          heavierUpTo500 = bottom;
        }
      }
    }
    final List<double?> order = switch ((weight < 400, weight > 500)) {
      (true, _) => [lighter, heavier],
      (_, true) => [heavier, lighter],
      _ => [heavierUpTo500, lighter, heavier],
    };
    for (final at in order) {
      if (at == null) continue;
      return all([
        for (final face in pool)
          if (face.weight <= at && at <= face.weightMax) face,
      ]);
    }
    return false;
  }
}
