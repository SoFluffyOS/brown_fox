import 'dart:isolate';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/sheet_cache.dart';
import 'package:fluffy_css/src/parsing/stylesheet.dart';
import 'package:fluffy_css/src/parsing/stylesheet_parser.dart';

typedef _Parsed = ({
  StyleSheet sheet,
  AtomTable atoms,
  ({Map<String, int> paths, List<String> anonymous}) layers,
});

/// Parses large stylesheets on an isolate of their own as they arrive, so
/// the isolate that shows the page only adopts them.
///
/// Each sheet gets a short-lived isolate that hands the parsed sheet back
/// as it exits, which moves it without a copy. Its atoms are the worker's
/// own: the first document that reads the sheet takes it through the
/// [SheetCache] with its atoms renamed, a fraction of a parse.
abstract final class SheetParseWorker {
  /// Sheets shorter than this are parsed where they are read: the hop
  /// costs about as much as their parse.
  static const int minimumLength = 32 * 1024;

  /// Whether a sheet of [length] characters is worth the hop.
  static bool shouldParse(int length) => length >= minimumLength;

  /// Parses [css] off this isolate and keeps it in [cache]. Completes with
  /// whether the cache holds it; a sheet the worker could not parse or hand
  /// back is parsed where it is read, as before.
  static Future<bool> parseInto(SheetCache cache, String css) async {
    if (cache.holds(css)) return true;
    // Every block takes at least its two braces.
    final firstBlock = DeclarationBlock.reserveIds(css.length ~/ 2 + 1);
    final _Parsed parsed;
    try {
      parsed = await Isolate.run(
        () => _parse(css, firstBlock),
        debugName: 'sheet parse',
      );
    } on Object {
      return false;
    }
    cache.keepParsed(css, parsed.sheet, parsed.atoms, parsed.layers);
    return cache.holds(css);
  }
}

_Parsed _parse(String css, int firstBlock) {
  DeclarationBlock.startIdsAt(firstBlock);
  final atoms = AtomTable();
  final parser = StyleSheetParser(atoms);
  final sheet = parser.parse(css);
  final layers = parser.lastLayers;
  return (
    sheet: sheet,
    atoms: atoms,
    layers: (
      paths: Map.of(layers.paths),
      anonymous: List.of(layers.anonymous),
    ),
  );
}
