import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/canvas/canvas2d.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';

/// A page a session let go of whole, its scripts frozen: its document laid
/// out as it was, its script engine, canvases, pictures and scroll
/// position. Whoever took it shows it again through the session or
/// disposes it.
final class DetachedPage {
  DetachedPage({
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

  /// What the host named the page by when it loaded it.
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
