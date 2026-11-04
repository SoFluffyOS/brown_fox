import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// A page a navigation left, kept whole so back and forward show it again
/// at once: its document, laid out as it was, its frozen scripts, pictures
/// and scroll position. The loader makes one; the host keeps it under [key]
/// and hands it back to `TurboPageLoader.restorePage`, or disposes it.
final class FrozenPage {
  FrozenPage(this.page);

  /// The page as the session let go of it.
  final DetachedPage page;

  /// What the host named the page by when it loaded it, such as its history
  /// entry.
  Object? get key => page.key;
  String get entryPath => page.entryPath;
  String get baseUrl => page.baseUrl;
  String get title => page.title;
  String? get faviconUrl => page.faviconUrl;
  double get scrollY => page.scrollY;
  FluffyDocument get document => page.document;
  ScriptRuntime? get runtime => page.runtime;

  /// What a script engine keeps alive beyond the document, a rough figure:
  /// the interpreter and its builtins before any page object.
  static const runtimeBytes = 4 << 20;

  /// What the arena, styles and layout hold per node, a rough figure.
  static const nodeBytes = 320;

  /// What the objects a script builds hold per character of its source, a
  /// rough figure: a framework of a megabyte keeps some megabytes alive.
  static const scriptCharBytes = 8;

  /// Roughly how many bytes keeping the page costs, for a host's budget.
  int get bytes {
    final scripts = switch (page.runtime) {
      final ScriptRuntime engine =>
        runtimeBytes + engine.vm.scriptChars * scriptCharBytes,
      null => 0,
    };
    return page.document.arena.length * nodeBytes +
        page.images.decodedBytes +
        scripts;
  }

  bool get isDisposed => page.isDisposed;

  /// Drops the page for good: its scripts, canvases, pictures and document.
  void dispose() => page.dispose();
}
