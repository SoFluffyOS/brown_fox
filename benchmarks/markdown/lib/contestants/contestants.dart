import 'package:markdown_bench/contestants/fluffy.dart';
import 'package:markdown_bench/contestants/flutter_markdown_plus.dart';
import 'package:markdown_bench/contestants/turns.dart';
import 'package:markdown_bench/markdown_contestant.dart';

/// Every contestant by its id, the name of its file.
const Map<String, MarkdownContestant> contestants = {
  'fluffy': Fluffy(),
  'flutter_markdown_plus': FlutterMarkdownPlus(),
  'turns': Turns(),
};
