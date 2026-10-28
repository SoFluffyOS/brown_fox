import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';

/// What a parsed page names, found before its styles and scripts run so the
/// files can download side by side instead of one after another.
final class ScannedPage {
  const ScannedPage({
    required this.preloads,
    required this.scripts,
    required this.images,
    required this.blockingScripts,
    this.moduleScripts = const {},
  });

  /// `<link rel="preload">` and `modulepreload` targets, with what they are
  /// for (`style`, `script`, `font`, `image`, `fetch`).
  final List<({String reference, String destination})> preloads;

  /// The `src` of every `<script>` that runs.
  final List<String> scripts;

  /// The `src` of every `<img>` that is not lazy.
  final List<String> images;

  /// The `src` of the classic scripts in `<head>` that are neither `defer`
  /// nor `async`: the parser stops at them, so nothing below paints before
  /// they ran.
  final List<String> blockingScripts;

  /// The `src` of the scripts that are modules.
  final Set<String> moduleScripts;
}

/// Walks the script and link elements the parser collected and the images of
/// the tree.
ScannedPage scanPage(DocumentArena arena, HtmlParseResult page) {
  final preloads = <({String reference, String destination})>[];
  final asAtom = arena.atoms.intern('as');
  for (final node in page.linkNodes) {
    final href = arena.attribute(node, Atoms.hrefAttr)?.trim() ?? '';
    if (href.isEmpty) continue;
    final kinds = (arena.attribute(node, Atoms.relAttr) ?? '')
        .toLowerCase()
        .split(RegExp(r'\s+'));
    if (kinds.contains('modulepreload')) {
      preloads.add((reference: href, destination: 'script'));
      continue;
    }
    if (!kinds.contains('preload')) continue;
    final destination = (arena.attribute(node, asAtom) ?? 'empty')
        .toLowerCase();
    preloads.add((reference: href, destination: destination));
  }

  final asyncAtom = arena.atoms.intern('async');
  final deferAtom = arena.atoms.intern('defer');
  final noModuleAtom = arena.atoms.intern('nomodule');
  final scripts = <String>[];
  final blocking = <String>[];
  final modules = <String>{};
  for (final node in page.scriptNodes) {
    final src = arena.attribute(node, Atoms.srcAttr)?.trim() ?? '';
    if (src.isEmpty) continue;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
    final isModule = type == 'module';
    final isClassic = type.isEmpty || type.contains('javascript');
    // Neither runs nor is fetched by a browser that runs modules.
    final runs =
        isModule || (isClassic && !arena.hasAttribute(node, noModuleAtom));
    if (!runs) continue;
    scripts.add(src);
    if (isModule) modules.add(src);
    final isParserBlocking =
        isClassic &&
        !arena.hasAttribute(node, asyncAtom) &&
        !arena.hasAttribute(node, deferAtom);
    if (isParserBlocking && _isInHead(arena, node)) blocking.add(src);
  }

  final lazyAtom = arena.atoms.intern('loading');
  final images = <String>[];
  for (final node in arena.descendants(page.root)) {
    if (arena.tagAtom[node] != Atoms.img) continue;
    final src = arena.attribute(node, Atoms.srcAttr)?.trim() ?? '';
    if (src.isEmpty) continue;
    final isLazy =
        (arena.attribute(node, lazyAtom) ?? '').toLowerCase() == 'lazy';
    if (!isLazy) images.add(src);
  }
  return ScannedPage(
    preloads: preloads,
    scripts: scripts,
    images: images,
    blockingScripts: blocking,
    moduleScripts: modules,
  );
}

bool _isInHead(DocumentArena arena, int node) {
  var cursor = arena.parentIdx[node];
  while (cursor != DocumentArena.noNode) {
    final tag = arena.tagAtom[cursor];
    if (tag == Atoms.head) return true;
    if (tag == Atoms.body) return false;
    cursor = arena.parentIdx[cursor];
  }
  return false;
}
