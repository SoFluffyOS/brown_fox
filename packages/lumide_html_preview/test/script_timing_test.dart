import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _site = 'https://site.example/';

/// Wraps every table that is not wrapped yet, as w3.org's fixup.js does.
const _fixup =
    'var tables = document.querySelectorAll(":not(.wrap) > table");'
    'console.log("fixup sees " + tables.length + " table(s), after: " +'
    ' (document.getElementById("after") === null ? "none" : "parsed"));'
    'for (var i = 0; i < tables.length; i++) {'
    '  var t = tables[i]; var w = document.createElement("div");'
    '  w.className = "wrap"; t.parentNode.insertBefore(w, t); w.appendChild(t);'
    '}';

/// Answers each request once the test releases it.
final class _GatedSite implements RemoteFetcher {
  _GatedSite(this.files);

  final Map<String, String> files;
  final Map<String, Completer<void>> _gates = {};
  final List<String> requested = [];

  Completer<void> _gate(String url) => _gates.putIfAbsent(url, Completer.new);

  void release(String url) {
    final gate = _gate(url);
    if (!gate.isCompleted) gate.complete();
  }

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    requested.add(address);
    await _gate(address).future;
    final text = files[address];
    return RemoteResponse(
      status: switch (text) {
        null => 404,
        _ => 200,
      },
      bytes: Uint8List.fromList(utf8.encode(text ?? '')),
      url: address,
      headers: {
        'content-type': switch (address.endsWith('.css')) {
          true => 'text/css',
          false => 'text/javascript',
        },
      },
    );
  }
}

/// Notes, as each console line comes, whether the page's layout was clean.
final class _LayoutAtConsole extends RecordingPreviewHost {
  bool Function()? laidOut;
  final List<bool> clean = [];

  @override
  void console(String level, String text) {
    super.console(level, text);
    clean.add(laidOut?.call() ?? false);
  }
}

Future<void> _until(bool Function() done) async {
  for (var attempt = 0; attempt < 400 && !done(); attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late RecordingPreviewHost host;
  final fonts = FontResolver(
    sansSerif: 'Ahem',
    monospace: 'Ahem',
    serif: 'Ahem',
  );

  setUp(() => host = RecordingPreviewHost());

  test('a script runs with the nodes above it parsed and none below, as the '
      'parser reaches it', () {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/page.html',
      fonts: fonts,
    );
    addTearDown(session.dispose);
    session.reload(
      '<!doctype html><html><head><script>'
      'console.log("head: body " + (document.body === null ? "none" : "in"));'
      'var early = document.getElementsByTagName("div");'
      'console.log("head: " + early.length);'
      'document.addEventListener("DOMContentLoaded", () =>'
      ' console.log("loaded: " + document.querySelectorAll("div").length));'
      '</script></head><body>'
      '<div>a</div>'
      '<script>var live = document.getElementsByTagName("div");'
      'console.log("mid: " + document.querySelectorAll("div").length + " " +'
      ' early.length + " " +'
      ' (document.currentScript.nextSibling === null ? "last" : "more"));'
      '</script>'
      '<div>b</div><div>c</div>'
      '<script>console.log("below: " + live.length);</script>'
      '<div>d</div>'
      '</body></html>',
    );
    expect(host.consoleLines, [
      'head: body none',
      'head: 0',
      'mid: 1 1 last',
      'below: 3',
      'loaded: 4',
    ]);
  });

  test('a script in the middle of a web page sees the table above it, not the '
      'one below, and the files below are asked for before it runs', () async {
    final site = _GatedSite({
      '${_site}fixup.js': _fixup,
      '${_site}later.js': 'var later = 1;',
    });
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _site,
      fonts: fonts,
      remote: site,
    );
    addTearDown(session.dispose);
    session.reloadBytes(
      Uint8List.fromList(
        utf8.encode(
          '<!doctype html><html><body>'
          '<table id="one"><tr><td>one</td></tr></table>'
          '<script src="fixup.js"></script>'
          '<p id="after">after</p>'
          '<table id="two"><tr><td>two</td></tr></table>'
          '<img src="below.png"><script src="later.js"></script>'
          '</body></html>',
        ),
      ),
      (bytes) => utf8.decode(bytes),
      entryPath: _site,
    );
    await _until(() => site.requested.contains('${_site}fixup.js'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      site.requested,
      containsAll(['${_site}below.png', '${_site}later.js']),
    );
    final shown = session.document;
    expect(shown.byId('one'), isNot(DocumentArena.noNode));
    expect(shown.byId('after'), DocumentArena.noNode);

    site.release('${_site}fixup.js');
    await _until(() => host.consoleLines.isNotEmpty);
    site
      ..release('${_site}later.js')
      ..release('${_site}below.png');
    await _until(() => session.document.byId('two') != DocumentArena.noNode);
    expect(host.consoleLines, ['fixup sees 1 table(s), after: none']);
    final document = session.document;
    final arena = document.arena;
    final one = document.byId('one');
    final two = document.byId('two');
    expect(arena.attribute(arena.parentIdx[one], Atoms.classAttr), 'wrap');
    expect(arena.tagAtom[arena.parentIdx[two]], Atoms.body);
  });

  test('with a script slice the rest of a long page is parsed over several '
      'tasks and the load settles once it is all in', () async {
    final milestones = <LoadMilestone>[];
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/long.html',
      fonts: fonts,
      scriptSlice: Duration.zero,
    )..onLoadMilestone = milestones.add;
    addTearDown(session.dispose);
    final body = [
      for (var index = 0; index < 20000; index++)
        '<p class="f">paragraph $index with some words in it</p>',
    ].join();
    session.reload(
      '<!doctype html><body><script>console.log("top")</script>'
      '$body<p id="end">end</p>'
      '<script>console.log("end " + document.querySelectorAll("p").length)'
      '</script></body>',
    );
    expect(host.consoleLines, ['top']);
    expect(session.document.byId('end'), DocumentArena.noNode);
    expect(milestones, isNot(contains(LoadMilestone.settled)));
    await _until(() => milestones.contains(LoadMilestone.settled));
    expect(session.document.byId('end'), isNot(DocumentArena.noNode));
    expect(host.consoleLines, ['top', 'end 20001']);
  });

  test('a stylesheet below a script in the head is asked for at once and '
      'holds the first paint, as for a page parsed whole', () async {
    final site = _GatedSite({'${_site}a.css': '#p { width: 33px }'});
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _site,
      fonts: fonts,
      remote: site,
    );
    addTearDown(session.dispose);
    final blank = session.document;
    session.reloadBytes(
      Uint8List.fromList(
        utf8.encode(
          '<!doctype html><html><head><script>var seed = 1;</script>'
          '<link rel="stylesheet" href="a.css"></head>'
          '<body><p id="p">x</p></body></html>',
        ),
      ),
      (bytes) => utf8.decode(bytes),
      entryPath: _site,
    );
    await _until(() => site.requested.contains('${_site}a.css'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(identical(session.document, blank), isTrue);
    site.release('${_site}a.css');
    await _until(() => !identical(session.document, blank));
    final document = session.document;
    expect(document.styles.styleOf(document.byId('p')).pxOf(Prop.width), 33);
  });

  test('a script sees the sheets above it applied', () {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/sheets.html',
      fonts: fonts,
    );
    addTearDown(session.dispose);
    session.reload(
      '<!doctype html><html><head><script>var seed = 1;</script>'
      '<style>#p { width: 33px }</style></head><body><p id="p">x</p>'
      '<script>console.log(getComputedStyle('
      'document.getElementById("p")).width);</script></body></html>',
    );
    expect(host.consoleLines, ['33px']);
  });

  test('a host that styles in slices takes the sheets after a head script '
      'one per task and styles them before the script below runs', () async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/sliced.html',
      fonts: fonts,
      styleSlice: Duration.zero,
      scriptSlice: Duration.zero,
    );
    addTearDown(session.dispose);
    final sheets = [
      for (var index = 0; index < 6; index++)
        '<style>#p { width: ${28 + index}px } .s$index { color: red }</style>',
    ].join();
    session.reload(
      '<!doctype html><html><head><script>var seed = 1;</script>$sheets'
      '</head><body><p id="p">x</p><script>console.log(getComputedStyle('
      'document.getElementById("p")).width);</script></body></html>',
    );
    var turns = 0;
    while (host.consoleLines.isEmpty && turns < 400) {
      await Future<void>.delayed(Duration.zero);
      turns++;
    }
    expect(host.consoleLines, ['33px']);
    // A task for each sheet, then the styling, before the script.
    expect(turns, greaterThanOrEqualTo(6));
  });

  test('a host that styles in slices lays a piece out before its scripts '
      'run, in a turn of its own', () async {
    final probe = _LayoutAtConsole();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: probe,
      entryPath: '/tmp/laid.html',
      fonts: fonts,
      styleSlice: Duration.zero,
      scriptSlice: Duration.zero,
    );
    addTearDown(session.dispose);
    probe.laidOut = () =>
        session.document.arena.pipelineDirtyMask & DirtyFlags.layout == 0;
    // The view's size, which the page about to load takes.
    session.document.pump(400, 300);
    session.reload(
      '<!doctype html><html><head><script>var seed = 1;</script></head>'
      '<body><div style="height: 50px">a</div>'
      '<script>console.log("ran");</script></body></html>',
    );
    var turns = 0;
    while (probe.consoleLines.isEmpty && turns < 400) {
      await Future<void>.delayed(Duration.zero);
      turns++;
    }
    expect(probe.consoleLines, ['ran']);
    expect(probe.clean, [true]);
  });

  test('a host that styles in slices lays the page below the view out '
      'before the deferred scripts run, over turns', () async {
    final probe = _LayoutAtConsole();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: probe,
      entryPath: '/tmp/ahead.html',
      fonts: fonts,
      styleSlice: Duration.zero,
      scriptSlice: Duration.zero,
    );
    addTearDown(session.dispose);
    probe.laidOut = () => !session.document.hasEstimates;
    session.document.pump(400, 300);
    final blocks = [
      for (var index = 0; index < 200; index++)
        '<div style="height: 50px">$index</div>',
    ].join();
    session.reload(
      '<!doctype html><html><head><script>var seed = 1;</script>'
      '<script type="module">console.log("loaded");</script></head>'
      '<body>$blocks</body></html>',
    );
    var turns = 0;
    while (probe.consoleLines.isEmpty && turns < 2000) {
      await Future<void>.delayed(Duration.zero);
      turns++;
    }
    expect(probe.consoleLines, ['loaded']);
    // The 10,000px page was laid out before its module ran.
    expect(probe.clean, [true]);
  });

  test('the sheets of declarative shadow roots below a script apply', () async {
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: '/tmp/shadow.html',
      fonts: fonts,
    );
    addTearDown(session.dispose);
    session.reload(
      '<!doctype html><body><script>var seed = 1;</script>'
      '<div id="host"><template shadowrootmode="open">'
      '<style>p { width: 33px }</style><p>in</p></template></div>'
      '</body>',
    );
    await Future<void>.delayed(Duration.zero);
    final document = session.document..pump(400, 300);
    final arena = document.arena;
    final root = arena.shadow.rootOf(document.byId('host'));
    expect(root, isNot(DocumentArena.noNode));
    var inner = arena.firstChildIdx[root];
    while (inner != DocumentArena.noNode && arena.tagAtom[inner] != Atoms.p) {
      inner = arena.nextSiblingIdx[inner];
    }
    expect(inner, isNot(DocumentArena.noNode));
    expect(document.layout.width(inner), 33);
  });
}
