import 'package:fluffy_render/src/text/system_fonts/font_catalog.dart';
import 'package:fluffy_render/src/text/system_fonts/system_font_face.dart';

/// The fonts of macOS or Windows as Chrome names them there: generic
/// families go to the fonts its settings name, every other name goes to the
/// platform as it is, and characters no font of the text has are left to
/// the platform's own fallback (Core Text's cascade list, DirectWrite's
/// system fallback), which Chrome asks too.
final class PlatformRulesCatalog implements FontCatalog {
  const PlatformRulesCatalog(this._generics);

  /// Chrome's generic families on macOS.
  static const PlatformRulesCatalog macOS = PlatformRulesCatalog({
    'standard': 'Times',
    'serif': 'Times',
    'sans-serif': 'Helvetica',
    'monospace': 'Courier',
    'cursive': 'Apple Chancery',
    'fantasy': 'Papyrus',
    'system-ui': '.AppleSystemUIFont',
    'emoji': 'Apple Color Emoji',
  });

  /// Chrome's generic families on Windows.
  static const PlatformRulesCatalog windows = PlatformRulesCatalog({
    'standard': 'Times New Roman',
    'serif': 'Times New Roman',
    'sans-serif': 'Arial',
    'monospace': 'Consolas',
    'cursive': 'Comic Sans MS',
    'fantasy': 'Impact',
    'system-ui': 'Segoe UI',
    'emoji': 'Segoe UI Emoji',
  });

  final Map<String, String> _generics;

  @override
  bool get loadsFiles => false;

  @override
  String? familyFor(String name) => name;

  @override
  String? genericFamily(String generic, String lang) => _generics[generic];

  @override
  List<SystemFontFace> facesOf(String family) => const [];

  @override
  SystemFontFace? fallbackFor(int codePoint, String lang) => null;

  @override
  SystemFontFace? firstFaceFor(int codePoint, String lang) => null;

  @override
  int rankOf(SystemFontFace face, String lang) => 0;

  @override
  void prepare(String lang) {}

  @override
  void addListener(void Function() listener) {}

  @override
  void removeListener(void Function() listener) {}
}
