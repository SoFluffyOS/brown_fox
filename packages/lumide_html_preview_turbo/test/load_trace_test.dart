import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';
import 'package:lumide_html_preview_turbo/lumide_html_preview_turbo.dart';

const _page = 'https://site.example/index.html';

/// Answers each request when the test releases it.
final class _DelayedFetcher implements RemoteFetcher {
  _DelayedFetcher(this.files);

  final Map<String, String> files;
  final Map<String, Completer<void>> _gates = {};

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
    await _gate(address).future;
    final content = files[address];
    if (content == null) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode(content)),
      url: address,
      headers: switch (address.endsWith('.js')) {
        true => const {'content-type': 'text/javascript'},
        false => const {},
      },
    );
  }
}

Future<void> _tick([int milliseconds = 20]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  late _DelayedFetcher fetcher;
  late PreviewSession session;
  late TurboPageLoader loader;

  PreviewSession open(Map<String, String> files) {
    fetcher = _DelayedFetcher(files);
    return PreviewSession(
      sources: FileSystemSources(),
      host: RecordingPreviewHost(),
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      loader: loader = TurboPageLoader(),
    );
  }

  tearDown(() => session.dispose());

  group('load trace', () {
    testWidgets('reports the milestones in order with the phases filled', (
      tester,
    ) async {
      final milestones = <LoadMilestone>[];
      session = open({
        'https://site.example/a.css': 'p { color: red }',
        'https://site.example/s.js': 'console.log("s")',
      });
      loader.onLoadTrace = (milestone, trace) => milestones.add(milestone);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: HtmlPreviewView(session: session),
        ),
      );
      await tester.runAsync(() async {
        session.reload(
          '<link rel="stylesheet" href="a.css"><p>text</p>'
          '<script src="s.js"></script>',
        );
        expect(milestones, [LoadMilestone.started]);
        await _tick(30);
        fetcher.release('https://site.example/a.css');
        await _tick(40);
      });
      expect(milestones, [LoadMilestone.started, LoadMilestone.committed]);
      await tester.pump();
      expect(milestones.last, LoadMilestone.firstPaint);
      await tester.runAsync(() async {
        fetcher.release('https://site.example/s.js');
        await _tick(40);
      });
      expect(milestones.last, LoadMilestone.settled);
      final trace = loader.loadTrace;
      expect(trace, isNotNull);
      expect(trace?.parse, greaterThan(Duration.zero));
      expect(trace?.style, greaterThan(Duration.zero));
      expect(trace?.layout, greaterThan(Duration.zero));
      expect(trace?.fetchWait, greaterThan(const Duration(milliseconds: 20)));
      final committed = trace?.committedAt ?? Duration.zero;
      expect(
        trace?.firstPaintAt ?? Duration.zero,
        greaterThanOrEqualTo(committed),
      );
      expect(trace?.settledAt ?? Duration.zero, greaterThan(committed));
      expect(trace?.filesRequested, 2);
      expect(trace?.filesArrived, 2);
      final json = trace?.toJson() ?? {};
      expect(json['first_paint_ms'], isNotNull);
    });
  });
}
