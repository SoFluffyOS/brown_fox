/// Reads and writes what is filled into forms as XFDF, the format that Acrobat
/// and other programs exchange it in.
abstract final class Xfdf {
  /// Writes [data], such as that of `PdfDocument.formData`.
  static String encode(Map<String, List<String>> data) {
    final root = _Node();
    for (final MapEntry(key: name, value: values) in data.entries) {
      var node = root;
      for (final part in name.split('.')) {
        node = node.children.putIfAbsent(part, _Node.new);
      }
      node.values = values;
    }
    final out = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<xfdf xmlns="http://ns.adobe.com/xfdf/" xml:space="preserve">\n'
      '<fields>\n',
    );
    _write(out, root);
    out.write('</fields>\n</xfdf>\n');
    return '$out';
  }

  static void _write(StringBuffer out, _Node node) {
    for (final MapEntry(key: name, value: child) in node.children.entries) {
      out.write('<field name="${_escape(name)}">');
      final values = child.values;
      if (values != null && values.isEmpty) out.write('<value></value>');
      for (final value in values ?? const <String>[]) {
        out.write('<value>${_escape(value)}</value>');
      }
      if (child.children.isNotEmpty) {
        out.write('\n');
        _write(out, child);
      }
      out.write('</field>\n');
    }
  }

  static String _escape(String text) => text.replaceAllMapped(
    RegExp('[&<>"\r\n\t]'),
    (match) => switch (match[0]) {
      '&' => '&amp;',
      '<' => '&lt;',
      '>' => '&gt;',
      '"' => '&quot;',
      final other? => '&#${other.codeUnitAt(0)};',
      null => '',
    },
  );

  static final RegExp _tag = RegExp(
    r'<!\[CDATA\[([\s\S]*?)\]\]>|<!--[\s\S]*?-->|'
    r'''<(/?)([\w:.-]+)((?:[^>"']|"[^"]*"|'[^']*')*?)(/?)>|([^<]+)''',
  );
  static final RegExp _name = RegExp(
    r'''(?:^|\s)name\s*=\s*(?:"([^"]*)"|'([^']*)')''',
  );
  static final RegExp _entity = RegExp(r'&(#x?[0-9a-fA-F]+|\w+);');

  /// Reads the fields in [text], ready for `PdfDocument.fillForm`. Throws a
  /// [FormatException] if it is not XFDF.
  static Map<String, List<String>> decode(String text) {
    final data = <String, List<String>>{};
    final path = <String>[];
    StringBuffer? value;
    var isXfdf = false;
    for (final match in _tag.allMatches(text)) {
      final name = match[3]?.split(':').last;
      if (name == null) {
        value?.write(match[1] ?? _unescape(match[6] ?? ''));
        continue;
      }
      final isEnd = match[2] == '/';
      final isEmpty = match[5] == '/';
      switch (name) {
        case 'xfdf':
          isXfdf = true;
        case 'field' when !isEnd:
          final found = _name.firstMatch(match[4] ?? '');
          final part = _unescape(found?[1] ?? found?[2] ?? '');
          if (!isEmpty) path.add(part);
        case 'field' when path.isNotEmpty:
          path.removeLast();
        case 'value' when isEnd || isEmpty:
          final read = '${value ?? ''}';
          value = null;
          if (path.isEmpty) continue;
          final values = data.putIfAbsent(path.join('.'), () => []);
          if (read.isNotEmpty) values.add(read);
        case 'value':
          value = StringBuffer();
      }
    }
    if (!isXfdf) throw const FormatException('This is not XFDF.');
    return data;
  }

  static String _unescape(String text) => text.replaceAllMapped(_entity, (
    match,
  ) {
    final name = match[1] ?? '';
    final code = switch (name) {
      _ when name.startsWith('#x') => int.tryParse(
        name.substring(2),
        radix: 16,
      ),
      _ when name.startsWith('#') => int.tryParse(name.substring(1)),
      'amp' => 0x26,
      'lt' => 0x3C,
      'gt' => 0x3E,
      'quot' => 0x22,
      'apos' => 0x27,
      _ => null,
    };
    if (code == null || code > 0x10FFFF) return match[0] ?? '';
    return String.fromCharCode(code);
  });
}

final class _Node {
  final Map<String, _Node> children = {};
  List<String>? values;
}
