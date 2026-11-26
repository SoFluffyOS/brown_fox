import 'dart:convert';

import 'package:fluffy_svg/fluffy_svg.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

const _circle = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
  <circle cx="50" cy="50" r="40" fill="none" stroke="currentColor"
      stroke-width="8" stroke-dasharray="40 12"/>
</svg>''';

const _badge = '''
<svg xmlns="http://www.w3.org/2000/svg" width="120" height="24">
  <rect width="120" height="24" rx="4" fill="#4c1"/>
  <text x="60" y="16" fill="#fff" font-family="sans-serif" font-size="12"
      text-anchor="middle">from bytes</text>
</svg>''';

void main() => runApp(const ExampleApp());

/// A column of pictures, one for each way of giving [FluffySvg] its source.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      // The color `currentColor` reads in every picture below, unless a
      // picture gives its own.
      child: DefaultSvgSettings(
        settings: const SvgSettings(currentColor: Color(0xFF202020)),
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                // From a string; `currentColor` reads the color given.
                FluffySvg.string(
                  _circle,
                  width: 64,
                  height: 64,
                  currentColor: const Color(0xFF0B5FA5),
                ),
                // From an asset declared in pubspec.yaml.
                FluffySvg.asset(
                  'assets/dart.svg',
                  width: 64,
                  height: 64,
                  semanticsLabel: 'Dart logo',
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.square(dimension: 64),
                ),
                // From bytes, such as a response body.
                FluffySvg.memory(Uint8List.fromList(utf8.encode(_badge))),
                // FluffySvg.file(path) reads a file the same way where there are
                // files to read, and FluffySvg.network(url) fetches one.
              ],
            ),
          ),
        ),
      ),
    );
  }
}
