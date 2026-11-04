// The settling of a page that the screenshot and geometry tools share, so
// both read the page at the same moment of its life.
import 'dart:math' as math;

import 'package:lumide_html_preview/lumide_html_preview.dart';

/// How far the page's clock runs, as far as Chrome's side runs it
/// (tool/chrome_capture.py, `--budget`): a page that animates or ticks
/// without end is read at the same moment of it on both sides.
const int settleClockMs = 4000;

/// The page's virtual clock as [settlePage] moves it, for the session's
/// `performance.now()` and `Date`, which Chrome's virtual time moves too.
final class PageClock {
  double ms = 0;

  double read() => ms;
}

/// Drives the page's virtual clock until it is idle: no timer, animation
/// frame or CSS animation waiting, nothing in flight, and the layout
/// unchanged a few rounds running. Frames advance 16 ms, CSS animations
/// alone 100 ms, as a tab's view ticks them; with none waiting the clock
/// jumps to the next timer. [virtualCapMs] bounds the page's clock and
/// [wallCapMs] the real time spent, so a page that animates forever still
/// gets its shot. Returns how many animation frames ran, the page's clock
/// and the real time spent, for the SHOT line.
Future<({int frames, int clockMs, int wallMs})> settlePage(
  PreviewSession session,
  double width,
  double height, {
  required bool network,
  required int virtualCapMs,
  required int wallCapMs,
  PageClock? clock,
}) async {
  const frameMs = 16;
  const animationStepMs = 100;
  final wall = Stopwatch()..start();
  var now = 0;
  var quiet = 0;
  var lastShape = '';
  var frames = 0;
  // Real time lets files arrive and pictures decode between rounds.
  final pause = Duration(
    milliseconds: switch (network) {
      true => 50,
      false => 5,
    },
  );
  while (wall.elapsedMilliseconds < wallCapMs) {
    await Future<void>.delayed(pause);
    final runtime = session.runtime;
    final timers = runtime?.timers;
    final next = timers?.nextDue;
    final framesWaiting = timers?.hasFrames ?? false;
    final animating = session.document.animations.active;
    // Chrome's virtual time stands still while a font is fetched, so the
    // page's clock waits for the fonts here too.
    final target = switch ((framesWaiting, next)) {
      _ when session.isLoadingFonts => now,
      (true, _) => now + frameMs,
      (false, final int due) when animating && due > now => math.min(
        due,
        now + animationStepMs,
      ),
      (false, _) when animating => now + animationStepMs,
      (false, final int due) when due > now => due,
      (false, final int _) => now,
      (false, null) => now,
    };
    now = target.clamp(0, virtualCapMs);
    clock?.ms = now.toDouble();
    if (framesWaiting) frames++;
    runtime?.tick(Duration(milliseconds: now));
    session.document.animations.tick(now.toDouble());
    final document = session.document..pump(width, height);
    final shape =
        '${identityHashCode(document)} ${document.arena.length} '
        '${document.layout.documentHeight} '
        '${document.layout.paragraphs.length}';
    quiet = switch (shape == lastShape) {
      true => quiet + 1,
      false => 0,
    };
    lastShape = shape;
    // Observers are checked every tick but never keep the page busy.
    final timersIdle = !framesWaiting && next == null && !animating;
    final clockSpent = now >= virtualCapMs;
    final idle = (timersIdle || clockSpent) && session.isNetworkIdle;
    if (idle && quiet >= 3) break;
  }
  return (frames: frames, clockMs: now, wallMs: wall.elapsedMilliseconds);
}
