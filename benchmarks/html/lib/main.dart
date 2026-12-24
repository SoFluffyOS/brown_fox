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
  switch (BenchSettings.part) {
    case 'pages':
      for (final MapEntry(key: name, value: file) in _pages.entries) {
        await _time(stage, contestant, name, _page(file));
      }
    case 'memory-chat':
      await _memoryAtRest(stage, '200 comments kept open, 1 KB each', [
        for (var comment = 1; comment <= 200; comment++)
          contestant.view('$_comment<p>Comment $comment.</p>'),
      ]);
    case 'memory-readme':
      await _memoryAtRest(stage, 'One README, 49 KB', [
        contestant.view(_page('junegunn_fzf')),
      ]);
    case final part:
      throw StateError('No part $part.');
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

Future<void> _memoryAtRest(
  BenchStage stage,
  String name,
  List<Widget> views,
) async {
  final empty = await stage.settledMemory();
  await stage.showAll(views);
  record('memory', name, await stage.settledMemory() - empty);
  record('height', name, stage.height);
  await stage.picture('Memory, $name');
}

const String _comment = '''
<h2>Moving the team to the new build system</h2>
<p>Short version: we switch on <strong>Monday the 3rd</strong>, and nobody has to change how they run <code>tests</code>.</p>
<ul>
<li>Builds share a <strong>remote cache</strong>, so a clean checkout takes about <em>four minutes</em> instead of twenty.</li>
<li>The <code>make</code> targets stay, but they call the new tool underneath.</li>
<li>CI posts a link to the <a href="https://example.com/profile">build profile</a> on every pull request.</li>
</ul>
<table>
<tr><th>Week</th><th>What happens</th><th>Owner</th></tr>
<tr><td>1</td><td>Shadow builds, nothing changes for you</td><td>Platform</td></tr>
<tr><td>2</td><td>CI switches over</td><td>Platform</td></tr>
</table>
<blockquote><p>If a build is slower than before, <strong>do not work around it</strong>. Post the profile link and we will look the same day.</p></blockquote>
''';
