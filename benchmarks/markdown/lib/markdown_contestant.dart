import 'package:flutter/widgets.dart';

/// A package, or packages used together, in the Markdown benchmark.
///
/// Set it up as its own documentation recommends. A file in `contestants/`
/// is named after the contestant's id.
abstract class MarkdownContestant {
  const MarkdownContestant();

  /// Its name in the tables.
  String get label;

  /// The packages whose versions belong with the numbers.
  List<String> get packages;

  /// How it is set up, or what it doesn't do itself.
  String get note => '';

  /// Parses [markdown] from nothing, all of it.
  void parse(String markdown);

  /// Starts a reply that streams in: the function returned is called with
  /// the whole text so far after each word.
  void Function(String soFar) startStream();

  /// Draws [markdown]. For a stream it is built again with the longer text
  /// and the same [key].
  Widget view(String markdown, {Key? key});

  /// [markdown] as HTML, to compare with what the reference parser writes;
  /// [gfm] turns GitHub's extensions on.
  String html(String markdown, {required bool gfm});
}
