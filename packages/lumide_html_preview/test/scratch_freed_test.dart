import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _url = 'https://site.example/page.html';

final class _NotFound implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async =>
      RemoteResponse(status: 404, bytes: Uint8List(0), url: url.toString());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the host hears when a load settles, caches are let go and the '
      'page is discarded', () async {
    var freed = 0;
    final milestones = <LoadMilestone>[];
    final session =
        PreviewSession(
            sources: FileSystemSources(),
            host: RecordingPreviewHost(),
            entryPath: _url,
            fonts: FontResolver(
              sansSerif: 'Ahem',
              monospace: 'Ahem',
              serif: 'Ahem',
            ),
            remote: _NotFound(),
          )
          ..onScratchFreed = (() => freed++)
          ..onLoadMilestone = milestones.add;
    addTearDown(session.dispose);
    session.reload('<script>var x = 1;</script><p>text</p>', entryPath: _url);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(milestones, contains(LoadMilestone.settled));
    expect(freed, 1);
    session.releaseCaches();
    expect(freed, 2);
    session.discardPage();
    expect(freed, 3);
  });
}
