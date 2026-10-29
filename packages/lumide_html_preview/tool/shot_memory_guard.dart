// Stops a screenshot run whose page holds more memory than it may. The
// watch runs in an isolate of its own, so it still runs while the page's
// isolate is stuck in a loop that keeps allocating.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';

/// What the run reports when it stops: `SHOT MEMORY` and the sizes.
const shotMemoryLine = 'SHOT MEMORY';

/// The exit code of a run the guard stopped.
const shotMemoryExitCode = 3;

/// Watches the resident memory of this process and, past [limitMb], prints
/// a [shotMemoryLine] naming [page] and exits with [shotMemoryExitCode].
/// A page that grows without bound then fails with a line that says so in
/// a few hundred milliseconds, before the machine runs out of memory, even
/// when nothing caps the process.
final class ShotMemoryGuard {
  ShotMemoryGuard._(this._isolate);

  final Isolate _isolate;

  static Future<ShotMemoryGuard> start({
    required int limitMb,
    required String page,
  }) async => ShotMemoryGuard._(
    await Isolate.spawn(_watch, (limitMb: limitMb, page: page)),
  );

  /// The highest resident memory of this process so far, in megabytes.
  static int get peakMb => ProcessInfo.maxRss >> 20;

  void stop() => _isolate.kill(priority: Isolate.immediate);

  static void _watch(({int limitMb, String page}) config) {
    Timer.periodic(const Duration(milliseconds: 100), (timer) async {
      final residentMb = ProcessInfo.currentRss >> 20;
      if (residentMb <= config.limitMb) return;
      timer.cancel();
      stdout.writeln(
        '$shotMemoryLine rss=${residentMb}MB over the limit of '
        '${config.limitMb}MB (SHOT_MAX_RSS_MB): ${config.page}',
      );
      await stdout.flush();
      exit(shotMemoryExitCode);
    });
  }
}
