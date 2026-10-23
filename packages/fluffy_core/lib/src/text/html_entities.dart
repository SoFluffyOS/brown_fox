const Map<String, String> _named = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
  'copy': '©',
  'reg': '®',
  'trade': '™',
  'hellip': '…',
  'mdash': '—',
  'ndash': '–',
  'lsquo': '‘',
  'rsquo': '’',
  'ldquo': '“',
  'rdquo': '”',
  'laquo': '«',
  'raquo': '»',
  'times': '×',
  'divide': '÷',
  'middot': '·',
  'bull': '•',
  'larr': '←',
  'rarr': '→',
  'uarr': '↑',
  'darr': '↓',
  'euro': '€',
  'pound': '£',
  'yen': '¥',
  'cent': '¢',
  'deg': '°',
  'plusmn': '±',
  'para': '¶',
  'sect': '§',
  'check': '✓',
};

/// Replaces character references (`&amp;`, `&#65;`, `&#x41;`) with their
/// text. Unknown references stay as written.
String decodeHtmlEntities(String text) {
  if (!text.contains('&')) return text;
  final output = StringBuffer();
  var index = 0;
  while (index < text.length) {
    final ampersand = text.indexOf('&', index);
    if (ampersand < 0) {
      output.write(text.substring(index));
      break;
    }
    output.write(text.substring(index, ampersand));
    final semicolon = text.indexOf(';', ampersand + 1);
    final isReference = semicolon > ampersand && semicolon - ampersand <= 10;
    if (!isReference) {
      output.write('&');
      index = ampersand + 1;
      continue;
    }
    final body = text.substring(ampersand + 1, semicolon);
    final decoded = _decode(body);
    if (decoded == null) {
      output.write('&');
      index = ampersand + 1;
      continue;
    }
    output.write(decoded);
    index = semicolon + 1;
  }
  return output.toString();
}

String? _decode(String body) {
  if (body.isEmpty) return null;
  if (body.codeUnitAt(0) != 0x23) return _named[body];
  final isHex = body.length > 1 && (body.codeUnitAt(1) | 0x20) == 0x78;
  final digits = body.substring(switch (isHex) {
    true => 2,
    false => 1,
  });
  final codePoint = int.tryParse(
    digits,
    radix: switch (isHex) {
      true => 16,
      false => 10,
    },
  );
  if (codePoint == null) return null;
  if (codePoint <= 0 || codePoint > 0x10FFFF) return '�';
  return String.fromCharCode(codePoint);
}
