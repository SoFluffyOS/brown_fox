import 'package:html_bench/contestants/fluffy.dart';
import 'package:html_bench/contestants/flutter_widget_from_html_core.dart';
import 'package:html_bench/html_contestant.dart';

/// Every contestant by its id, the name of its file.
const Map<String, HtmlContestant> contestants = {
  'fluffy': Fluffy(),
  'flutter_widget_from_html_core': FlutterWidgetFromHtmlCore(),
};
