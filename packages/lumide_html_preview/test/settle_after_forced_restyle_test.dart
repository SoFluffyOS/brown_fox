import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _page = 'https://site.example/index.html';
const _sheet = 'https://site.example/late.css';

/// Answers the sheet only when the test releases it; the rest at once.
final class _HeldSheetFetcher implements RemoteFetcher {
  final Completer<void> _sheetGate = Completer();

  void releaseSheet() => _sheetGate.complete();

  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async {
    final address = url.toString();
    if (address != _sheet) {
      return RemoteResponse(status: 404, bytes: Uint8List(0), url: address);
    }
    await _sheetGate.future;
    return RemoteResponse(
      status: 200,
      bytes: Uint8List.fromList(utf8.encode('#p { width: 61px }')),
      url: address,
    );
  }
}

Future<void> _until(bool Function() done, {int turns = 200}) async {
  for (var turn = 0; turn < turns && !done(); turn++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  test('the load settles when the last sheet arrives while a task is stopped '
      'and the task reads geometry, which applies the sheet before the '
      'sheet change comes due', () async {
    final fetcher = _HeldSheetFetcher();
    final milestones = <LoadMilestone>[];
    final host = RecordingPreviewHost();
    final session = PreviewSession(
      sources: FileSystemSources(),
      host: host,
      entryPath: _page,
      fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
      remote: fetcher,
      blockingTimeout: const Duration(milliseconds: 30),
      taskSlice: const Duration(milliseconds: 1),
    )..onLoadTrace = ((milestone, trace) => milestones.add(milestone));
    addTearDown(session.dispose);
    session.reload(
      '<link rel="stylesheet" href="late.css"><p id="p">x</p>'
      '<script>'
      'window.addEventListener("load", () => setTimeout(() => {'
      '  let sum = 0;'
      '  for (let i = 0; i < 400000; i++) sum += i;'
      '  console.log("width " + document.getElementById("p").offsetWidth);'
      '}, 0));'
      '</script>',
    );
    // The page is shown without the sheet that is late.
    await _until(() => session.runtime != null);
    final runtime = session.runtime;
    if (runtime == null) fail('the page has no scripts');
    // As while the view scrolls: a task stops at the end of its slice.
    runtime.turnWanted = () => true;
    await _until(() => runtime.isBusy);
    expect(runtime.isBusy, isTrue, reason: 'the timer task was not stopped');
    fetcher.releaseSheet();
    await _until(() => milestones.contains(LoadMilestone.settled));
    expect(runtime.isBusy, isFalse);
    expect(host.consoleLines, contains('width 61'));
    expect(milestones, contains(LoadMilestone.settled));
  });
}
