import 'dart:io';

import 'package:bench_harness/bench_harness.dart';
import 'package:flutter/widgets.dart';
import 'package:html_bench/contestants/contestants.dart';
import 'package:html_bench/html_contestant.dart';

const Map<String, String> _pages = {
  'README, 6 KB': 'facebook_react',
  'README, 26 KB': 'BurntSushi_ripgrep',
  'README, 49 KB': 'junegunn_fzf',
};

void main() => BenchStage().run((stage) async {
  final contestant = contestants[BenchSettings.contestant];
  if (contestant == null) {
    throw StateError('No contestant ${BenchSettings.contestant}.');
  }
  introduce(
    label: contestant.label,
    packages: contestant.packages,
    note: contestant.note,
  );
  for (final MapEntry(key: name, value: file) in _pages.entries) {
    await _time(stage, contestant, name, _page(file));
  }
  finish();
});

/// A README as GitHub's parser writes it, without its pictures: loading them
/// would be timed too.
String _page(String name) => File(
  '${BenchSettings.documents}/corpus/$name.cmark.html',
).readAsStringSync().replaceAll(RegExp('<img[^>]*>'), '');

Future<void> _time(
  BenchStage stage,
  HtmlContestant contestant,
  String name,
  String page,
) async {
  const warm = 2;
  final first = <double>[];
  final grown = <double>[];
  final resized = <double>[];
  for (var turn = 0; turn < 17; turn++) {
    final key = UniqueKey();
    // New text each turn, so nothing cached by its text is reused.
    final html = '$page<p>Turn $turn.</p>';
    final view = contestant.view(html, key: key);
    final width = 600.0 + turn;
    await stage.clear();
    final show = await stage.show(view, 700);
    final resize = await stage.show(view, width);
    var grow = 0.0;
    for (var words = 1; words <= 4; words++) {
      final longer = '$html<p>One more line, ${'word ' * words}</p>';
      grow = await stage.show(contestant.view(longer, key: key), width);
    }
    if (turn < warm) continue;
    first.add(show);
    grown.add(grow);
    resized.add(resize);
  }
  record('show', name, median(first));
  record('grow', name, median(grown));
  record('width', name, median(resized));
  await stage.picture(name);
}
