import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:lumide_html_preview/src/fonts/font_load.dart';
import 'package:lumide_html_preview/src/fonts/page_fonts.dart';

/// What script sees of the page's fonts: `document.fonts` reads and starts
/// them through the page's [PageFonts].
final class PageFontsHost implements FontFacesHost {
  PageFontsHost(this._fonts, this._rules);

  final PageFonts _fonts;
  final List<FontFaceRule> Function() _rules;

  @override
  List<FontFaceRule> get faces => _rules();

  @override
  String statusOf(FontFaceRule face) =>
      _fonts.loadOf(face)?.status.label ?? FontLoadStatus.unloaded.label;

  @override
  Future<bool> load(FontFaceRule face) async {
    final load = await _fonts.load(face);
    return load?.status == FontLoadStatus.loaded;
  }

  @override
  void Function() listen(void Function() changed) {
    _fonts.addListener(changed);
    return () => _fonts.removeListener(changed);
  }
}
