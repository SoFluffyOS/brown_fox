import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';

/// The picture a generated box shows when its `content` is a `url()`.
abstract final class ContentImage {
  /// The address in `content: url(...)` of a `::before` or `::after` box, or
  /// `null` when [node] is not one or its content is not a picture.
  static String? urlOf(DocumentArena arena, int node, ComputedStyle style) {
    if (!arena.isPseudo(node)) return null;
    final atom = style.rawAtom(Prop.content);
    if (atom < 0) return null;
    final raw = arena.atoms.resolve(atom).trim();
    if (!raw.toLowerCase().startsWith('url(')) return null;
    final tokens = ValueParser.tokens(raw);
    if (tokens.isEmpty) return null;
    final first = tokens.first;
    if (!first.toLowerCase().startsWith('url(') || !first.endsWith(')')) {
      return null;
    }
    var inner = first.substring(4, first.length - 1).trim();
    final quoted =
        inner.length >= 2 && (inner.startsWith('"') || inner.startsWith("'"));
    if (quoted) inner = inner.substring(1, inner.length - 1);
    if (inner.isEmpty) return null;
    return inner;
  }
}
