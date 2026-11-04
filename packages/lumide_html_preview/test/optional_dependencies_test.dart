import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The engine's optional web API packages. A host lists the ones it wants,
/// so the preview itself must not pull any of them into a build.
const _optionalPackages = [
  'fluffy_net',
  'fluffy_storage',
  'fluffy_workers',
  'fluffy_page_extras',
];

/// The package names under the top-level [section] of a pubspec.
Set<String> _section(List<String> lines, String section) {
  final names = <String>{};
  var inside = false;
  for (final line in lines) {
    final topLevel = line.isNotEmpty && !line.startsWith(' ');
    if (topLevel) {
      inside = line.trimRight() == '$section:';
      continue;
    }
    final entry = RegExp(r'^  ([a-z_0-9]+):').firstMatch(line);
    if (inside && entry != null) names.add(entry[1] ?? '');
  }
  return names;
}

void main() {
  test('the optional engine packages are only dev dependencies', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    final regular = _section(lines, 'dependencies');
    expect(regular, contains('fluffy_js'), reason: 'the section was read');
    expect(regular.intersection(_optionalPackages.toSet()), isEmpty);
  });

  test('nothing in lib imports an optional engine package', () {
    final importers = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final name in _optionalPackages)
            if (file.readAsStringSync().contains("'package:$name/"))
              '${file.path}: $name',
    ];
    expect(importers, isEmpty);
  });
}
