import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumide_html_preview/lumide_html_preview.dart';

/// Guards for the cost of loading a page that has everything at hand: the
/// part of a load that is ours and not the network's. The thresholds are far
/// above what a warm run costs, so they fail only on a real regression.
void main() {
  PreviewSession open() => PreviewSession(
    sources: FileSystemSources(),
    host: RecordingPreviewHost(),
    entryPath: 'https://site.example/',
    fonts: FontResolver(sansSerif: 'Ahem', monospace: 'Ahem', serif: 'Ahem'),
  );

  double best(void Function() run, {int warmup = 20, int runs = 15}) {
    for (var index = 0; index < warmup; index++) {
      run();
    }
    var fastest = double.infinity;
    for (var index = 0; index < runs; index++) {
      final watch = Stopwatch()..start();
      run();
      final elapsed = watch.elapsedMicroseconds / 1000;
      if (elapsed < fastest) fastest = elapsed;
    }
    return fastest;
  }

  test('a trivial page loads, styles and lays out in under 15 ms', () {
    final session = open();
    addTearDown(session.dispose);
    const html =
        '<!doctype html><html><head><title>Example</title><style>'
        'body{margin:auto;max-width:26em;padding:2em;font:16px/1.6 sans-serif}'
        '</style></head><body><p>This domain is for use in examples.</p>'
        '<p><a href="https://example.com/more">More information</a></p>'
        '</body></html>';
    final milliseconds = best(() {
      session
        ..reload(html)
        ..document.pump(1280, 800);
    });
    // ignore: avoid_print
    print('trivial page: ${milliseconds.toStringAsFixed(2)} ms');
    expect(milliseconds, lessThan(15));
  });

  test('a page with a script loads in under 20 ms', () {
    final session = open();
    addTearDown(session.dispose);
    const html =
        '<!doctype html><title>x</title><p id="p">text</p>'
        '<script>document.getElementById("p").textContent = "done";</script>';
    final milliseconds = best(() {
      session
        ..reload(html)
        ..document.pump(1280, 800);
    });
    // ignore: avoid_print
    print('page with a script: ${milliseconds.toStringAsFixed(2)} ms');
    expect(milliseconds, lessThan(20));
  });
}
