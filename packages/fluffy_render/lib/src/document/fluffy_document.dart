import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_render/src/interaction/script_host.dart';
import 'package:fluffy_render/src/layout/layout.dart';
import 'package:fluffy_render/src/text/text.dart';
import 'package:flutter/foundation.dart';

/// A document from parse to layout: the arena, its style engine and its
/// layout engine, reloaded and re-laid-out as the source or the viewport
/// changes.
final class FluffyDocument extends ChangeNotifier {
  FluffyDocument({
    FontResolver? fonts,
    ReplacedSizes? replacedSizes,
    MediaEnvironment environment = const MediaEnvironment(),
  }) : fonts = fonts ?? FontResolver(),
       _replacedSizes = replacedSizes,
       _environment = environment {
    _create();
  }

  final FontResolver fonts;
  final ReplacedSizes? _replacedSizes;
  MediaEnvironment _environment;

  final DocumentArena arena = DocumentArena(AtomTable());
  late StyleEngine styles;
  late LayoutEngine layout;
  HtmlParseResult? parsed;

  /// The script engine, if the host attached one.
  ScriptHost? scripts;

  /// Extra author stylesheets added after the document's own, such as linked
  /// files the host resolved.
  final List<String> extraSheets = [];

  var _laidOut = false;

  void _create() {
    styles = StyleEngine(arena, environment: _environment);
    layout = LayoutEngine(
      arena: arena,
      styles: styles,
      fonts: fonts,
      replacedSizes: _replacedSizes,
    );
  }

  /// Replaces the document with [source] and styles it.
  void load(SourceText source) {
    layout.dispose();
    arena.reset();
    parsed = HtmlParser(arena).parse(source);
    _create();
    _applySheets();
    styles.resolveAll();
    _laidOut = false;
  }

  /// Convenience for [load] over a string.
  void loadString(String html) => load(StringSourceText(html));

  void _applySheets() {
    final result = parsed;
    if (result == null) return;
    for (final node in result.styleNodes) {
      styles.addAuthorSheet(arena.textContent(node));
    }
    for (final css in extraSheets) {
      styles.addAuthorSheet(css);
    }
  }

  /// Re-reads the `<style>` elements and extra sheets and restyles everything.
  void reloadStyles() {
    styles.clearAuthorSheets();
    _applySheets();
    styles.resolveAll();
    layout.store.invalidateAll();
    _laidOut = false;
  }

  /// Changes what media queries see, restyling if it matters.
  void setEnvironment(MediaEnvironment environment) {
    _environment = environment;
    if (!styles.setEnvironment(environment)) return;
    styles.resolveAll();
    layout.store.invalidateAll();
    _laidOut = false;
  }

  /// Brings styles and layout up to date for a viewport and returns the
  /// document height. Does nothing when nothing changed.
  double pump(double width, double height) {
    final styleChanged = styles.resolveDirty();
    final needsLayout =
        !_laidOut ||
        styleChanged ||
        arena.pipelineDirtyMask & DirtyFlags.layout != 0 ||
        width != layout.viewportWidth ||
        height != layout.viewportHeight;
    if (!needsLayout) return layout.documentHeight;
    final result = layout.layoutDocument(width, height);
    arena.pipelineDirtyMask &= ~DirtyFlags.layout;
    _laidOut = true;
    return result;
  }

  /// The first element with id [id], or [DocumentArena.noNode].
  int byId(String id) => arena.elementById(arena.atoms.intern(id));

  /// The first element named [tag] in document order.
  int byTag(String tag) {
    final atom = arena.atoms.intern(tag);
    final root = parsed?.root ?? 0;
    for (final node in arena.descendants(root)) {
      if (arena.tagAtom[node] == atom) return node;
    }
    return DocumentArena.noNode;
  }

  /// Tells listeners, such as the render object, that the document changed.
  void notifyChanged() => notifyListeners();

  @override
  void dispose() {
    scripts?.dispose();
    layout.dispose();
    super.dispose();
  }
}
