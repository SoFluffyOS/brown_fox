import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:pdf_bench/contestants/chosen.dart';
import 'package:pdf_bench/frame_watch.dart';
import 'package:pdf_bench/pdf_contestant.dart';

/// The route says what to do: `/prepare`, `/time/<document>/<opens>` or
/// `/memory/<document>`. `run.py` reads the answers from the log.
void main() => runApp(
  const MaterialApp(debugShowCheckedModeBanner: false, home: PdfBench()),
);

void _say(Map<String, Object?> message) {
  // The log is how the numbers leave the phone.
  // ignore: avoid_print
  print('BENCH ${jsonEncode(message)}');
}

Future<void> _wait(int milliseconds) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

class PdfBench extends StatefulWidget {
  const PdfBench({super.key});

  @override
  State<PdfBench> createState() => _PdfBenchState();
}

class _PdfBenchState extends State<PdfBench> {
  static const List<String> _documents = ['guide', 'text', 'vector', 'scan'];

  final GlobalKey _boundary = GlobalKey();
  Widget _child = const SizedBox.expand();
  Completer<PdfBenchController> _ready = Completer();

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final route = ui.PlatformDispatcher.instance.defaultRouteName.split('/');
    // Starting the app would count otherwise.
    await _wait(1200);
    switch (route) {
      case ['', 'prepare']:
        for (final name in _documents) {
          final data = await rootBundle.load('assets/$name.pdf');
          await File(_path(name)).writeAsBytes(data.buffer.asUint8List());
        }
        _say({'done': 'prepare'});
      case ['', 'time', final name, final opens]:
        await _time(name, int.parse(opens));
      case ['', 'memory', final name]:
        await _memory(name);
      default:
        _say({'error': 'No such route: ${route.join('/')}'});
    }
  }

  static String _path(String name) => '${Directory.systemTemp.path}/$name.pdf';

  void _show(String name) {
    final ready = _ready = Completer();
    setState(() {
      _child = chosen.view(
        _path(name),
        key: UniqueKey(),
        onReady: (controller) {
          if (!ready.isCompleted) ready.complete(controller);
        },
      );
    });
  }

  Future<void> _time(String name, int opens) async {
    final watch = FrameWatch(
      () => switch (_boundary.currentContext?.findRenderObject()) {
        final RenderRepaintBoundary box => box,
        _ => null,
      },
      () => View.of(context).devicePixelRatio,
    );
    // A page whose text goes on where the viewers zoom to.
    final far = switch (name) {
      'text' => 700,
      'guide' => 28,
      _ => 3,
    };
    for (var i = 0; i < opens; i++) {
      final open = await watch.time(() async => _show(name));
      final controller = await _ready.future.timeout(
        const Duration(seconds: 10),
      );
      final jump = await watch.time(() => controller.jump(far));
      final zoom = await watch.time(() => controller.zoom(2.5));
      _say({'open': open, 'jump': jump, 'zoom': zoom});
      setState(() => _child = const SizedBox.expand());
      await _wait(400);
    }
    _say({'done': 'time'});
  }

  /// Someone leafs through ten pages, then zooms in.
  Future<void> _memory(String name) async {
    _show(name);
    await _wait(4000);
    _say({'done': 'opened'});
    // The script needs some time to read the numbers.
    await _wait(4000);
    if (_ready.isCompleted) {
      final controller = await _ready.future;
      for (var page = 1; page <= 10; page++) {
        await controller.jump(page);
        await _wait(500);
      }
      await controller.zoom(2.5);
    }
    await _wait(2500);
    _say({'done': 'browsed'});
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: RepaintBoundary(key: _boundary, child: _child),
  );
}
