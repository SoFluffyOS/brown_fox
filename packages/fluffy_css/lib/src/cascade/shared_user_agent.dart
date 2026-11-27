import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/svg_user_agent_sheet.dart';
import 'package:fluffy_css/src/cascade/user_agent_stylesheet.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';

/// The user-agent and quirks sheets, parsed once for the process against the
/// shared atom table. A document whose atoms were copied from that table
/// afterwards uses them as they are instead of parsing a few hundred rules
/// again.
final class SharedUserAgent {
  SharedUserAgent._(
    this.parser,
    this.userAgentText,
    this.quirksText,
    this.userAgent,
    this.quirks,
    this.atomCount,
  );

  static SharedUserAgent? _instance;
  static SharedUserAgent? _svg;

  /// The sheets of HTML pages, parsed on first use.
  static SharedUserAgent get instance => _instance ??= _parse(
    StyleSheetParser.new,
    userAgentCss,
    quirksCss,
  );

  /// The sheet of SVG documents shown on their own, [svgUserAgentCss] as
  /// [StyleSheetParser.svg] reads it, made on first use without reading it
  /// (see [svgUserAgentSheet]). It has no quirks.
  static SharedUserAgent get svg => _svg ??= _svgSheets();

  static SharedUserAgent _svgSheets() {
    final userAgent = svgUserAgentSheet(AtomTable.shared);
    AtomTable.shared.intern('optgroup');
    return SharedUserAgent._(
      StyleSheetParser.svg,
      svgUserAgentCss,
      '',
      userAgent,
      const StyleSheet(rules: [], imports: [], hasSiblingCombinators: false),
      AtomTable.shared.length,
    );
  }

  static SharedUserAgent _parse(
    StyleSheetParser Function(AtomTable atoms) parser,
    String userAgentText,
    String quirksText,
  ) {
    final reader = parser(AtomTable.shared);
    final userAgent = reader.parse(userAgentText);
    final quirks = reader.parse(
      quirksText,
      firstOrder: userAgent.rules.length,
    );
    // The index of the user-agent rules files `:disabled` under this tag,
    // so every document names it alike and shares one index.
    AtomTable.shared.intern('optgroup');
    return SharedUserAgent._(
      parser,
      userAgentText,
      quirksText,
      userAgent,
      quirks,
      AtomTable.shared.length,
    );
  }

  /// Makes the parser these sheets were read with, for other atoms.
  final StyleSheetParser Function(AtomTable atoms) parser;

  /// The text of [userAgent] and [quirks], for a document whose atoms
  /// cannot use them as they are.
  final String userAgentText;
  final String quirksText;

  final StyleSheet userAgent;
  final StyleSheet quirks;

  /// How many atoms the shared table held once the sheets were parsed.
  final int atomCount;

  /// Whether [atoms] can use these sheets: it was copied after they were
  /// parsed.
  bool fits(AtomTable atoms) => atoms.hasPrefixOf(AtomTable.shared, atomCount);
}

/// An atom table for a new document: a copy of the shared one that already
/// holds what the user-agent sheet names.
AtomTable documentAtoms() {
  SharedUserAgent.instance;
  return AtomTable.fromShared();
}

/// An atom table for a new SVG document shown on its own: a copy of the
/// shared one that already holds what the SVG user-agent sheet names.
AtomTable svgDocumentAtoms() {
  SharedUserAgent.svg;
  return AtomTable.fromShared();
}
