import 'package:fluffy_html_view/fluffy_html_view.dart';
import 'package:flutter/widgets.dart';
import 'package:html_bench/html_contestant.dart';

class Fluffy extends HtmlContestant {
  const Fluffy();

  @override
  String get label => 'fluffy_html_view';

  @override
  List<String> get packages => const ['fluffy_html_view'];

  @override
  Widget view(String html, {Key? key}) => FluffyHtml(html, key: key);
}
