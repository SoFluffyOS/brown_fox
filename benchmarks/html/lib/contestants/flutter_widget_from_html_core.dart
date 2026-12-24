import 'package:flutter/widgets.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:html_bench/html_contestant.dart';

class FlutterWidgetFromHtmlCore extends HtmlContestant {
  const FlutterWidgetFromHtmlCore();

  @override
  String get label => 'flutter_widget_from_html_core';

  @override
  List<String> get packages => const ['flutter_widget_from_html_core'];

  @override
  String get note =>
      'Builds in the same frame (`buildAsync: false`), so its whole work is '
      'timed, and without its cache, so each turn does that work.';

  @override
  Widget view(String html, {Key? key}) =>
      HtmlWidget(html, key: key, buildAsync: false, enableCaching: false);
}
