// Renders a saved page with the engine into a PNG, for comparing against a
// regular browser. Run through `tool/compare.sh`, which sets the variables:
//   SHOT_HTML  path of the page      SHOT_OUT  PNG to write
//   SHOT_W     viewport width        SHOT_H    viewport height
//   SHOT_FULL  1 to render the whole page height (capped at 8000)
//   SHOT_SETTLE_MS  page time to run timers for at most (default 10000)
//   SHOT_WALL_MS    real time to wait for the page at most (default 5000,
//                   20000 with the network)
//   SHOT_SCROLL_OUT prefix of two more PNGs: the page shown in a view and
//                   scrolled to the bottom as a tab does (`_bottom.png`), and
//                   the whole page painted from the layout that left behind
//                   (`_full.png`, at most SHOT_FULL_CAP px, default 16000)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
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
  'NotoSansDisplay': [
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Regular.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Bold.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-Italic.ttf',
    '/usr/share/fonts/truetype/noto/NotoSansDisplay-BoldItalic.ttf',
  ],
  // Chrome's fallback for Chinese, Japanese and Korean text.
  'NotoSansCJK': ['/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'],
  // Chrome's fallback for symbols the other fonts lack, such as arrows.
  'DejaVuSans': [
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
  ],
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

/// Drives the page's virtual clock until it is idle: no timer or animation
/// frame waiting, nothing in flight, and the layout unchanged a few rounds
/// running. Frames advance 16 ms; with none waiting the clock jumps to the
/// next timer. [virtualCapMs] bounds the page's clock and [wallCapMs] the
/// real time spent, so a page that animates forever still gets its shot.
Future<void> _settle(
  PreviewSession session,
  double width,
  double height, {
  required bool network,
  required int virtualCapMs,
  required int wallCapMs,
}) async {
  const frameMs = 16;
  final wall = Stopwatch()..start();
  var now = 0;
  var quiet = 0;
  var lastShape = '';
  // Real time lets files arrive and pictures decode between rounds.
  final pause = Duration(
    milliseconds: switch (network) {
      true => 50,
      false => 5,
    },
  );
  while (wall.elapsedMilliseconds < wallCapMs) {
    await Future<void>.delayed(pause);
    final runtime = session.runtime;
    final timers = runtime?.timers;
    final next = timers?.nextDue;
    final framesWaiting = timers?.hasFrames ?? false;
    final target = switch ((framesWaiting, next)) {
      (true, _) => now + frameMs,
      (false, final int due) when due > now => due,
      (false, final int _) => now,
      (false, null) => now,
    };
    now = target.clamp(0, virtualCapMs);
    runtime?.tick(Duration(milliseconds: now));
    final document = session.document..pump(width, height);
    final shape =
        '${identityHashCode(document)} ${document.arena.length} '
        '${document.layout.documentHeight} '
        '${document.layout.paragraphs.length}';
    quiet = switch (shape == lastShape) {
      true => quiet + 1,
      false => 0,
    };
    lastShape = shape;
    // Observers are checked every tick but never keep the page busy.
    final timersIdle = !framesWaiting && next == null;
    final clockSpent = now >= virtualCapMs;
    final idle = (timersIdle || clockSpent) && session.isNetworkIdle;
    if (idle && quiet >= 3) return;
  }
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
    final scrollOut = env['SHOT_SCROLL_OUT'];
    PreviewSession? scrolled;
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
          fallbacks: const [
            'NotoSans',
            'NotoEmoji',
            'DejaVuSans',
            'NotoSansCJK',
          ],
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
            'noto sans display': 'NotoSansDisplay',
            'dejavu sans': 'DejaVuSans',
          },
          installed: const {
            'notosans',
            'liberationsans',
            'liberationserif',
            'dejavumono',
            'notosansdisplay',
            'dejavusans',
          },
        ),
      );
      final stopwatch = Stopwatch()..start();
      // The page is styled at the size it is shown at from the start, as
      // in a tab: styled first at another size, a media query that then
      // changes would start transitions a browser never runs.
      session.document.pump(width, height);
      session.reload(File(html).readAsStringSync());
      final parseMs = stopwatch.elapsedMilliseconds;
      await _settle(
        session,
        width,
        height,
        network: network,
        virtualCapMs: int.parse(env['SHOT_SETTLE_MS'] ?? '10000'),
        wallCapMs: int.parse(
          env['SHOT_WALL_MS'] ??
              switch (network) {
                true => '20000',
                false => '5000',
              },
        ),
      );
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
      if (scrollOut == null) {
        session.dispose();
        return;
      }
      scrolled = session;
    });
    if (scrolled case final session? when scrollOut != null) {
      await _scrollShot(tester, session, width, height, scrollOut);
    }
  });
}

/// Shows the page in an [HtmlView] as a browser tab does, scrolls it to the
/// bottom half a screen per frame with no idle time between, so estimates
/// below the view are what each step finds, and writes the bottom view to
/// `[out]_bottom.png` and the whole page, painted from the layout that
/// scrolling built, to `[out]_full.png` (capped by SHOT_FULL_CAP). Disposes
/// [session].
Future<void> _scrollShot(
  WidgetTester tester,
  PreviewSession session,
  double width,
  double height,
  String out,
) async {
  tester.view
    ..physicalSize = ui.Size(width, height)
    ..devicePixelRatio = 1;
  final controller = HtmlViewportController();
  final boundary = GlobalKey();
  final document = session.document;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: boundary,
        // A browser's canvas is white where the page paints nothing.
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: HtmlView(document: document, controller: controller),
        ),
      ),
    ),
  );
  var steps = 0;
  while (controller.scrollY < controller.maxScroll && steps < 2000) {
    controller.scrollBy(height / 2);
    await tester.pump(const Duration(milliseconds: 16));
    steps++;
  }
  // A last correction of the estimates can grow the page under the view.
  for (var settle = 0; settle < 5; settle++) {
    controller.scrollTo(controller.maxScroll);
    await tester.pump(const Duration(milliseconds: 16));
  }
  final render = boundary.currentContext?.findRenderObject();
  if (render is! RenderRepaintBoundary) return;
  final cap = double.parse(Platform.environment['SHOT_FULL_CAP'] ?? '16000');
  await tester.runAsync(() async {
    final bottom = await render.toImage();
    await _writePng(bottom, '${out}_bottom.png');
    final fullHeight = document.layout.documentHeight.clamp(height, cap);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawRect(
        ui.Rect.fromLTWH(0, 0, width, fullHeight),
        ui.Paint()..color = const ui.Color(0xFFFFFFFF),
      );
    HtmlPainter(
      document,
      showScrollbars: false,
    ).paint(canvas, ui.Rect.fromLTWH(0, 0, width, fullHeight));
    final full = await recorder.endRecording().toImage(
      width.round(),
      fullHeight.round(),
    );
    await _writePng(full, '${out}_full.png');
  });
  stdout.writeln(
    'SCROLL steps=$steps scrollY=${controller.scrollY.round()} '
    'docHeight=${document.layout.documentHeight.round()} '
    'complete=${document.layout.deferral.isComplete}',
  );
  await tester.pumpWidget(const SizedBox());
  controller.dispose();
  session.dispose();
  // Timers the page or the view set while frames were pumped run out here.
  await tester.pump(const Duration(seconds: 30));
}

Future<void> _writePng(ui.Image image, String path) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  if (data == null) return;
  File(path).writeAsBytesSync(Uint8List.sublistView(data));
}
