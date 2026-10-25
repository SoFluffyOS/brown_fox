import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

const _pageUrl = 'https://site.example/index.html';

PreviewSession _open(String rootStyle) {
  final preview =
      PreviewSession(
        sources: FileSystemSources(),
        host: RecordingNavigationHost(),
        entryPath: _pageUrl,
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        remote: _EmptyFetcher(),
      )..reload(
        '<style>html { $rootStyle } body { margin: 0 }'
        ' #box { overflow: auto; height: 50px; scroll-behavior: smooth }'
        '</style><div id="box"><div style="height: 500px"></div></div>'
        '<div style="height: 3000px"></div><p id="far">far</p>'
        '<div style="height: 1000px"></div>',
      );
  preview.document.pump(400, 300);
  preview.controller.updateExtent(preview.document.layout.documentHeight, 300);
  return preview;
}

double _farTop(PreviewSession preview) => preview.document.layout
    .borderBoxInDocument(preview.document.byId('far'))
    .top;

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('a script scroll on a smooth root animates the viewport', (
    tester,
  ) async {
    final preview = _open('scroll-behavior: smooth');
    addTearDown(preview.dispose);
    preview.runtime?.runScript('scrollTo(0, 500)');
    expect(preview.controller.isAnimating, isTrue);
    expect(preview.controller.scrollY, 0);
    await _settle(tester);
    expect(preview.controller.scrollY, 500);
    preview.runtime?.runScript('scrollTo({ top: 100, behavior: "instant" })');
    expect(preview.controller.isAnimating, isFalse);
    expect(preview.controller.scrollY, 100);
  });

  testWidgets('a fragment link on a smooth root animates, else it jumps', (
    tester,
  ) async {
    final smooth = _open('scroll-behavior: smooth');
    addTearDown(smooth.dispose);
    final interaction = InteractionController(smooth.document);
    smooth.attachInteraction(interaction);
    interaction.onLink?.call('#far', null);
    expect(smooth.controller.isAnimating, isTrue);
    await _settle(tester);
    expect(smooth.controller.scrollY, _farTop(smooth));

    final instant = _open('');
    addTearDown(instant.dispose);
    final jumping = InteractionController(instant.document);
    instant.attachInteraction(jumping);
    jumping.onLink?.call('#far', null);
    expect(instant.controller.isAnimating, isFalse);
    expect(instant.controller.scrollY, _farTop(instant));
  });

  testWidgets('an element with scroll-behavior smooth animates its scroll', (
    tester,
  ) async {
    final preview = _open('');
    addTearDown(preview.dispose);
    final box = preview.document.byId('box');
    preview.runtime?.runScript(
      'document.getElementById("box").scrollTop = 200',
    );
    expect(preview.document.layout.scrollOf(box).dy, lessThan(200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final midway = preview.document.layout.scrollOf(box).dy;
    expect(midway, greaterThan(0));
    expect(midway, lessThan(200));
    await _settle(tester);
    expect(preview.document.layout.scrollOf(box).dy, 200);
  });
}

final class _EmptyFetcher implements RemoteFetcher {
  @override
  Future<RemoteResponse?> fetch(
    Uri url, {
    String method = 'GET',
    String? body,
    Map<String, String> headers = const {},
  }) async => RemoteResponse(
    status: 404,
    bytes: Uint8List(0),
    url: url.toString(),
  );
}
