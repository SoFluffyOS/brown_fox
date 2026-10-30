import 'package:fluffy_render/src/text/system_fonts/font_catalog.dart';
import 'package:fluffy_render/src/text/system_fonts/system_font_loader.dart';

/// The fonts a process draws pages with: what the platform has and the
/// faces already loaded from it, shared by every page.
final class PlatformFonts {
  PlatformFonts(this.catalog, this.loader);

  final FontCatalog catalog;
  final SystemFontLoader loader;
}
