import 'dart:async';
import 'dart:developer';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// Finds the frame from which on a view looks as it does at the end.
///
/// Viewers say they are done at very different points, so what counts is
/// what is on the screen: a strip across the page is taken out of each frame,
/// and the time is when the GPU finished the first one that looks like the
/// last.
class FrameWatch {
  FrameWatch(this._boundary, this._pixelRatio) {
    SchedulerBinding.instance
      ..addTimingsCallback(_keepTimings)
      ..addPersistentFrameCallback((_) {
        SchedulerBinding.instance.addPostFrameCallback((_) => _take());
      });
  }

  final RenderRepaintBoundary? Function() _boundary;
  final double Function() _pixelRatio;

  /// The strip, as parts of the view. It leaves out the edge where scrollbars
  /// fade.
  static const ui.Rect _strip = ui.Rect.fromLTRB(0.05, 0.25, 0.9, 0.33);

  static const int _mostFrames = 90;

  /// Two frames look the same if fewer than one of this many pixels changed
  /// by more than [_visible]. Blurred text is not the same as sharp text.
  static const int _rare = 1000;
  static const int _visible = 16;

  static const Duration _quiet = Duration(milliseconds: 450);
  static const Duration _shortest = Duration(milliseconds: 700);
  static const Duration _longest = Duration(seconds: 12);

  final Map<int, int> _finished = {};
  final List<(int frame, ui.Image image)> _frames = [];
  final Stopwatch _sinceFrame = Stopwatch()..start();
  bool _isTaking = false;

  /// The milliseconds from calling [act] to the first sharp frame. Null if
  /// nothing but an even color was drawn.
  Future<double?> time(Future<void> Function() act) async {
    _finished.clear();
    _frames.clear();
    _isTaking = true;
    _sinceFrame.reset();
    final start = Timeline.now;
    await act();
    final waited = Stopwatch()..start();
    while (_sinceFrame.elapsed < _quiet || waited.elapsed < _shortest) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (waited.elapsed > _longest) break;
    }
    _isTaking = false;
    // The engine reports the times of frames in batches, once a second.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    final pixels = <Uint8List>[];
    for (final (_, image) in _frames) {
      final data = await image.toByteData();
      image.dispose();
      pixels.add(data?.buffer.asUint8List() ?? Uint8List(0));
    }
    if (pixels.isEmpty) return null;
    final last = pixels.last;
    if (last.every((value) => value == last.first || value == 255)) return null;
    var sharp = pixels.length - 1;
    while (sharp > 0 && _isSame(pixels[sharp - 1], last)) {
      sharp--;
    }
    final end = _finished[_frames[sharp].$1];
    if (end == null) return null;
    return (end - start) / 1000;
  }

  void _keepTimings(List<ui.FrameTiming> timings) {
    for (final timing in timings) {
      _finished[timing.frameNumber] = timing.timestampInMicroseconds(
        ui.FramePhase.rasterFinish,
      );
    }
  }

  void _take() {
    _sinceFrame.reset();
    if (!_isTaking || _frames.length >= _mostFrames) return;
    final box = _boundary();
    // The layer is read right after painting, when it is up to date.
    // ignore: invalid_use_of_protected_member
    final layer = box?.layer;
    if (box == null || layer is! OffsetLayer) return;
    final ratio = _pixelRatio();
    double pixel(double size, double part) =>
        (size * part * ratio).round() / ratio;
    final strip = ui.Rect.fromLTRB(
      pixel(box.size.width, _strip.left),
      pixel(box.size.height, _strip.top),
      pixel(box.size.width, _strip.right),
      pixel(box.size.height, _strip.bottom),
    );
    _frames.add((
      ui.PlatformDispatcher.instance.frameData.frameNumber,
      layer.toImageSync(strip, pixelRatio: ratio),
    ));
  }

  static bool _isSame(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var changed = 0;
    for (var i = 0; i < a.length; i += 4) {
      final isVisible =
          (a[i] - b[i]).abs() > _visible ||
          (a[i + 1] - b[i + 1]).abs() > _visible ||
          (a[i + 2] - b[i + 2]).abs() > _visible;
      if (isVisible) changed++;
    }
    return changed * _rare < a.length ~/ 4;
  }
}
