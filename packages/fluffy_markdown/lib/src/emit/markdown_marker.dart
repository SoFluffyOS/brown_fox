/// A mark a host writes into its Markdown for something the Markdown cannot
/// say, such as a mention drawn as a chip: [open], a value, then [close],
/// on one line and outside code, built as an empty [tag] element whose
/// [attribute] holds the value. It is read whether or not raw HTML is, so a
/// host that shows tags as text still gets its elements.
///
/// [open] and [close] are each one character outside ASCII and not a
/// surrogate, such as one of the private use area that no one types, so no
/// Markdown syntax reads them. A mark with no [close] on its line, or with
/// another [open] before it, is text as written.
final class MarkdownMarker {
  const MarkdownMarker({
    required this.open,
    required this.close,
    required this.tag,
    this.attribute = 'data-value',
  });

  final String open;
  final String close;

  /// The element's name, such as `x-mention`.
  final String tag;

  /// The attribute that holds the value.
  final String attribute;

  /// The code unit [open] is, after checking both characters are of the
  /// kind a mark needs.
  int get openUnit {
    _check(open);
    _check(close);
    if (open == close) {
      throw ArgumentError.value(close, 'close', 'is the same as open');
    }
    return open.codeUnitAt(0);
  }

  int get closeUnit => close.codeUnitAt(0);

  static void _check(String character) {
    final unit = switch (character.length) {
      1 => character.codeUnitAt(0),
      _ => -1,
    };
    final isSurrogate = unit >= 0xD800 && unit <= 0xDFFF;
    if (unit < 0x80 || isSurrogate) {
      throw ArgumentError.value(
        character,
        'marker',
        'must be one character outside ASCII, not a surrogate',
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MarkdownMarker &&
      other.open == open &&
      other.close == close &&
      other.tag == tag &&
      other.attribute == attribute;

  @override
  int get hashCode => Object.hash(open, close, tag, attribute);
}
