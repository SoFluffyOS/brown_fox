import 'package:fluffy_render/src/text/system_fonts/system_font_face.dart';

/// What the platform says about its fonts, asked the way Chrome asks it: which
/// family a name or a generic family stands for and which font draws a
/// character none of a page's fonts have.
abstract interface class FontCatalog {
  /// Whether the engine loads the font files itself. Otherwise family names
  /// go to the text engine as they are and the platform finds them.
  bool get loadsFiles;

  /// The family the font-family name [name] gets: the family itself when
  /// installed, a font of its metric class standing in for it, or `null`.
  String? familyFor(String name);

  /// The family the generic family [generic] (`serif`, `sans-serif`,
  /// `monospace`, `system-ui`, `cursive`, `fantasy`, `emoji` or `standard`,
  /// the font of a list nothing in matched) resolves to for text in [lang],
  /// or `null` when it resolves to none.
  String? genericFamily(String generic, String lang);

  /// The faces of [family], for loading.
  List<SystemFontFace> facesOf(String family);

  /// The face that draws [codePoint] in text of [lang] when none of the
  /// fonts the text names has it, or `null` when no font has it.
  SystemFontFace? fallbackFor(int codePoint, String lang);

  /// The face the platform puts first for [codePoint] in text of [lang],
  /// as Chrome asks it for the face of one character, or `null` when no
  /// font has it.
  SystemFontFace? firstFaceFor(int codePoint, String lang);

  /// Where [face] stands in the fallback order of [lang]; lower first.
  int rankOf(SystemFontFace face, String lang);

  /// Starts learning what text in [lang] needs when it is not known yet;
  /// listeners hear when it is.
  void prepare(String lang);

  /// Calls [listener] whenever an answer may have changed.
  void addListener(void Function() listener);

  void removeListener(void Function() listener);
}
