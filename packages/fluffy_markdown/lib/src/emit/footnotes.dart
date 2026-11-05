import 'package:fluffy_markdown/src/block/block.dart';
import 'package:fluffy_markdown/src/inline/inline.dart';

/// The footnotes of a document as GitHub numbers them: definitions by
/// label, numbered in the order they are first referenced, each knowing
/// how often it was.
final class Footnotes {
  final Map<String, int> _byLabel = {};

  /// The labels of the referenced definitions, in the order of their
  /// numbers. Labels, not blocks, name them, as an update parses the blocks
  /// of a definition again.
  final List<String> ordered = [];
  final Map<String, int> _numbers = {};
  final Map<String, int> _references = {};

  /// The labels referenced, in order, once per reference, so an update can
  /// forget the references past a point.
  final List<String> _log = [];

  /// How many references were made so far.
  int get mark => _log.length;

  /// The number of the definition whose content is being written, from 1,
  /// or 0.
  int writing = 0;

  /// Whether the links back to the references of the definition being
  /// written were written.
  bool backrefsWritten = false;

  /// Reads the footnote definitions of [blocks] over [text]; the first of
  /// a label is the one references reach.
  void collect(String text, BlockTable blocks) {
    _byLabel.clear();
    var block = blocks.firstChild[0];
    final pending = <int>[];
    while (block != BlockTable.none) {
      pending.add(block);
      block = blocks.next[block];
    }
    while (pending.isNotEmpty) {
      final next = pending.removeLast();
      if (blocks.kind[next] == BlockKind.footnoteDefinition) {
        final label = LinkSyntax.normalizeLabel(
          text,
          blocks.data0[next],
          blocks.data1[next],
        );
        final known = _byLabel[label];
        if (known == null || known > next) _byLabel[label] = next;
      }
      if (!BlockKind.isContainer(blocks.kind[next])) continue;
      var child = blocks.firstChild[next];
      while (child != BlockTable.none) {
        pending.add(child);
        child = blocks.next[child];
      }
    }
  }

  int? definition(String label) => _byLabel[label];

  /// The labels defined, to tell later whether they changed.
  Set<String> get labels => _byLabel.keys.toSet();

  /// Whether the labels defined are [other].
  bool sameLabels(Set<String> other) =>
      other.length == _byLabel.length && other.every(_byLabel.containsKey);

  /// Notes a reference to the definition of [label] and returns its number
  /// and which reference to it this is, from 1.
  (int, int) reference(String label) {
    var number = _numbers[label];
    if (number == null) {
      ordered.add(label);
      number = ordered.length;
      _numbers[label] = number;
    }
    final count = (_references[label] ?? 0) + 1;
    _references[label] = count;
    _log.add(label);
    return (number, count);
  }

  int referenceCount(String label) => _references[label] ?? 0;

  /// The label of [definition] as written.
  String labelOf(String text, BlockTable blocks, int definition) =>
      text.substring(blocks.data0[definition], blocks.data1[definition]);

  /// The definition whose links back to its references go at the end of
  /// [paragraph], its last block, or `-1`.
  int backrefsInParagraph(BlockTable blocks, int paragraph) {
    if (writing == 0) return -1;
    final parent = blocks.parent[paragraph];
    if (parent == BlockTable.none) return -1;
    if (blocks.kind[parent] != BlockKind.footnoteDefinition) return -1;
    if (blocks.next[paragraph] != BlockTable.none) return -1;
    return parent;
  }

  /// Starts writing the content of the [number]th definition.
  void startWriting(int number) {
    writing = number;
    backrefsWritten = false;
  }

  /// Forgets the references from the [mark]th on, and the numbers only
  /// they gave.
  void forgetFrom(int mark) {
    while (_log.length > mark) {
      final label = _log.removeLast();
      _references[label] = (_references[label] ?? 1) - 1;
    }
    while (ordered.isNotEmpty && (_references[ordered.last] ?? 0) == 0) {
      _numbers.remove(ordered.removeLast());
    }
  }

  void clear() {
    _byLabel.clear();
    ordered.clear();
    _numbers.clear();
    _references.clear();
    _log.clear();
    writing = 0;
  }
}
