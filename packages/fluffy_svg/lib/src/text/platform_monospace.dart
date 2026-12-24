import 'package:flutter/foundation.dart';

/// The family `monospace` stands for on this platform, as in Chrome. Apple's
/// systems and Windows have no font of that name, so the text engine would
/// set it in its default font; the others know the name themselves.
String get platformMonospace => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => 'Menlo',
  TargetPlatform.windows => 'Consolas',
  _ => 'monospace',
};
