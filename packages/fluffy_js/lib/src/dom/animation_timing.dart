import 'dart:math' as math;

import 'package:fluffy_css/fluffy_css.dart';

/// What `getComputedTiming()` adds to the timing of an effect: how long it
/// is active, when it ends, and where it stands for a local time.
typedef ComputedTiming = ({
  double activeDuration,
  double endTime,
  int? currentIteration,
  double? progress,
});

/// The timing model of an animation effect (Web Animations level 1), over
/// times in one unit, which is milliseconds for the clock and the length of
/// a range for a scroll or view timeline.
abstract final class AnimationTimingMath {
  /// [delay], [duration], [iterations], [endDelay], [direction], [fill] and
  /// [easing] of an effect, at [localTime] (`null` while it has none).
  static ComputedTiming compute({
    required double delay,
    required double duration,
    required double iterations,
    required double endDelay,
    required String direction,
    required String fill,
    required String easing,
    required double? localTime,
    bool endInclusive = false,
  }) {
    final activeDuration = switch (duration == 0 || iterations == 0) {
      true => 0.0,
      false => duration * iterations,
    };
    final endTime = math.max(delay + activeDuration + endDelay, 0.0);
    if (localTime == null) {
      return (
        activeDuration: activeDuration,
        endTime: endTime,
        currentIteration: null,
        progress: null,
      );
    }
    final fillsBack = fill == 'backwards' || fill == 'both';
    final fillsForward = fill == 'forwards' || fill == 'both';
    final before = localTime < math.min(delay, endTime);
    final activeEnd = math.min(delay + activeDuration, endTime);
    // The end of a scroll timeline's range belongs to it when the timeline
    // itself ends there.
    final after = switch (endInclusive) {
      true => localTime > activeEnd,
      false => localTime >= activeEnd,
    };
    final double? activeTime = switch ((before, after)) {
      (true, _) => switch (fillsBack) {
        true => 0.0,
        false => null,
      },
      (_, true) => switch (fillsForward) {
        true => activeDuration,
        false => null,
      },
      _ => localTime - delay,
    };
    if (activeTime == null) {
      return (
        activeDuration: activeDuration,
        endTime: endTime,
        currentIteration: null,
        progress: null,
      );
    }
    final overall = switch (duration == 0) {
      true => switch (before) {
        true => 0.0,
        false => iterations,
      },
      false => activeTime / duration,
    };
    final atEnd = after || (!before && activeTime >= activeDuration);
    final simple = switch ((atEnd, overall.isFinite)) {
      (true, _) => switch (iterations % 1 == 0) {
        true => 1.0,
        false => iterations % 1,
      },
      (_, true) => overall % 1,
      _ => 0.0,
    };
    final iteration = switch ((atEnd, overall.isFinite)) {
      (true, _) => switch (iterations.isFinite) {
        true => math.max(iterations.ceil() - 1, 0),
        false => 0,
      },
      (_, true) => overall.floor(),
      _ => 0,
    };
    final reversed = switch (direction) {
      'reverse' => true,
      'alternate' => iteration.isOdd,
      'alternate-reverse' => iteration.isEven,
      _ => false,
    };
    final directed = switch (reversed) {
      true => 1 - simple,
      false => simple,
    };
    return (
      activeDuration: activeDuration,
      endTime: endTime,
      currentIteration: iteration,
      progress: Easing.parse(easing)(directed),
    );
  }
}
