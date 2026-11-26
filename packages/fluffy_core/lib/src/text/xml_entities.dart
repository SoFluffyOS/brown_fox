import 'package:fluffy_core/src/text/html_entities.dart';

/// Replaces the character references of XML (`&amp;`, `&lt;`, `&gt;`,
/// `&quot;`, `&apos;`, `&#65;`, `&#x41;`) with their text. A name XML does
/// not predefine stays as written: a document that names one is not
/// well-formed, and those its DOCTYPE declares are expanded before. Numeric
/// references read as [decodeHtmlEntities] reads them.
/// [inAttribute] changes nothing; it is there to match.
String decodeXmlEntities(String text, {bool inAttribute = false}) {
  var ampersand = text.indexOf('&');
  if (ampersand < 0) return text;
  final output = StringBuffer();
  var index = 0;
  while (ampersand >= 0) {
    output.write(text.substring(index, ampersand));
    final (decoded, end) = switch (_referenceAt(text, ampersand)) {
      (final value, final stop) => (value, stop),
      null => ('&', ampersand + 1),
    };
    output.write(decoded);
    index = end;
    ampersand = text.indexOf('&', index);
  }
  output.write(text.substring(index));
  return output.toString();
}

const int _hash = 0x23;

(String, int)? _referenceAt(String text, int at) {
  final start = at + 1;
  if (start >= text.length) return null;
  if (text.codeUnitAt(start) == _hash) {
    return numericReferenceAt(text, start + 1);
  }
  final end = text.indexOf(';', start);
  if (end < 0) return null;
  final value = switch (text.substring(start, end)) {
    'amp' => '&',
    'lt' => '<',
    'gt' => '>',
    'quot' => '"',
    'apos' => "'",
    _ => null,
  };
  if (value == null) return null;
  return (value, end + 1);
}
