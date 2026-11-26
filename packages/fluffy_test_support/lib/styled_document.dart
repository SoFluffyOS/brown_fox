import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';

/// An HTML document parsed and styled, for tests and tools.
final class StyledDocument {
  StyledDocument._(this.arena, this.result, this.engine);

  /// Parses [html], adds its `<style>` elements and [extraCss], and resolves
  /// every style.
  factory StyledDocument(
    String html, {
    String extraCss = '',
    MediaEnvironment environment = const MediaEnvironment(),
  }) {
    final arena = DocumentArena(AtomTable());
    final result = HtmlParser(arena).parse(StringSourceText(html));
    final engine = StyleEngine(arena, environment: environment);
    for (final node in result.styleNodes) {
      engine.addAuthorSheet(arena.textContent(node));
    }
    if (extraCss.isNotEmpty) engine.addAuthorSheet(extraCss);
    engine.resolveAll();
    return StyledDocument._(arena, result, engine);
  }

  final DocumentArena arena;
  final HtmlParseResult result;
  final StyleEngine engine;

  /// The first element with id [id].
  int byId(String id) => arena.elementById(arena.atoms.intern(id));

  /// The first element with tag [tag] in document order.
  int byTag(String tag) {
    final atom = arena.atoms.intern(tag);
    for (final node in arena.descendants(result.root)) {
      if (arena.tagAtom[node] == atom) return node;
    }
    return DocumentArena.noNode;
  }

  ComputedStyle styleOf(int node) => engine.styleOf(node);

  ComputedStyle styleOfId(String id) => engine.styleOf(byId(id));
}
