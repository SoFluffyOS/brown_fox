import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bench_harness/src/settings.dart';
// Several contestants read Material's theme.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

/// A page that shows one widget at a time and times the frame it takes.
///
/// A frame's time is the UI thread's: build, layout and paint. The raster
/// thread's work is not in it.
class BenchStage {
  final ValueNotifier<Widget> _shown = ValueNotifier(const SizedBox());
  final GlobalKey _boundary = GlobalKey();

  /// Starts the app and runs [body] once its first frame is up.
  void run(Future<void> Function(BenchStage stage) body) {
    WidgetsFlutterBinding.ensureInitialized();
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          color: Colors.white,
          child: ValueListenableBuilder(
            valueListenable: _shown,
            builder: (context, child, _) => child,
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 700),
          () => body(this),
        ),
      );
    });
  }

  /// Takes the page down, so the next [show] starts from nothing.
  Future<void> clear() => _frame(const SizedBox());

  /// Shows [child] at [width], as tall as it wants to be, and returns the
  /// frame's milliseconds. [rest] leaves the engine a moment after it.
  Future<double> show(Widget child, double width, {bool rest = true}) => _frame(
    Align(
      alignment: Alignment.topLeft,
      child: OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: width,
        maxWidth: width,
        minHeight: 0,
        maxHeight: double.infinity,
        child: RepaintBoundary(
          key: _boundary,
          child: ColoredBox(color: Colors.white, child: child),
        ),
      ),
    ),
    rest: rest,
  );

  Future<double> _frame(Widget child, {bool rest = true}) async {
    final binding = SchedulerBinding.instance;
    while (binding.schedulerPhase != SchedulerPhase.idle) {
      await Future<void>.delayed(Duration.zero);
    }
    final clock = Stopwatch()..start();
    _shown.value = child;
    binding
      ..handleBeginFrame(null)
      ..handleDrawFrame();
    final millis = clock.elapsedMicroseconds / 1000;
    await Future<void>.delayed(switch (rest) {
      true => const Duration(milliseconds: 4),
      false => Duration.zero,
    });
    return millis;
  }

  /// Saves the top of what is shown, to check that every contestant drew the
  /// same document.
  Future<void> picture(String name) async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return;
    // Only the top is wanted: `box.toImage` would draw all of a long page.
    // ignore: invalid_use_of_protected_member
    final layer = box.layer;
    if (layer is! OffsetLayer) return;
    final size = Size(box.size.width, box.size.height.clamp(0, 1200));
    final image = await layer.toImage(Offset.zero & size);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    final file = '${name.replaceAll(' ', '_')}-${BenchSettings.contestant}.png';
    File(
      '${BenchSettings.pictures}/$file',
    ).writeAsBytesSync(bytes.buffer.asUint8List());
  }
}
