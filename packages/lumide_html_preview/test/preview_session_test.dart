import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:path/path.dart' as p;

final class _RecordingClipboard implements ClipboardAccess {
  @override
  Future<void> writeText(String text) async {}

  @override
  Future<String?> readText({required bool userGesture}) async => null;
}

void main() {
  late Directory directory;
  late FileSystemSources sources;
  late RecordingPreviewHost host;
  late String entry;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fluffy_preview');
    sources = FileSystemSources();
    host = RecordingPreviewHost();
    entry = p.join(directory.path, 'index.html');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  String inDirectory(String name) => p.join(directory.path, name);

  void write(String name, String content) {
    final file = File(p.join(directory.path, name));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(content);
  }

  PreviewSession session({List<ScriptExtension> extensions = const []}) =>
      PreviewSession(
        sources: sources,
        host: host,
        entryPath: entry,
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        extensions: extensions,
      );

  PreviewSession withExtras() =>
      session(extensions: const [PageExtrasExtension()]);

  void load(PreviewSession preview, String html) {
    preview.reload(html);
    preview.document.pump(400, 300);
  }

  group('loading', () {
    test('linked styles, scripts and the title', () {
      write('app.css', 'p { color: #112233; width: 77px }');
      write(
        'app.js',
        'document.getElementById("p").textContent = "from script"; console.log("loaded", 1);',
      );
      final preview = session();
      load(
        preview,
        '<html><head><title>My Page</title><link rel="stylesheet" href="app.css"></head>'
        '<body><p id="p">x</p><script src="app.js"></script></body></html>',
      );
      final document = preview.document;
      final node = document.byId('p');
      expect(document.arena.textContent(node), 'from script');
      expect(document.styles.styleOf(node).color, 0xFF112233);
      expect(preview.title, 'My Page');
      expect(host.consoleLines, ['loaded 1']);
      expect(
        preview.dependencies,
        containsAll([entry, inDirectory('app.css'), inDirectory('app.js')]),
      );
      preview.dispose();
    });

    test('a picture with alt text and no source is its icon and its text, '
        'and its width and height read what is rendered', () {
      final preview = session();
      load(
        preview,
        '<!DOCTYPE html><html><body><img id="a" alt="i" width="10" height="20">'
        '<span id="w" style="display: inline-block">i</span>'
        '<img id="b" alt="" width="10" height="20">'
        '<img id="c" width="10"><img id="d"></body></html>',
      );
      final document = preview.document;
      final text = document.boxOf('w').width;
      expect(document.boxOf('a').width, 16 + text);
      expect(document.boxOf('b').width, 10);
      preview.runtime?.runScript(
        'document.getElementById("w").textContent = ["a", "b", "c", "d"]'
        '.map(id => document.getElementById(id))'
        '.map(e => e.width + "x" + e.height).join(" ");',
      );
      final read = document.arena.textContent(document.byId('w'));
      final shown = document.boxOf('a');
      expect(
        read,
        '${shown.width.round()}x${shown.height.round()} 10x20 10x0 0x0',
      );
      preview.dispose();
    });

    test('a preloaded sheet its onload turns into a stylesheet applies, as '
        'pages load their sheets late', () async {
      write('late.css', 'p { color: #445566 }');
      final preview = session();
      load(
        preview,
        '<html><head><link rel="preload" as="style" href="late.css" '
        'onload="this.onload=null;this.rel=\'stylesheet\'"></head>'
        '<body><p id="p">x</p></body></html>',
      );
      preview.runtime?.tick(const Duration(milliseconds: 16));
      // The sheets are read again in a microtask after the change.
      await Future<void>.delayed(Duration.zero);
      final document = preview.document..pump(400, 300);
      expect(document.styles.styleOf(document.byId('p')).color, 0xFF445566);
      preview.dispose();
    });

    test('unsaved editor buffers win over the disk', () {
      write('app.css', 'p { color: red }');
      sources.buffers[inDirectory('app.css')] = 'p { color: blue }';
      final preview = session();
      load(preview, '<link rel="stylesheet" href="app.css"><p id="p">x</p>');
      expect(
        preview.document.styles.styleOf(preview.document.byId('p')).color,
        0xFF0000FF,
      );
      preview.dispose();
    });

    test('missing files are skipped without crashing', () {
      final preview = session();
      load(
        preview,
        '<link rel="stylesheet" href="nope.css"><script src="nope.js"></script><p id="p">x</p>',
      );
      expect(preview.document.byId('p'), isNot(DocumentArena.noNode));
      expect(
        host.reports.any((message) => message.contains('nope.js')),
        isTrue,
      );
      preview.dispose();
    });

    test('script errors are reported to the host', () {
      final preview = session();
      load(preview, '<script>undefinedFunction();</script><p id="p">x</p>');
      expect(host.reports.single, contains('undefinedFunction'));
      preview.dispose();
    });

    test('reload keeps the scroll position and replaces the page', () {
      final preview = session();
      load(preview, '<div style="height:2000px"></div>');
      preview.controller.updateExtent(2000, 300);
      preview.controller.scrollTo(500);
      preview.reload('<div style="height:3000px"></div>');
      preview.document.pump(400, 300);
      preview.controller.updateExtent(3000, 300);
      expect(preview.controller.scrollY, 500);
      preview.dispose();
    });

    test('data: and local images decode and size the page', () async {
      const pixel =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      final preview = session();
      load(
        preview,
        '<img id="i" src="data:image/png;base64,$pixel" style="display:block">',
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      preview.document.pump(400, 300);
      expect(preview.document.layout.width(preview.document.byId('i')), 1);
      preview.dispose();
    });
  });

  group('navigation and fetch', () {
    test(
      'links to local pages replace the page, external ones go to the host',
      () {
        write('other.html', '<title>Other</title><p id="o">other</p>');
        final preview = session();
        load(
          preview,
          '<a id="a" href="other.html">go</a><a id="b" href="https://example.com/x">ext</a>',
        );
        final interaction = InteractionController(preview.document);
        preview.attachInteraction(interaction);
        interaction.onNavigate?.call('https://example.com/x');
        expect(host.opened, ['https://example.com/x']);
        interaction.onNavigate?.call('other.html');
        expect(preview.title, 'Other');
        expect(preview.entryPath, inDirectory('other.html'));
        preview.dispose();
      },
    );

    test('fetch reads local files relative to the page', () async {
      write('data.json', '{"n": 42}');
      final preview = session();
      load(
        preview,
        '<script>fetch("data.json").then(r => r.json()).then(d => window.n = d.n);</script>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(preview.runtime?.vm.globalObject.lookup('n'), 42);
      preview.dispose();
    });

    test('the page is network idle once its fetches are answered', () async {
      write('data.json', '{"n": 1}');
      final preview = session();
      load(preview, '<script>fetch("data.json");</script>');
      expect(preview.isNetworkIdle, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(preview.isNetworkIdle, isTrue);
      preview.dispose();
    });

    test('fetch of a missing file is a 404', () async {
      final preview = session();
      load(
        preview,
        '<script>fetch("gone.json").then(r => window.status = r.status + ":" + r.ok);</script>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(preview.runtime?.vm.globalObject.lookup('status'), '404:false');
      preview.dispose();
    });
  });

  group('inspector', () {
    test(
      'cursor offsets highlight elements and picks report their source offset',
      () {
        const html = '<div id="a"><p id="p">hello</p></div>';
        final preview = session();
        load(preview, html);
        preview.highlightSourceOffset(html.indexOf('hello'));
        expect(preview.highlightNode, preview.document.byId('p'));
        int? jumped;
        preview.onJumpToSource = (offset) => jumped = offset;
        preview.inspectNode(preview.document.byId('a'));
        expect(jumped, 0);
        preview.dispose();
      },
    );
  });

  group('clipboard', () {
    test('pages reach the session\'s clipboard access', () {
      final preview = withExtras();
      final access = _RecordingClipboard();
      preview.clipboardAccess = access;
      load(preview, '<p>x</p><script>window.here = 1;</script>');
      expect(
        preview.runtime?.hostServices.clipboard,
        same(access),
      );
      preview.dispose();
    });

    test('the system clipboard is the default', () {
      final preview = withExtras();
      load(preview, '<p>x</p><script>window.here = 1;</script>');
      expect(
        preview.runtime?.hostServices.clipboard,
        isA<PlatformClipboardAccess>(),
      );
      preview.dispose();
    });

    test('without the page extras a page has no async clipboard', () {
      final preview = session();
      load(
        preview,
        '<p>x</p><script>console.log("clipboard" in navigator)</script>',
      );
      expect(host.consoleLines, ['false']);
      preview.dispose();
    });
  });

  group('interactive pages', () {
    testWidgets('a counter app updates on click', (tester) async {
      final preview = session();
      load(
        preview,
        '<html><body><div id="n">0</div><button id="inc" style="display:block;width:100px;height:30px">+</button>'
        '<script>let c = 0; document.getElementById("inc").addEventListener("click", () => { c++; document.getElementById("n").textContent = c; });</script></body></html>',
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: HtmlPreviewView(session: preview),
            ),
          ),
        ),
      );
      final button = preview.document.layout.borderBoxInDocument(
        preview.document.byId('inc'),
      );
      await tester.tapAt(Offset(button.left + 5, button.top + 5));
      await tester.tapAt(Offset(button.left + 5, button.top + 5));
      await tester.pump();
      expect(
        preview.document.arena.textContent(preview.document.byId('n')),
        '2',
      );
      preview.dispose();
    });

    testWidgets('the view hands pinches and swipes to its host', (
      tester,
    ) async {
      final preview = session();
      load(preview, '<div style="height:2000px"></div>');
      final scales = <double>[];
      final swipes = <PageSwipe>[];
      var ends = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: HtmlPreviewView(
                session: preview,
                onPinch: scales.add,
                onPinchEnd: () => ends++,
                onSwipe: swipes.add,
              ),
            ),
          ),
        ),
      );
      final pointer = TestPointer(1, PointerDeviceKind.trackpad);
      const at = Offset(100, 100);
      await tester.sendEventToBinding(pointer.panZoomStart(at));
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(
          at,
          scale: 1.3,
          timeStamp: const Duration(milliseconds: 16),
        ),
      );
      await tester.sendEventToBinding(
        pointer.panZoomEnd(timeStamp: const Duration(milliseconds: 32)),
      );
      expect(scales, [1.3]);
      expect(ends, 1);

      await tester.sendEventToBinding(pointer.panZoomStart(at));
      for (var step = 1; step <= 4; step++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(
            at,
            pan: Offset(40.0 * step, 0),
            timeStamp: Duration(seconds: step),
          ),
        );
      }
      await tester.sendEventToBinding(
        pointer.panZoomEnd(timeStamp: const Duration(seconds: 5)),
      );
      expect(swipes, [PageSwipe.right]);
      await tester.pumpAndSettle();
      preview.dispose();
    });

    testWidgets('timers drive animation while the view is mounted', (
      tester,
    ) async {
      final preview = session();
      load(
        preview,
        '<html><body><div id="n">0</div><script>let i = 0; setInterval(() => { i++; document.getElementById("n").textContent = i; }, 50);</script></body></html>',
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 400,
            height: 300,
            child: HtmlPreviewView(session: preview),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
      final value = int.parse(
        preview.document.arena.textContent(preview.document.byId('n')),
      );
      expect(value, greaterThanOrEqualTo(2));
      await tester.pumpWidget(const SizedBox());
      preview.dispose();
    });
  });

  group('web fonts', () {
    const system =
        '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf';

    test('an @font-face file loads under a namespaced family', () async {
      final font = File(system);
      if (!font.existsSync()) {
        markTestSkipped('no system font to use');
        return;
      }
      write('mine.ttf', '');
      File(p.join(directory.path, 'mine.ttf')).writeAsBytesSync(
        font.readAsBytesSync(),
      );
      final fonts = FontResolver(
        sansSerif: 'Ahem',
        monospace: 'Ahem',
        serif: 'Ahem',
      );
      final preview = PreviewSession(
        sources: sources,
        host: host,
        entryPath: entry,
        fonts: fonts,
      );
      load(
        preview,
        '<html><head><style>@font-face { font-family: "My Face"; src: url(mine.ttf) format("truetype") } '
        'p { font-family: "My Face", sans-serif }</style></head><body><p id="p">hello</p></body></html>',
      );
      expect(fonts.resolve('"My Face"').family, 'My Face');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final family = fonts.resolve('My Face').family;
      expect(family, startsWith('fx'));
      expect(family, endsWith('_My Face'));
      preview.dispose();
    });

    test('a WOFF2 @font-face is unpacked and registered', () async {
      File(p.join(directory.path, 'face.woff2')).writeAsBytesSync(
        File('test/fixtures/inter-cyrillic.woff2').readAsBytesSync(),
      );
      final fonts = FontResolver(sansSerif: 'Ahem');
      final preview = PreviewSession(
        sources: sources,
        host: host,
        entryPath: entry,
        fonts: fonts,
      );
      load(
        preview,
        '<html><head><style>@font-face { font-family: Packed; '
        'src: url(face.woff2) format("woff2") } p { font-family: Packed }'
        '</style></head><body><p>x</p></body></html>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(fonts.resolve('Packed').family, startsWith('fx'));
      preview.dispose();
    });

    test('a font that cannot be read leaves the name alone', () async {
      final fonts = FontResolver(sansSerif: 'Ahem');
      final preview = PreviewSession(
        sources: sources,
        host: host,
        entryPath: entry,
        fonts: fonts,
      );
      load(
        preview,
        '<html><head><style>@font-face { font-family: Gone; src: url(missing.ttf) }</style></head><body>x</body></html>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(fonts.resolve('Gone').family, 'Gone');
      preview.dispose();
    });
  });

  group('dark mode', () {
    int colorOf(PreviewSession preview, String id) =>
        preview.document.layout.styles.styleOf(preview.document.byId(id)).color;

    test('an unstyled page shows light text once the session is dark', () {
      final preview = session();
      load(preview, '<p id="p">plain</p>');
      expect(colorOf(preview, 'p'), 0xFF000000);

      var changes = 0;
      preview.document.addListener(() => changes++);
      preview.setDark(value: true);
      preview.document.pump(400, 300);
      expect(preview.isDark, isTrue);
      expect(changes, 1);
      expect(colorOf(preview, 'p'), 0xFFFFFFFF);
      expect(preview.document.styles.environment.prefersDark, isTrue);
      expect(preview.document.styles.environment.width, 400);
      preview.dispose();
    });

    test('the next page loads dark and a dark page switches', () {
      final preview = session()..setDark(value: true);
      load(
        preview,
        '<style>p { color: black } @media (prefers-color-scheme: dark) '
        '{ p { color: white } }</style><p id="p">x</p><span id="s">y</span>',
      );
      expect(colorOf(preview, 'p'), 0xFFFFFFFF);
      expect(colorOf(preview, 's'), 0xFFFFFFFF);

      preview.setDark(value: false);
      preview.document.pump(400, 300);
      expect(colorOf(preview, 'p'), 0xFF000000);
      expect(colorOf(preview, 's'), 0xFF000000);
      preview.dispose();
    });

    test('a page with a light background or color-scheme keeps dark text', () {
      final preview = session()..setDark(value: true);
      load(preview, '<body style="background: white"><p id="p">plain</p>');
      expect(colorOf(preview, 'p'), 0xFF000000);
      load(
        preview,
        '<style>:root { color-scheme: light }</style><p id="p">plain</p>',
      );
      expect(colorOf(preview, 'p'), 0xFF000000);
      load(
        preview,
        '<meta name="color-scheme" content="light"><p id="p">x</p>',
      );
      expect(colorOf(preview, 'p'), 0xFF000000);
      load(preview, '<p id="p">plain</p>');
      expect(colorOf(preview, 'p'), 0xFFFFFFFF);
      preview.dispose();
    });

    test('the host picks the canvas under a plain dark page', () {
      final preview = session();
      load(preview, '<p id="p">plain</p>');
      expect(preview.document.styles.canvasColor, 0);

      preview.setDark(value: true);
      expect(preview.document.styles.canvasColor, 0xFF121212);

      const surface = Color(0xFF23272E);
      preview.setDark(value: true, canvas: surface);
      expect(preview.document.styles.canvasColor, 0xFF23272E);

      load(preview, '<p id="p">next</p>');
      expect(preview.document.styles.canvasColor, 0xFF23272E);

      load(preview, '<body style="background: white"><p id="p">x</p>');
      expect(preview.document.styles.canvasColor, 0);

      preview.setDark(value: false, canvas: surface);
      load(preview, '<p id="p">plain</p>');
      expect(preview.document.styles.canvasColor, 0);
      preview.dispose();
    });

    test('a page that is light stays light as the session turns dark', () {
      final preview = session();
      load(preview, '<body style="background: white"><p id="p">plain</p>');
      preview.setDark(value: true);
      preview.document.pump(400, 300);
      expect(colorOf(preview, 'p'), 0xFF000000);
      preview.dispose();
    });

    test('a browser can tell pages it prefers dark and keep their colours', () {
      final preview = session()..setDark(value: true, darkDefaults: false);
      load(
        preview,
        '<style>@media (prefers-color-scheme: dark) { #q { color: white } }'
        '</style><p id="p">plain</p><p id="q">queried</p>',
      );
      expect(preview.isDark, isTrue);
      expect(preview.darkDefaults, isFalse);
      expect(preview.document.styles.environment.prefersDark, isTrue);
      expect(preview.document.styles.environment.darkDefaults, isFalse);
      expect(colorOf(preview, 'p'), 0xFF000000);
      expect(colorOf(preview, 'q'), 0xFFFFFFFF);

      preview.setDark(value: false, darkDefaults: false);
      preview.document.pump(400, 300);
      expect(colorOf(preview, 'q'), 0xFF000000);
      preview.dispose();
    });

    test('matchMedia follows the colour scheme and fires change once', () {
      final preview = session();
      load(
        preview,
        '<p id="p">x</p><script>'
        'const dark = matchMedia("(prefers-color-scheme: dark)");'
        'console.log("start", dark.matches);'
        'dark.addEventListener("change", e => console.log("change", e.matches, dark.matches));'
        '</script>',
      );
      expect(host.consoleLines, ['start false']);
      final runtime = preview.runtime;
      expect(runtime, isNotNull);
      expect(runtime?.needsFrame, isFalse);

      preview.setDark(value: true, darkDefaults: false);
      expect(host.consoleLines, ['start false'], reason: 'not inside setDark');
      expect(runtime?.needsFrame, isTrue);
      runtime?.tick(const Duration(milliseconds: 16));
      expect(host.consoleLines, ['start false', 'change true true']);
      expect(runtime?.needsFrame, isFalse);
      runtime?.tick(const Duration(milliseconds: 32));
      expect(host.consoleLines, hasLength(2));

      preview.setDark(value: false, darkDefaults: false);
      runtime?.tick(const Duration(milliseconds: 48));
      expect(host.consoleLines.last, 'change false false');
      preview.dispose();
    });
  });

  group('scroll containers', () {
    test('scripts read and set the scroll position of a box', () {
      final preview = session();
      load(
        preview,
        '<html><body style="margin:0"><div id="b" style="width:100px;height:50px;overflow:auto">'
        '<div style="height:200px"></div></div>'
        '<script>const b = document.getElementById("b");'
        'console.log(b.scrollHeight, b.clientHeight, b.scrollTop);'
        'b.scrollTop = 60; console.log(b.scrollTop);'
        'b.scrollBy(0, 500); console.log(b.scrollTop);'
        'b.scrollTo({top: 10}); console.log(b.scrollTop);</script></body></html>',
      );
      expect(host.consoleLines, ['200 50 0', '60', '150', '10']);
      expect(
        preview.document.layout.scrollOf(preview.document.byId('b')).dy,
        10,
      );
    });
  });

  group('fullscreen', () {
    test('pages see support only when the host gives it', () {
      final preview = withExtras();
      load(
        preview,
        '<p>x</p><script>console.log(document.fullscreenEnabled)</script>',
      );
      expect(host.consoleLines, ['false']);
      preview.dispose();

      host.consoleLines.clear();
      final capable = withExtras()..onFullscreen = (on) async => true;
      load(
        capable,
        '<p>x</p><script>console.log(document.fullscreenEnabled)</script>',
      );
      expect(host.consoleLines, ['true']);
      capable.dispose();
    });

    test(
      'a request goes to the host and Esc from the host tells the page',
      () async {
        final calls = <bool>[];
        final preview = withExtras()
          ..onFullscreen = (on) async {
            calls.add(on);
            return true;
          };
        load(
          preview,
          '<div id="v">video</div><script>'
          'document.addEventListener("fullscreenchange", () =>'
          ' console.log("change", String(document.fullscreenElement && document.fullscreenElement.id)));'
          '</script>',
        );
        final runtime = preview.runtime;
        expect(runtime, isNotNull);
        runtime?.window.noteActivation();
        runtime?.runScript('document.getElementById("v").requestFullscreen()');
        await Future<void>.delayed(Duration.zero);
        runtime?.tick(const Duration(milliseconds: 16));
        expect(calls, [true]);
        expect(host.consoleLines, ['change v']);
        expect(
          preview.document.arena.stateFlags[preview.document.byId('v')] &
              StateFlags.fullscreen,
          isNot(0),
        );

        preview.fullscreenEnded();
        await Future<void>.delayed(Duration.zero);
        runtime?.tick(const Duration(milliseconds: 32));
        expect(host.consoleLines, ['change v', 'change null']);
        expect(
          preview.document.arena.stateFlags[preview.document.byId('v')] &
              StateFlags.fullscreen,
          0,
        );
        preview.dispose();
      },
    );
  });

  group('remote resources', () {
    PreviewSession remoteSession(Map<String, String> files) => PreviewSession(
      sources: sources,
      host: host,
      entryPath: entry,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: _FakeFetcher(files),
    );

    test(
      'a stylesheet and a script from a CDN apply after they arrive',
      () async {
        final preview = remoteSession({
          'https://cdn.example/site.css': 'p { color: #112233; width: 80px }',
          'https://cdn.example/site.js':
              'document.getElementById("p").textContent = "scripted";',
        });
        load(
          preview,
          '<html><head><link rel="stylesheet" href="https://cdn.example/site.css">'
          '</head><body><p id="p">plain</p>'
          '<script src="https://cdn.example/site.js"></script></body></html>',
        );
        // The page waits for its stylesheet instead of showing unstyled.
        expect(preview.document.byId('p'), DocumentArena.noNode);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        preview.document.pump(400, 300);
        final after = preview.document.byId('p');
        expect(preview.document.arena.textContent(after), 'scripted');
        expect(preview.document.styles.styleOf(after).color, 0xFF112233);
        preview.dispose();
      },
    );

    test('url() and @import inside a remote sheet resolve against it', () async {
      final preview = remoteSession({
        'https://cdn.example/css/main.css':
            '@import "extra.css"; p { background: url(img/a.png) }',
        'https://cdn.example/css/extra.css': 'p { width: 90px }',
      });
      load(
        preview,
        '<html><head><link rel="stylesheet" href="https://cdn.example/css/main.css">'
        '</head><body><p id="p">x</p></body></html>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      preview.document.pump(400, 300);
      final node = preview.document.byId('p');
      expect(preview.document.layout.width(node), 90);
      final atom = preview.document.styles
          .styleOf(node)
          .rawAtom(Prop.backgroundImage);
      expect(
        preview.document.arena.atoms.resolve(atom),
        contains('https://cdn.example/css/img/a.png'),
      );
      preview.dispose();
    });

    test('without a fetcher remote files are simply left out', () {
      final preview = session();
      load(
        preview,
        '<html><head><link rel="stylesheet" href="https://cdn.example/site.css">'
        '</head><body><p id="p">x</p></body></html>',
      );
      expect(
        preview.document.arena.textContent(preview.document.byId('p')),
        'x',
      );
    });

    test('fetch() reaches the network through the fetcher', () async {
      final preview = remoteSession({'https://api.example/data': 'hello'});
      load(
        preview,
        '<html><body><script>fetch("https://api.example/data")'
        '.then(r => r.text()).then(t => console.log("got " + t));</script></body></html>',
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      preview.runtime?.tick(const Duration(milliseconds: 16));
      expect(host.consoleLines, contains('got hello'));
      preview.dispose();
    });
  });

  group('web components', () {
    test('a custom element renders its shadow tree and slotted content', () {
      final preview = session();
      load(
        preview,
        '<html><body><x-card id="c"><span id="light" style="display:inline-block">abc</span></x-card>'
        '<script>'
        'class Card extends HTMLElement {'
        '  constructor() { super(); this.attachShadow({ mode: "open" }).innerHTML ='
        '    "<style>.frame { display: block; width: 80px; height: 20px }</style>"'
        '    + "<div id=frame class=frame></div><slot></slot>"; }'
        '}'
        'customElements.define("x-card", Card);'
        '</script></body></html>',
      );
      final document = preview.document;
      final frame = document.arena.elementById(
        document.arena.atoms.intern('frame'),
      );
      expect(document.styles.styleOf(frame).pxOf(Prop.width), 80);
      final light = document.boxOf('light');
      expect(light.width, greaterThan(40));
      // Below the 8px body margin and the 20px frame.
      expect(light.y, closeTo(28, 1));
      expect(host.reports, isEmpty);
    });

    test('a style sheet script turned off styles nothing, and a disabled '
        'attribute does not turn off a style element', () {
      final preview = session();
      load(
        preview,
        '<html><head><style id="s">#a { width: 31px }</style>'
        '<style disabled>#b { width: 32px }</style></head><body>'
        '<div id="a"></div><div id="b"></div><script>'
        'document.getElementById("s").sheet.disabled = true;'
        '</script></body></html>',
      );
      return Future<void>.delayed(Duration.zero).then((_) {
        preview.document.pump(400, 300);
        final document = preview.document;
        int byId(String id) =>
            document.arena.elementById(document.arena.atoms.intern(id));
        expect(document.styles.styleOf(byId('a')).pxOf(Prop.width), isNot(31));
        expect(document.styles.styleOf(byId('b')).pxOf(Prop.width), 32);
        expect(
          document.arena.hasAttribute(
            byId('s'),
            document.arena.atoms.intern('disabled'),
          ),
          isFalse,
        );
      });
    });

    test('adopted style sheets of a shadow root style its tree', () {
      final preview = session();
      load(
        preview,
        '<html><body><div id="h"></div><script>'
        'const root = document.getElementById("h").attachShadow({ mode: "open" });'
        'const sheet = new CSSStyleSheet();'
        'sheet.replaceSync("p { width: 33px; height: 5px; display: block }");'
        'root.adoptedStyleSheets = [sheet];'
        'root.innerHTML = "<p id=inner>x</p>";'
        '</script></body></html>',
      );
      // Style sheet changes apply on a microtask.
      return Future<void>.delayed(Duration.zero).then((_) {
        preview.document.pump(400, 300);
        final document = preview.document;
        final inner = document.arena.elementById(
          document.arena.atoms.intern('inner'),
        );
        expect(document.styles.styleOf(inner).pxOf(Prop.width), 33);
      });
    });
  });
}

final class _FakeFetcher implements RemoteFetcher {
  _FakeFetcher(this.files);

  final Map<String, String> files;

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final content = files[url.toString()];
    if (content == null) {
      return RemoteResponse(
        status: 404,
        bytes: Uint8List(0),
        url: url.toString(),
      );
    }
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(content)),
      url: url.toString(),
    );
  }
}
