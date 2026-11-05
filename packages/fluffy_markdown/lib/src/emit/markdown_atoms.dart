import 'package:fluffy_core/fluffy_core.dart';

/// The tag and attribute names the Markdown tree uses that the atom table
/// does not predefine, interned once per table.
final class MarkdownAtoms {
  /// The atoms of [atoms], made once per table: documents that share a
  /// table, as a chat's messages do, share them.
  factory MarkdownAtoms.of(AtomTable atoms) =>
      _byTable[atoms] ??= MarkdownAtoms(atoms);

  static final Expando<MarkdownAtoms> _byTable = Expando();

  MarkdownAtoms(AtomTable atoms)
    : del = atoms.intern('del'),
      start = atoms.intern('start'),
      align = atoms.intern('align'),
      title = atoms.intern('title'),
      alt = atoms.intern('alt'),
      dataFootnoteRef = atoms.intern('data-footnote-ref'),
      dataFootnotes = atoms.intern('data-footnotes'),
      dataFootnoteBackref = atoms.intern('data-footnote-backref'),
      dataFootnoteBackrefIdx = atoms.intern('data-footnote-backref-idx'),
      ariaLabel = atoms.intern('aria-label'),
      refusedTags = {
        for (final name in _refused) atoms.intern(name),
      };

  final int del;
  final int start;
  final int align;
  final int title;
  final int alt;
  final int dataFootnoteRef;
  final int dataFootnotes;
  final int dataFootnoteBackref;
  final int dataFootnoteBackrefIdx;
  final int ariaLabel;

  /// The tags GitHub's tag filter keeps raw HTML from writing.
  final Set<int> refusedTags;

  static const List<String> _refused = [
    'title',
    'textarea',
    'style',
    'xmp',
    'iframe',
    'noembed',
    'noframes',
    'script',
    'plaintext',
  ];
}
