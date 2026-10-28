import 'package:fluffy_core/fluffy_core.dart';

/// What a file the markup names is for, as a fetch destination.
enum ResourceKind {
  /// A `<link rel="stylesheet">`.
  stylesheet,

  /// A `<link rel="preload">` or `modulepreload`; [ScannedResource.destination]
  /// says what for.
  preload,

  /// A `<script src>`.
  script,

  /// An `<img src>` that is not lazy.
  image,
}

/// A file the markup names, found as soon as its element is parsed so its
/// download starts before the parser, or script, reaches it.
final class ScannedResource {
  const ScannedResource({
    required this.kind,
    required this.reference,
    required this.destination,
    this.blocking = false,
    this.module = false,
  });

  final ResourceKind kind;

  /// The address as written, trimmed; resolve it against the page's base.
  final String reference;

  /// The fetch destination: `style`, `script`, `image`, or what a preload's
  /// `as` names.
  final String destination;

  /// Whether this is a classic script in `<head>` without `defer` or
  /// `async`: the parser stops at it, so nothing below paints before it ran.
  final bool blocking;

  /// Whether the file is a module: a `<script type="module">` or what
  /// `modulepreload` names.
  final bool module;
}

/// The files the nodes of [arena] from [from] up to [to] name, in document
/// order, for nodes the parser made.
List<ScannedResource> scanResources(DocumentArena arena, int from, int to) {
  final found = <ScannedResource>[];
  final atoms = arena.atoms;
  final asAtom = atoms.intern('as');
  final asyncAtom = atoms.intern('async');
  final deferAtom = atoms.intern('defer');
  final lazyAtom = atoms.intern('loading');
  final mediaAtom = atoms.intern('media');
  final noModuleAtom = atoms.intern('nomodule');
  for (var node = from; node < to; node++) {
    switch (arena.tagAtom[node]) {
      case Atoms.link:
        final href = arena.attribute(node, Atoms.hrefAttr)?.trim() ?? '';
        if (href.isEmpty) continue;
        final kinds = (arena.attribute(node, Atoms.relAttr) ?? '')
            .toLowerCase()
            .split(_spaces);
        if (kinds.contains('modulepreload')) {
          found.add(
            ScannedResource(
              kind: ResourceKind.preload,
              reference: href,
              destination: 'script',
              module: true,
            ),
          );
          continue;
        }
        if (kinds.contains('preload')) {
          found.add(
            ScannedResource(
              kind: ResourceKind.preload,
              reference: href,
              destination: (arena.attribute(node, asAtom) ?? 'empty')
                  .toLowerCase(),
            ),
          );
          continue;
        }
        final media = (arena.attribute(node, mediaAtom) ?? '')
            .trim()
            .toLowerCase();
        final isScreen = media != 'print' && media != 'speech';
        if (kinds.contains('stylesheet') && isScreen) {
          found.add(
            ScannedResource(
              kind: ResourceKind.stylesheet,
              reference: href,
              destination: 'style',
            ),
          );
        }
      case Atoms.script:
        final src = arena.attribute(node, Atoms.srcAttr)?.trim() ?? '';
        if (src.isEmpty) continue;
        final type = (arena.attribute(node, Atoms.typeAttr) ?? '')
            .toLowerCase();
        final isModule = type == 'module';
        final isClassic = type.isEmpty || type.contains('javascript');
        // A browser that runs modules never runs a classic script marked
        // nomodule, nor one of a type it does not know, so it does not
        // fetch them: react.dev's polyfills are 110 KB.
        final runs =
            isModule || (isClassic && !arena.hasAttribute(node, noModuleAtom));
        if (!runs) continue;
        final isParserBlocking =
            isClassic &&
            !arena.hasAttribute(node, asyncAtom) &&
            !arena.hasAttribute(node, deferAtom);
        found.add(
          ScannedResource(
            kind: ResourceKind.script,
            reference: src,
            destination: 'script',
            blocking: isParserBlocking && _isInHead(arena, node),
            module: isModule,
          ),
        );
      case Atoms.img:
        final src = arena.attribute(node, Atoms.srcAttr)?.trim() ?? '';
        if (src.isEmpty) continue;
        final isLazy =
            (arena.attribute(node, lazyAtom) ?? '').toLowerCase() == 'lazy';
        if (isLazy) continue;
        found.add(
          ScannedResource(
            kind: ResourceKind.image,
            reference: src,
            destination: 'image',
          ),
        );
    }
  }
  return found;
}

final RegExp _spaces = RegExp(r'\s+');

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
