import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/cascade/user_agent_stylesheet.dart';
import 'package:fluffy_css/src/parsing/parsing.dart';

/// The user-agent and quirks sheets, parsed once for the process against the
/// shared atom table. A document whose atoms were copied from that table
/// afterwards uses them as they are instead of parsing a few hundred rules
/// again.
final class SharedUserAgent {
  SharedUserAgent._(this.userAgent, this.quirks, this.atomCount);

  static SharedUserAgent? _instance;

  /// Parses the sheets on first use.
  static SharedUserAgent get instance => _instance ??= _parse();

  static SharedUserAgent _parse() {
    final parser = StyleSheetParser(AtomTable.shared);
    final userAgent = parser.parse(userAgentCss);
    final quirks = parser.parse(quirksCss, firstOrder: userAgent.rules.length);
    // The index of the user-agent rules files `:disabled` under this tag,
    // so every document names it alike and shares one index.
    AtomTable.shared.intern('optgroup');
    return SharedUserAgent._(userAgent, quirks, AtomTable.shared.length);
  }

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
