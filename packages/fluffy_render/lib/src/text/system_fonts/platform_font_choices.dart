import 'dart:typed_data';

import 'package:fluffy_render/src/text/system_fonts/emoji_presentation.dart';
import 'package:fluffy_render/src/text/system_fonts/fontconfig_catalog.dart';
import 'package:fluffy_render/src/text/system_fonts/hinted_fallback.dart';
import 'package:fluffy_render/src/text/system_fonts/platform_fonts.dart';
import 'package:fluffy_render/src/text/system_fonts/seen_characters.dart';
import 'package:fluffy_render/src/text/system_fonts/system_font_face.dart';

/// What one page took from the system's fonts: the families its names and
/// generic families resolved to, and the faces its characters fell back to
/// in each language, each loaded the first time it was needed.
final class PlatformFontChoices {
  PlatformFontChoices(this.fonts);

  final PlatformFonts fonts;

  final Map<String, String> _used = {};

  /// The upright faces loaded for each family a name resolved to, by engine
  /// name: what tells whether a text's own fonts draw a character.
  final Map<String, List<SystemFontFace>> _usedFaces = {};

  final Map<String, List<SystemFontFace>> _fallbackFaces = {};
  final Map<String, SeenCharacters> _seen = {};

  /// The engine names of the faces emoji fell back to.
  final Set<String> _emojiFamilies = {};

  /// The engine name of the color emoji face, once a variation selector
  /// asked for the emoji form of a character (see [hintedFaces]).
  String? get emojiFormFamily => _emojiForm;
  String? _emojiForm;

  /// Forgets every choice, for when the platform's answers changed; the
  /// faces stay loaded.
  void clear() {
    _lastSeen = null;
    _used.clear();
    _usedFaces.clear();
    _fallbackFaces.clear();
    _seen.clear();
    _emojiFamilies.clear();
    _emojiForm = null;
    _familyFaces.clear();
    _familyLoaded.clear();
  }

  /// Forgets which characters were looked at, for when the language
  /// changed.
  void forgetCharacters() {
    _lastSeen = null;
    _seen.clear();
  }

  /// The engine name of the system [family], its faces loaded, or the empty
  /// name when none of them loads.
  String use(String family) {
    if (!fonts.catalog.loadsFiles) return family;
    final engineName = useLazily(family);
    if (engineName.isEmpty || _loadFamily(engineName)) return engineName;
    return '';
  }

  /// The engine name of the system [family], or the empty name when the
  /// system has none of its faces, without loading them: a family a font
  /// list names after its first is loaded by [prepare] when a character of
  /// a text needs it, as Chrome opens a font of the list only for a
  /// character the fonts before it lack. The text engine keeps every font
  /// it is given, 10.5 MB for the color emoji font that ends many system
  /// font lists.
  String useLazily(String family) {
    if (!fonts.catalog.loadsFiles) return family;
    if (_used[family] case final known?) return known;
    final faces = fonts.catalog.facesOf(family);
    if (faces.isEmpty) return _used[family] = '';
    final engineName = fonts.loader.namedFamilyOf(
      family,
      styled: faces.any((face) => face.bold || face.italic),
    );
    _familyFaces[engineName] = faces;
    _usedFaces[engineName] ??= [
      for (final face in faces)
        if (!face.bold && !face.italic) face,
    ];
    return _used[family] = engineName;
  }

  /// Every face of each family a name resolved to, by engine name.
  final Map<String, List<SystemFontFace>> _familyFaces = {};

  /// The weight of the heaviest face of the family [engineName] resolved
  /// to, or 0 when no name resolved to it.
  double heaviestWeightOf(String engineName) {
    var heaviest = 0.0;
    for (final face in _familyFaces[engineName] ?? const <SystemFontFace>[]) {
      if (face.weight > heaviest) heaviest = face.weight;
    }
    return heaviest;
  }

  /// Whether each family [_loadFamily] was asked for loaded, by engine name.
  final Map<String, bool> _familyLoaded = {};

  /// Loads the faces of the family [engineName]; whether any loaded.
  bool _loadFamily(String engineName) {
    if (_familyLoaded[engineName] case final known?) return known;
    var loaded = false;
    final upright = <SystemFontFace>[];
    for (final face in _familyFaces[engineName] ?? const <SystemFontFace>[]) {
      // A family a page names, or a generic family stands for, draws its
      // bold in its own bold face, a CJK collection's too, as Chrome draws
      // it: Noto Sans CJK Bold sets digits wider than the regular face.
      if (!fonts.loader.load(face, family: engineName)) continue;
      loaded = true;
      if (!face.bold && !face.italic) upright.add(face);
    }
    _usedFaces[engineName] = upright;
    return _familyLoaded[engineName] = loaded;
  }

  final Expando<_NamedLoads> _namedLoads = Expando();

  /// Loads each family of [families], the engine names a font list resolved
  /// to with its first family loaded, that may draw a character of [text]:
  /// a family that has it, unless every face of a family before it has it.
  /// A family of a page's own fonts, whose characters are not known, never
  /// stands in the way of the families after it. [list] stands for the
  /// resolved list, which is looked at again once it changes.
  void _loadNamed(String text, List<String> families, Object list) {
    if (families.length < 2) return;
    final loads = _namedLoads[list] ??= _NamedLoads(
      _plainGaps(_familyFaces[families.first]),
    );
    if (loads.done) return;
    final gaps = loads.plainGaps;
    for (var index = 0; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (unit < _plainEnd && gaps[unit] == 0) continue;
      var codePoint = unit;
      if (unit & 0xFC00 == 0xD800 && index + 1 < text.length) {
        final low = text.codeUnitAt(index + 1);
        if (low & 0xFC00 == 0xDC00) {
          codePoint = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
          index++;
        }
      }
      if (!loads.seen.add(codePoint, emoji: false)) continue;
      for (final family in families) {
        final faces = _familyFaces[family];
        if (faces == null) continue;
        var having = 0;
        for (final face in faces) {
          if (face.coverage.contains(codePoint)) having++;
        }
        if (having > 0) _loadFamily(family);
        if (having == faces.length) break;
      }
    }
    loads.done = families.every(
      (family) =>
          !_familyFaces.containsKey(family) ||
          _familyLoaded.containsKey(family),
    );
  }

  /// A mark for each plain character the faces of the first family of a
  /// list, [faces], may not all draw; every one when they are not known.
  static Uint8List _plainGaps(List<SystemFontFace>? faces) {
    final gaps = Uint8List(_plainEnd);
    for (var unit = 0x20; unit < _plainEnd; unit++) {
      final drawn =
          faces != null && faces.every((face) => face.coverage.contains(unit));
      if (!drawn) gaps[unit] = 1;
    }
    return gaps;
  }

  /// The engine names of the faces characters of text in [lang] fell back
  /// to, in the order of the language.
  List<String> fallbacksFor(String lang) {
    final faces = _fallbackFaces[lang];
    if (faces == null || faces.isEmpty) return const [];
    return [for (final face in faces) _nameOf(face)];
  }

  String? _lastKey;
  String? _lastLang;
  SeenCharacters? _lastSeen;

  /// What was seen of text in the font list [key] in [lang]; the last asked
  /// is kept at hand, as runs of text in one style come one after another.
  SeenCharacters _seenFor(String key, String lang) {
    final last = _lastSeen;
    if (last != null && identical(key, _lastKey) && lang == _lastLang) {
      return last;
    }
    _lastKey = key;
    _lastLang = lang;
    return _lastSeen = _seen.putIfAbsent('$key|$lang', SeenCharacters.new);
  }

  /// Code units below this are Latin letters nearly every text font draws.
  static const int _plainEnd = 0x0300;

  /// Loads the families of [ownFamilies], the engine names of the families
  /// its font list names, that may draw a character of [text], and the
  /// faces that draw the characters of [text] in [lang] none of them has;
  /// [key] names the list and [list] stands for the list it resolved to.
  /// Whether a face was added, which changes the fallbacks of [lang].
  bool prepare(
    String text, {
    required String key,
    required List<String> ownFamilies,
    required String lang,
    required Object list,
  }) {
    if (!fonts.catalog.loadsFiles) return false;
    _loadNamed(text, ownFamilies, list);
    final seen = _seenFor(key, lang);
    var index = 0;
    while (index < text.length && text.codeUnitAt(index) < _plainEnd) {
      index++;
    }
    List<SystemFontFace>? own;
    List<SystemFontFace> ownFaces() =>
        own ??= [for (final family in ownFamilies) ...?_usedFaces[family]];
    final plainCovered = seen.plainCovered ??= _drawsPlain(ownFaces());
    if (plainCovered && index == text.length) return false;
    if (!plainCovered) index = 0;
    var added = false;
    for (; index < text.length; index++) {
      final unit = text.codeUnitAt(index);
      if (plainCovered && unit < _plainEnd) continue;
      var codePoint = unit;
      if (unit & 0xFC00 == 0xD800 && index + 1 < text.length) {
        final low = text.codeUnitAt(index + 1);
        if (low & 0xFC00 == 0xDC00) {
          codePoint = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
          index++;
        }
      }
      final selected =
          index + 1 < text.length &&
          text.codeUnitAt(index + 1) == EmojiPresentation.selector;
      final emoji = EmojiPresentation.of(codePoint) || selected;
      if (!seen.add(codePoint, emoji: emoji)) continue;
      // A character the page's fonts have still goes to the color emoji
      // font when a variation selector asks for its emoji form.
      final covered = _covers(ownFaces(), codePoint);
      if (covered && !selected) continue;
      final face = switch ((emoji, covered)) {
        (_, true) => _emojiFormOf(codePoint, lang),
        (true, false) => fonts.catalog.fallbackFor(
          codePoint,
          FontconfigCatalog.emojiLang,
        ),
        (false, false) => fonts.catalog.fallbackFor(codePoint, lang),
      };
      if (face == null) continue;
      if (_addFallback(face, lang)) added = true;
      if (emoji) _emojiFamilies.add(_nameOf(face));
    }
    return added;
  }

  /// The stretches of [text] in [lang] that Chrome draws with another face
  /// than the text engine takes from the fallbacks of [lang]: what none of
  /// [ownFamilies] has, each with the engine name of Chrome's face, which is
  /// loaded. Chrome picks a face for what its fonts lack in a run of one
  /// script by a hint character (see [HintedFallback]), where the text
  /// engine takes each character's first face of the order that has it.
  /// Whether a face was added comes with them.
  ///
  /// A character a variation selector asks the emoji form of is drawn, with
  /// the rest of its sequence, in the color emoji font, ahead of the page's
  /// own fonts, as Chrome draws ☀️ in Noto Color Emoji where the page's font
  /// has a black and white ☀.
  (List<(int, int, String)>, bool) hintedFaces(
    String text, {
    required Iterable<String> ownFamilies,
    required String lang,
  }) {
    final looks = fonts.catalog.loadsFiles && _mayFallBack(text);
    if (!looks) return (const [], false);
    final (stretches, added) = _textFaces(
      text,
      ownFamilies: ownFamilies,
      lang: lang,
    );
    final forms = _emojiForms(text, lang);
    if (forms.isEmpty) return (stretches, added);
    var loaded = added;
    final faced = <(int, int, String)>[];
    for (final (start, end, face) in forms) {
      if (_addFallback(face, lang)) loaded = true;
      final known = _fallbackFaces[lang] ?? const <SystemFontFace>[];
      if (!known.any((each) => each.engineFamily == face.engineFamily)) {
        continue;
      }
      _emojiFamilies.add(_nameOf(face));
      _emojiForm = _nameOf(face);
      faced.add((start, end, _nameOf(face)));
    }
    for (final stretch in stretches) {
      faced.addAll(_outside(stretch, forms));
    }
    faced.sort((a, b) => a.$1.compareTo(b.$1));
    return (faced, loaded);
  }

  /// The stretches of [text] a variation selector asks the emoji form of,
  /// each with the color emoji face that draws its first character; a
  /// character that face lacks keeps its text form.
  List<(int, int, SystemFontFace)> _emojiForms(String text, String lang) {
    final runs = EmojiPresentation.runsIn(text);
    if (runs == null) return const [];
    final forms = <(int, int, SystemFontFace)>[];
    for (final (start, end) in runs) {
      if (!_selects(text, start, end)) continue;
      final face = _emojiFormOf(_codePointAt(text, start), lang);
      if (face == null) continue;
      forms.add((start, end, face));
    }
    return forms;
  }

  static bool _selects(String text, int start, int end) {
    for (var index = start; index < end; index++) {
      if (text.codeUnitAt(index) == EmojiPresentation.selector) return true;
    }
    return false;
  }

  /// The color emoji face that draws [codePoint], or `null` when the emoji
  /// font lacks it.
  SystemFontFace? _emojiFormOf(int codePoint, String lang) {
    final face = fonts.catalog.firstFaceFor(
      codePoint,
      FontconfigCatalog.emojiLang,
    );
    if (face == null) return null;
    if (face.family != fonts.catalog.genericFamily('emoji', lang)) {
      return null;
    }
    return face;
  }

  /// The parts of [stretch] outside every one of [runs], which are in order.
  static Iterable<(int, int, String)> _outside(
    (int, int, String) stretch,
    List<(int, int, SystemFontFace)> runs,
  ) sync* {
    var (start, end, face) = stretch;
    for (final (from, to, _) in runs) {
      if (to <= start || from >= end) continue;
      if (from > start) yield (start, from, face);
      if (to > start) start = to;
    }
    if (start < end) yield (start, end, face);
  }

  /// The stretches of [hintedFaces] Chrome draws in a text fallback face.
  (List<(int, int, String)>, bool) _textFaces(
    String text, {
    required Iterable<String> ownFamilies,
    required String lang,
  }) {
    final own = [for (final family in ownFamilies) ...?_usedFaces[family]];
    final plainCovered = _drawsPlain(own);
    bool owned(int codePoint) =>
        (plainCovered && codePoint < _plainEnd) ||
        _ignorable(codePoint) ||
        EmojiPresentation.of(codePoint) ||
        _covers(own, codePoint);
    if (!_lacksAny(text, owned)) return (const [], false);
    final faces = HintedFallback.facesOf<SystemFontFace>(
      text,
      owned: owned,
      faceFor: (codePoint) => fonts.catalog.firstFaceFor(codePoint, lang),
      covers: (face, codePoint) => face.coverage.contains(codePoint),
    );
    if (faces.isEmpty) return (const [], false);
    var added = false;
    for (final face in {...faces.values}) {
      if (_addFallback(face, lang)) added = true;
    }
    final loaded = _fallbackFaces[lang] ?? const <SystemFontFace>[];
    final joined = _joinedStart(text, faces, loaded);
    final stretches = <(int, int, String)>[];
    for (final MapEntry(key: at, value: face) in faces.entries) {
      if (!loaded.any((known) => known.engineFamily == face.engineFamily)) {
        continue;
      }
      if (joined != null && at < joined.$2) continue;
      final codePoint = _codePointAt(text, at);
      SystemFontFace? natural;
      for (final known in loaded) {
        if (!known.coverage.contains(codePoint)) continue;
        natural = known;
        break;
      }
      if (natural?.engineFamily == face.engineFamily) continue;
      final end =
          at +
          switch (codePoint >= 0x10000) {
            true => 2,
            false => 1,
          };
      if (stretches.isNotEmpty) {
        final (start, last, family) = stretches.last;
        if (last == at && family == _nameOf(face)) {
          stretches.last = (start, end, family);
          continue;
        }
      }
      stretches.add((at, end, _nameOf(face)));
    }
    if (joined case (final start, final end, final face)) {
      stretches.insert(0, (start, end, _nameOf(face)));
    }
    return (stretches, added);
  }

  /// The stretch from a zero-width joiner that starts [text] over the
  /// letters after it the same fallback face draws, in that face, or
  /// `null`. The joiner keeps the first letter joined to the text before,
  /// shaped apart in another weight or size; but the text engine gives a
  /// joiner standing first the first font of the list, which draws it, so
  /// the letter was shaped alone in its fallback face and took the form
  /// it has standing alone: a bold ب after a regular one in Noto Sans
  /// Arabic, 19.86px wide at 20px where Chrome's final form is 21.875.
  static (int, int, SystemFontFace)? _joinedStart(
    String text,
    Map<int, SystemFontFace> faces,
    List<SystemFontFace> loaded,
  ) {
    if (text.length < 2 || text.codeUnitAt(0) != _zeroWidthJoiner) {
      return null;
    }
    final face = faces[1];
    if (face == null) return null;
    final family = face.engineFamily;
    if (!loaded.any((known) => known.engineFamily == family)) return null;
    var end = 1;
    while (end < text.length) {
      // A joiner after the letters keeps them joined to the text after.
      if (text.codeUnitAt(end) == _zeroWidthJoiner) {
        end++;
        continue;
      }
      final next = faces[end];
      if (next == null || next.engineFamily != family) break;
      end += switch (_codePointAt(text, end) >= 0x10000) {
        true => 2,
        false => 1,
      };
    }
    return (0, end, face);
  }

  static const int _zeroWidthJoiner = 0x200D;

  static bool _lacksAny(String text, bool Function(int codePoint) owned) {
    for (var index = 0; index < text.length; index++) {
      if (!owned(_codePointAt(text, index))) return true;
    }
    return false;
  }

  static bool _mayFallBack(String text) {
    for (var index = 0; index < text.length; index++) {
      if (text.codeUnitAt(index) >= _plainEnd) return true;
    }
    return false;
  }

  /// Characters no face is looked for: controls, the marks that only steer
  /// layout and the object replacement character of a box.
  static bool _ignorable(int codePoint) =>
      codePoint < 0x20 ||
      (codePoint >= 0x200B && codePoint <= 0x200F) ||
      (codePoint >= 0x2028 && codePoint <= 0x202E) ||
      (codePoint >= 0x2060 && codePoint <= 0x206F) ||
      (codePoint >= 0xFE00 && codePoint <= 0xFE0F) ||
      codePoint == 0xFEFF ||
      codePoint == 0xFFFC;

  static int _codePointAt(String text, int index) {
    final unit = text.codeUnitAt(index);
    if (unit & 0xFC00 != 0xD800 || index + 1 >= text.length) return unit;
    final low = text.codeUnitAt(index + 1);
    if (low & 0xFC00 != 0xDC00) return unit;
    return 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
  }

  /// [fallbacks], the fallbacks of text in [lang], with the faces emoji
  /// fell back to ahead of the others, or `null` when no emoji fell back.
  List<String>? emojiFirst(List<String> fallbacks) {
    if (_emojiFamilies.isEmpty) return null;
    return [
      for (final family in fallbacks)
        if (_emojiFamilies.contains(family)) family,
      for (final family in fallbacks)
        if (!_emojiFamilies.contains(family)) family,
    ];
  }

  /// Whether [faces] draw plain Latin letters, as nearly every text font
  /// does; a list of no known faces, a page's own fonts, is taken to.
  static bool _drawsPlain(List<SystemFontFace> faces) =>
      faces.isEmpty || (_covers(faces, 0x61) && _covers(faces, 0x41));

  static bool _covers(List<SystemFontFace> faces, int codePoint) {
    for (final face in faces) {
      if (face.coverage.contains(codePoint)) return true;
    }
    return false;
  }

  /// The engine name the fallback [face] is loaded under, which holds no
  /// bold face of a family a page names: Chrome emboldens the upright face
  /// it falls back to.
  String _nameOf(SystemFontFace face) => fonts.loader.fallbackNameOf(face);

  bool _addFallback(SystemFontFace face, String lang) {
    final faces = _fallbackFaces.putIfAbsent(lang, () => []);
    if (faces.any((known) => known.engineFamily == face.engineFamily)) {
      return false;
    }
    if (!fonts.loader.load(face, family: _nameOf(face))) return false;
    final catalog = fonts.catalog;
    final rank = catalog.rankOf(face, lang);
    var at = 0;
    while (at < faces.length && catalog.rankOf(faces[at], lang) <= rank) {
      at++;
    }
    faces.insert(at, face);
    return true;
  }
}

/// What [PlatformFontChoices] looked at of the text of one resolved font
/// list, for loading the families it names.
final class _NamedLoads {
  _NamedLoads(this.plainGaps);

  final Uint8List plainGaps;
  final SeenCharacters seen = SeenCharacters();

  /// Whether every family of the list is loaded or failed.
  bool done = false;
}
