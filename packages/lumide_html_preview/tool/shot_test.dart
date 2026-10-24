// Renders a saved page with the engine into a PNG, for comparing against a
// regular browser. Run through `tool/compare.sh`, which sets the variables:
//   SHOT_HTML  path of the page      SHOT_OUT  PNG to write
//   SHOT_W     viewport width        SHOT_H    viewport height
//   SHOT_FULL  1 to render the whole page height (capped at 8000)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _fontDirs = {
  'NotoSans': [
    '/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-Italic.ttf',
    '/usr/share/fonts/truetype/noto/NotoSans-BoldItalic.ttf',
  ],
  'LiberationSerif': [
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-Italic.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSerif-BoldItalic.ttf',
  ],
  'DejaVuMono': [
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf',
  ],
  'LiberationSans': [
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Italic.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf',
  ],
  'LiberationMono': [
    '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationMono-Bold.ttf',
  ],
  'NotoEmoji': ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf'],
};

Future<void> _loadFonts() async {
  for (final entry in _fontDirs.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
}

/// ` run=x,y` of the first text run a block lays out itself, if any.
String _firstRun(FluffyDocument document, int node) {
  final runs = document.layout.store.runs[node];
  if (runs == null || runs.isEmpty) return '';
  final run = runs.first;
  return ' run=${run.x.toStringAsFixed(1)},${run.y.toStringAsFixed(1)} '
      '${run.width.toStringAsFixed(1)}x${run.height.toStringAsFixed(1)} '
      'base=${run.baseline.toStringAsFixed(1)}';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final html = env['SHOT_HTML'];
  final out = env['SHOT_OUT'];

  testWidgets('render the page', (tester) async {
    if (html == null || out == null) {
      markTestSkipped('SHOT_HTML and SHOT_OUT are not set');
      return;
    }
    final width = double.parse(env['SHOT_W'] ?? '1280');
    var height = double.parse(env['SHOT_H'] ?? '800');
    await tester.runAsync(() async {
      await _loadFonts();
      final host = RecordingPreviewHost();
      final network = env['SHOT_NET'] != '0';
      if (network) HttpOverrides.global = null;
      if (env['SHOT_DEBUG_NET'] == '1') {
        final r = await HttpRemoteFetcher().fetch(
          Uri.parse('https://s.turbifycdn.com/aah/paulgraham/bel-7.gif'),
        );
        stdout.writeln('NETTEST ${r?.status} ${r?.bytes.length}');
      }
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: host,
        entryPath: html,
        remote: switch (network) {
          true => HttpRemoteFetcher(),
          false => null,
        },
        fonts: FontResolver(
          sansSerif: 'LiberationSans',
          systemUi: 'NotoSans',
          serif: 'LiberationSerif',
          monospace: 'DejaVuMono',
          fallbacks: const ['NotoSans', 'NotoEmoji'],
          aliases: const {
            'arial': 'LiberationSans',
            'helvetica': 'LiberationSans',
            'liberation sans': 'LiberationSans',
            'times new roman': 'LiberationSerif',
            'times': 'LiberationSerif',
            'courier new': 'LiberationMono',
            'courier': 'LiberationMono',
            'dejavu sans mono': 'DejaVuMono',
            'noto sans': 'NotoSans',
          },
          installed: const {
            'notosans',
            'liberationsans',
            'liberationserif',
            'dejavumono',
          },
        ),
      );
      final stopwatch = Stopwatch()..start();
      session.reload(File(html).readAsStringSync());
      final parseMs = stopwatch.elapsedMilliseconds;
      session.runtime?.tick(const Duration(milliseconds: 100));
      session.document.pump(width, height);
      // Let images decode and timers run, then lay out again.
      final settleSteps = switch (network) {
        true => 100,
        false => 5,
      };
      var quiet = 0;
      var lastShape = '';
      for (var step = 0; step < settleSteps; step++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        session.runtime?.tick(const Duration(milliseconds: 200));
        final current = session.document..pump(width, height);
        // Network pages settle when nothing changes for a while.
        final shape =
            '${identityHashCode(current)} ${current.arena.length} '
            '${current.layout.documentHeight} '
            '${current.layout.paragraphs.length}';
        quiet = switch (shape == lastShape) {
          true => quiet + 1,
          false => 0,
        };
        lastShape = shape;
        if (network && quiet >= 15) break;
      }
      // A reload while settling swaps the document, so read it afresh.
      final document = session.document;
      final layoutMs = stopwatch.elapsedMilliseconds - parseMs;
      if (env['SHOT_FULL'] == '1') {
        height = document.layout.documentHeight.clamp(height, 8000).toDouble();
        document.pump(width, height);
      }
      final probe = env['SHOT_JS'];
      if (probe != null) session.runtime?.runScript(probe, name: 'probe');
      if (env['SHOT_ROOT'] == '1') {
        final arena = document.arena;
        for (var node = 0; node < arena.length; node++) {
          if (arena.tagAtom[node] != Atoms.html) continue;
          stdout.writeln('ROOT ${arena.attribute(node, Atoms.classAttr)}');
        }
      }
      if (env['SHOT_IMAGES'] == '1') {
        final arena = document.arena;
        for (var node = 0; node < arena.length; node++) {
          if (arena.tagAtom[node] != Atoms.img) continue;
          stdout.writeln(
            'IMG ${arena.attribute(node, Atoms.srcAttr)} '
            'w=${document.layout.width(node)} '
            'loaded=${document.layout.replaced.image(node) != null}',
          );
        }
      }
      final dumpIds = env['SHOT_BOXES'];
      if (dumpIds != null) {
        final wanted = dumpIds.split(',');
        final arena = document.arena;
        for (var node = 0; node < arena.length; node++) {
          if (!arena.isElement(node)) continue;
          final id = arena.attribute(node, Atoms.idAttr) ?? '';
          final tag = arena.atoms.resolve(arena.tagAtom[node]);
          final classes = (arena.attribute(node, Atoms.classAttr) ?? '').split(
            ' ',
          );
          final hit =
              wanted.contains(id) ||
              wanted.contains(tag) ||
              classes.any((name) => wanted.contains('.$name'));
          if (!hit) continue;
          final box = document.layout.borderBoxInDocument(node);
          final intrinsic = document.layout.intrinsic;
          stdout.writeln(
            'BOX $tag#$id.${classes.join('.')} '
            '[${box.left.toStringAsFixed(1)},${box.top.toStringAsFixed(1)} '
            '${box.width.toStringAsFixed(1)}x${box.height.toStringAsFixed(1)}] '
            'min=${intrinsic.minContent(node).round()} '
            'max=${intrinsic.maxContent(node).round()} '
            'scroll=${document.layout.maxScroll(node)}'
            '${_firstRun(document, node)}',
          );
        }
      }
      // Images that only styles name (backgrounds, border images) start
      // loading when first painted, so paint once and give them time.
      final warm = ui.PictureRecorder();
      HtmlPainter(
        document,
      ).paint(ui.Canvas(warm), ui.Rect.fromLTWH(0, 0, width, height));
      warm.endRecording().dispose();
      await Future<void>.delayed(const Duration(milliseconds: 800));
      session.document.pump(width, height);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, width, height),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
      final paintWatch = Stopwatch()..start();
      final painter = HtmlPainter(document, showScrollbars: false)
        ..paint(canvas, ui.Rect.fromLTWH(0, 0, width, height));
      final paintMs = paintWatch.elapsedMilliseconds;
      final picture = recorder.endRecording();
      final image = await picture.toImage(width.round(), height.round());
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File(
        out,
      ).writeAsBytesSync(Uint8List.sublistView(data!.buffer.asUint8List()));
      stdout.writeln(
        'SHOT nodes=${document.arena.length} parse+script=${parseMs}ms '
        'settle=${layoutMs}ms paint=${paintMs}ms '
        'docHeight=${document.layout.documentHeight.round()} '
        'boxes=${painter.boxesPainted} '
        'paragraphs=${document.layout.paragraphs.length}',
      );
      for (final line in host.consoleLines.take(40)) {
        stdout.writeln('CONSOLE $line');
      }
      for (final line in host.reports.take(40)) {
        stdout.writeln('REPORT $line');
      }
      session.dispose();
    });
  });
}
