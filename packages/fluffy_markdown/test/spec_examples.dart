import 'dart:convert';
import 'dart:io';

/// One example of a spec: its Markdown and the HTML it must make.
typedef SpecExample = ({
  int number,
  String section,
  String markdown,
  String html,
});

/// The examples in the fixture [name].
List<SpecExample> loadExamples(String name) {
  final file = File('test/fixtures/$name');
  final decoded = jsonDecode(file.readAsStringSync()) as List<Object?>;
  return [
    for (final entry in decoded.cast<Map<String, Object?>>())
      (
        number: entry['example'] as int,
        section: entry['section'] as String,
        markdown: entry['markdown'] as String,
        html: entry['html'] as String,
      ),
  ];
}
