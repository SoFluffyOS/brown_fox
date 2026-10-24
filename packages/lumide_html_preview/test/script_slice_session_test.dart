import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

void main() {
  test(
    'sliced scripts run in later tasks and the load settles after them',
    () async {
      final host = RecordingPreviewHost();
      final milestones = <LoadMilestone>[];
      final session = PreviewSession(
        sources: FileSystemSources(),
        host: host,
        entryPath: '/tmp/page.html',
        fonts: FontResolver(
          sansSerif: 'Ahem',
          monospace: 'Ahem',
          serif: 'Ahem',
        ),
        scriptSlice: Duration.zero,
      )..onLoadTrace = ((milestone, trace) => milestones.add(milestone));
      addTearDown(session.dispose);
      session.reload(
        '<p id="p">x</p>'
        '<script>console.log("one")</script>'
        '<script>console.log("two")</script>'
        '<script>console.log("three")</script>',
      );
      expect(host.consoleLines, hasLength(1));
      expect(milestones, isNot(contains(LoadMilestone.settled)));
      for (var turn = 0; turn < 10; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(host.consoleLines, hasLength(3));
      expect(milestones, contains(LoadMilestone.settled));
    },
  );
}
