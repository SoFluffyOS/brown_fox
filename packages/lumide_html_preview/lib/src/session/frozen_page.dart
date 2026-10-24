import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas2d.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';

/// A page a navigation left, kept whole so back and forward show it again
/// at once: its document, laid out as it was, its frozen scripts, pictures
/// and scroll position. A session makes one; the host keeps it under [key]
/// and hands it back to `PreviewSession.restorePage`, or disposes it.
final class FrozenPage {
  FrozenPage({
    required this.key,
    required this.entryPath,
    required this.baseUrl,
    required this.title,
    required this.faviconUrl,
    required this.scrollY,
    required this.document,
    required this.runtime,
    required this.canvases,
    required this.images,
  });

  /// What the host named the page by when it loaded it, such as its history
  /// entry.
  final Object? key;
  final String entryPath;
  final String baseUrl;
  final String title;
  final String? faviconUrl;
  final double scrollY;
  final FluffyDocument document;
  final ScriptRuntime? runtime;
  final Canvas2dBackend? canvases;
  final PreviewImages images;
  var _disposed = false;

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
    final scripts = switch (runtime) {
      final ScriptRuntime engine =>
        runtimeBytes + engine.vm.scriptChars * scriptCharBytes,
      null => 0,
    };
    return document.arena.length * nodeBytes + images.decodedBytes + scripts;
  }

  bool get isDisposed => _disposed;

  /// Drops the page for good: its scripts, canvases, pictures and document.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    canvases?.dispose();
    runtime?.dispose();
    images.dispose();
    document.dispose();
  }
}
