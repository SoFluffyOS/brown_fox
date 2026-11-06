// Memory each chat-sized Markdown view keeps once it settled, as a chat
// mounts its replies: the process's resident size, the native heap glibc
// reports in use and has taken, and what the views' recordings and
// documents hold. VIEW_PROBE=1 then lets go of each cache of the documents
// still loaded, and of the views, and prints what each gave back.
//
//   ../../tool/mem_cap.sh flutter test tool/view_memory_test.dart \
//     --dart-define=CHAT=DIR
//
// CHAT is a folder of Markdown messages (*.md); VIEWS how many are mounted
// (default 300).
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:fluffy_markdown/fluffy_markdown.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _sheet = '''
body > :first-child { margin-top: 0; }
body > :last-child { margin-bottom: 0; }
pre { background-color: #2a2a2a; border-radius: 6px; margin: 8px 0; }
code { font-family: "Liberation Mono", monospace; font-size: 13px;
  background-color: rgba(255, 255, 255, 0.08); border-radius: 6px;
  padding: 2px 6px; }
pre code { background-color: transparent; border-radius: 0; padding: 0; }
blockquote { border-left: 3px solid #555; padding: 8px 12px; margin: 8px 0; }
table { border-collapse: collapse; margin: 8px 0; }
th, td { border: 1px solid #444; padding: 6px 12px; }
a { color: #4ea1ff; text-decoration: none; }
h1, h2 { border-bottom: 1px solid #444; padding-bottom: 4px; }
''';

/// glibc's mallinfo2: bytes the native heap has handed out and not freed.
final class _MallInfo2 extends ffi.Struct {
  @ffi.Size()
  external int arena;
  @ffi.Size()
  external int ordblks;
  @ffi.Size()
  external int smblks;
  @ffi.Size()
  external int hblks;
  @ffi.Size()
  external int hblkhd;
  @ffi.Size()
  external int usmblks;
  @ffi.Size()
  external int fsmblks;
  @ffi.Size()
  external int uordblks;
  @ffi.Size()
  external int fordblks;
  @ffi.Size()
  external int keepcost;
}

final _mallinfo2 = ffi.DynamicLibrary.process()
    .lookupFunction<_MallInfo2 Function(), _MallInfo2 Function()>('mallinfo2');

/// Bytes glibc took from the system, in use or not.
int _nativeHeld() {
  final info = _mallinfo2();
  return info.arena + info.hblkhd;
}

int _nativeInUse() {
  final info = _mallinfo2();
  return info.uordblks + info.hblkhd;
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  const chat = String.fromEnvironment('CHAT');
  final views = int.tryParse(Platform.environment['VIEWS'] ?? '') ?? 300;
  testWidgets(
    'memory per view',
    timeout: const Timeout(Duration(minutes: 10)),
    (
      tester,
    ) async {
      if (chat.isEmpty) {
        markTestSkipped('CHAT is not set');
        return;
      }
      await tester.runAsync(() async {
        await _loadFont('Liberation Sans', [
          '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
          '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf',
        ]);
        await _loadFont('Liberation Mono', [
          '/usr/share/fonts/truetype/liberation/LiberationMono-Regular.ttf',
        ]);
      });
      final messages = [
        for (final file
            in Directory(chat).listSync().whereType<File>().toList()
              ..sort((a, b) => a.path.compareTo(b.path)))
          if (file.path.endsWith('.md')) file.readAsStringSync(),
      ];
      Widget page(int shown) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(800, 600)),
          child: DefaultTextStyle(
            style: const TextStyle(
              fontFamily: 'Liberation Sans',
              fontSize: 14,
              color: Color(0xFF000000),
            ),
            child: SingleChildScrollView(
              child: SizedBox(
                width: 600,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < shown; index++)
                      HtmlDocumentView(
                        key: ValueKey(index),
                        html: messages[index % messages.length],
                        format: const MarkdownFormat(),
                        styleSheet: _sheet,
                        slotBuilder: (element) => switch (element.tag) {
                          'pre' => HtmlSlot.block(Text(element.text)),
                          _ => null,
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
      }

      // Every path warmed first, so what grows is the views.
      await tester.pumpWidget(page(30));
      await settle();
      await tester.pumpWidget(page(0));
      await settle();
      final nativeBefore = _nativeInUse();
      final heldBefore = _nativeHeld();
      final rssBefore = ProcessInfo.currentRss;
      await tester.pumpWidget(page(views));
      await tester.pump();
      final nativeMounted = _nativeInUse();
      final rssMounted = ProcessInfo.currentRss;
      var mountedParagraphs = 0;
      var mountedLoaded = 0;
      for (final render in tester.renderObjectList<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      )) {
        if (!render.source.isLoaded) continue;
        mountedLoaded++;
        mountedParagraphs += render.document.layout.paragraphs.length;
      }
      await settle();
      final rssAfter = ProcessInfo.currentRss;
      final nativeAfter = _nativeInUse();
      final heldAfter = _nativeHeld();
      var recorded = 0;
      var loaded = 0;
      var paragraphs = 0;
      var pictures = 0;
      for (final render in tester.renderObjectList<RenderHtmlDocument>(
        find.byType(HtmlDocumentView),
      )) {
        recorded += render.recordedBytes;
        if (render.source.isLoaded) {
          loaded++;
          paragraphs += render.document.layout.paragraphs.length;
          pictures += render.document.layout.pictures.length;
        }
      }
      String kb(int bytes) => (bytes / 1024 / views).toStringAsFixed(1);
      stdout.writeln(
        'MEM mounted rss=${kb(rssMounted - rssBefore)}KB '
        'native=${kb(nativeMounted - nativeBefore)}KB loaded=$mountedLoaded '
        'paragraphs=$mountedParagraphs',
      );
      stdout.writeln(
        'MEM views=$views rss=${kb(rssAfter - rssBefore)}KB '
        'native=${kb(nativeAfter - nativeBefore)}KB '
        'held=${kb(heldAfter - heldBefore)}KB '
        'recorded=${kb(recorded)}KB loaded=$loaded '
        'paragraphs=$paragraphs pictures=$pictures (per view)',
      );
      if (Platform.environment['VIEW_PROBE'] == '1') {
        final renders = tester
            .renderObjectList<RenderHtmlDocument>(find.byType(HtmlDocumentView))
            .where((render) => render.source.isLoaded)
            .toList();
        var last = _nativeInUse();
        void step(String name, void Function(LayoutEngine engine) drop) {
          for (final render in renders) {
            drop(render.document.layout);
          }
          final now = _nativeInUse();
          stdout.writeln('MEM drop $name ${kb(last - now)}KB');
          last = now;
        }

        step('paragraphs', (engine) => engine.paragraphs.clear());
        step('pictures', (engine) => engine.pictures.clear());
        step('shadows', (engine) => engine.shadowPictures.clear());
        await tester.pumpWidget(page(0));
        await settle();
        final gone = _nativeInUse();
        stdout.writeln('MEM drop views ${kb(last - gone)}KB');
      }
    },
  );
}
