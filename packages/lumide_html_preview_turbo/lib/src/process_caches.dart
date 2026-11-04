import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// What the pages of the process share and can build again, for a host
/// under memory pressure.
abstract final class ProcessCaches {
  /// Lets go of decoded pictures, parsed stylesheets and SVG pictures and
  /// bitmaps kept
  /// for every page, and of compiled scripts kept in memory, after writing
  /// what compiled since to the code store, if there is one. Pages on
  /// screen keep their own copies; the next page parses, decodes and
  /// compiles again or reads the store.
  static void release() {
    SharedImages.instance.clear();
    SheetCache.shared.clear();
    SvgCache.shared.clear();
    SvgPictureCache.shared.clear();
    SvgRasterCache.shared.clear();
    MemoryCodeCache.shared
      ..flush()
      ..clear();
  }

  /// Bytes held now by the caches [release] empties, roughly: picture
  /// pixels, compiled scripts and two bytes per kept character of sheet and
  /// SVG text.
  static int get bytes =>
      SharedImages.instance.bytes +
      SvgRasterCache.shared.bytes +
      MemoryCodeCache.shared.bytes +
      2 * SheetCache.shared.chars;
}
