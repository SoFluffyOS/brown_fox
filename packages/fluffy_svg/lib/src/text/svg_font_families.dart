import 'package:fluffy_svg/src/text/svg_system_fonts.dart';
import 'package:flutter/rendering.dart';

/// What the platform's text engine knows of its fonts, asked once a name.
abstract interface class SvgSystemFonts {
  /// Whether the text engine sets text in [family], rather than in its
  /// last-resort font as it does for a name it does not have.
  bool has(String family);

  /// The family the system draws the generic family [generic] (such as
  /// `sans-serif`) in, or `null` when it cannot tell.
  String? genericFamily(String generic);
}

/// Resolves a `font-family` list as Chrome does before any text is set in
/// it: the families the system lacks are left out and each generic family
/// becomes the family it stands for, so the text engine is given only
/// families it has. Flutter's text engine looks up every family of a list
/// for every new weight and style, and on Linux a generic family such as
/// `sans-serif` takes it about 50 ms each time, where a family it has takes
/// it under a millisecond.
final class SvgFontFamilies {
  /// Families resolved against [system]; `null` gives every list as it is.
  SvgFontFamilies(this.system);

  /// The families of this platform's text engine.
  static final SvgFontFamilies platform = SvgFontFamilies(openSvgSystemFonts());

  final SvgSystemFonts? system;

  /// The CSS generic families, which the system resolves.
  static const Set<String> generics = {
    'sans-serif',
    'serif',
    'monospace',
    'cursive',
    'fantasy',
  };

  final Map<String, bool> _has = {};
  final Map<String, String> _generic = {};

  /// Counts the times the system's fonts changed, so the lists made before
  /// are made again.
  int get generation => _generation;
  var _generation = 0;

  /// [names] as the text engine is given them: the first family the system
  /// has, then the others it has but the generic ones, for the characters
  /// the first lacks;
  /// `(null, [])` when it has none of them, which sets the text in the
  /// engine's own font, as each family it lacks would.
  (String?, List<String>) resolve(List<String> names) {
    final system = this.system;
    if (system == null) {
      return switch (names) {
        [] => (null, const []),
        [final first, ...final rest] => (first, rest),
      };
    }
    _watch();
    final kept = <String>[];
    final seen = <String>{};
    for (final name in names) {
      final generic = generics.contains(name.toLowerCase());
      // A generic family after a family the system has would only set the
      // characters that family lacks, which the text engine finds a font
      // for as it is.
      if (generic && kept.isNotEmpty) continue;
      final family = switch (generic) {
        true => _generic[name] ??= _genericOf(system, name),
        false => switch (_has[name] ??= system.has(name)) {
          true => name,
          false => null,
        },
      };
      if (family != null && seen.add(family.toLowerCase())) kept.add(family);
    }
    return switch (kept) {
      [] => (null, const []),
      [final first, ...final rest] => (first, rest),
    };
  }

  /// The family [generic] stands for, when the text engine has it; the
  /// generic name itself otherwise, left to the engine.
  String _genericOf(SvgSystemFonts system, String generic) {
    final family = system.genericFamily(generic);
    if (family == null) return generic;
    final usable = _has[family] ??= system.has(family);
    return switch (usable) {
      true => family,
      false => generic,
    };
  }

  /// Forgets what the system had, as when fonts were loaded.
  void forget() {
    _has.clear();
    _generic.clear();
    _generation++;
  }

  var _watching = false;

  /// Forgets the families when the system's fonts change, before the
  /// pictures that set text in them are told; a picture calls it before it
  /// listens itself.
  void watchFonts() => _watch();

  void _watch() {
    if (_watching || system == null) return;
    try {
      PaintingBinding.instance.systemFonts.addListener(forget);
      _watching = true;
    } on Object {
      // No binding yet: watched once a picture is shown.
    }
  }
}
