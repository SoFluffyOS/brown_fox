// ignore_for_file: avoid_print
import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_html/fluffy_html.dart';

void main() {
  final arena = DocumentArena(AtomTable());
  HtmlParser(arena).parse(const StringSourceText('<p>One <b>two</b></p>'));
  print(arena.textContent(0)); // One two
}
