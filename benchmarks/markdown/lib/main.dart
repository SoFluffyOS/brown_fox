import 'package:bench_harness/bench_harness.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown_bench/accuracy.dart';
import 'package:markdown_bench/contestants/contestants.dart';
import 'package:markdown_bench/documents.dart';
import 'package:markdown_bench/markdown_contestant.dart';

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
    case 'show':
      await _show(stage, contestant);
    case 'stream-short':
      await _stream(stage, contestant, '7 KB reply', replyOf(6000));
    case 'stream-long':
      await _stream(stage, contestant, '24 KB reply', replyOf(24000));
    case 'parse':
      _parse(contestant);
    case 'accuracy':
      recordAccuracy(contestant);
    case 'memory-chat':
      await _memoryAtRest(stage, '200 chat messages kept open, 1 KB each', [
        for (var message = 1; message <= 200; message++)
          contestant.view('${replyOf(1)}Message $message.'),
      ]);
    case 'memory-readme':
      await _memoryAtRest(stage, 'One README, 49 KB', [
        contestant.view(readme('junegunn_fzf')),
      ]);
    case 'memory-stream':
      await _memoryOfStream(stage, contestant);
    case final part:
      throw StateError('No part $part.');
  }
  finish();
});

Future<void> _show(BenchStage stage, MarkdownContestant contestant) async {
  final documents = {
    'Chat message, 1 KB': replyOf(1),
    'README, 5 KB': readme('facebook_react'),
    'README, 21 KB': readme('BurntSushi_ripgrep'),
    'Long reply, 24 KB': replyOf(24000),
  };
  const warm = 2;
  for (final MapEntry(key: name, value: markdown) in documents.entries) {
    final first = <double>[];
    final resized = <double>[];
    for (var turn = 0; turn < 17; turn++) {
      final key = UniqueKey();
      // New text each turn, so nothing cached by its text is reused.
      final view = contestant.view('$markdown\n\nTurn $turn.', key: key);
      await stage.clear();
      final show = await stage.show(view, 700);
      final resize = await stage.show(view, 600.0 + turn);
      if (turn < warm) continue;
      first.add(show);
      resized.add(resize);
    }
    record('show', name, median(first));
    record('width', name, median(resized));
    await stage.picture(name);
  }
}

Future<void> _stream(
  BenchStage stage,
  MarkdownContestant contestant,
  String name,
  String reply,
) async {
  final key = UniqueKey();
  final frames = <double>[];
  for (final end in wordEnds(reply)) {
    final view = contestant.view(reply.substring(0, end), key: key);
    frames.add(await stage.show(view, 700, rest: false));
  }
  record('stream', name, mean(frames));
  record('stream', '$name, slowest 1% of words', quantile(frames, .99));
}

void _parse(MarkdownContestant contestant) {
  final documents = {
    'Chat message, 1 KB': (replyOf(1), 100),
    'README, 22 KB': (readme('ohmyzsh_ohmyzsh'), 5),
    'Long document, 200 KB': (replyOf(200000), 1),
  };
  for (final MapEntry(key: name, value: (markdown, repeat))
      in documents.entries) {
    final millis = bestMillis(
      () => contestant.parse(markdown),
      repeat: repeat,
    );
    record('parse', name, millis);
  }

  final reply = replyOf(24000);
  final words = [
    for (final end in wordEnds(reply)) reply.substring(0, end),
  ];
  var millis = double.infinity;
  for (var run = 0; run < 3; run++) {
    final update = contestant.startStream();
    final clock = Stopwatch()..start();
    words.forEach(update);
    final perWord = clock.elapsedMicroseconds / 1000 / words.length;
    if (perWord < millis) millis = perWord;
  }
  record('parse', 'Each word of a 24 KB reply', millis);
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

Future<void> _memoryOfStream(
  BenchStage stage,
  MarkdownContestant contestant,
) async {
  final empty = await stage.settledMemory();
  final key = UniqueKey();
  final reply = replyOf(24000);
  var most = 0;
  for (final end in wordEnds(reply)) {
    final view = contestant.view(reply.substring(0, end), key: key);
    await stage.show(view, 700);
    final now = processMemory();
    if (now > most) most = now;
  }
  record(
    'memory',
    'The most while a 24 KB reply streams in',
    most / 1e6 - empty,
  );
}
