import 'package:flutter/widgets.dart';

/// A package in the HTML benchmark, set up as its own documentation
/// recommends. A file in `contestants/` is named after the contestant's id.
abstract class HtmlContestant {
  const HtmlContestant();

  /// Its name in the tables.
  String get label;

  /// The packages whose versions belong with the numbers.
  List<String> get packages;

  /// How it is set up, or what it doesn't do itself.
  String get note => '';

  /// Draws [html]. When the page grows it is built again with the longer
  /// text and the same [key].
  Widget view(String html, {Key? key});
}
