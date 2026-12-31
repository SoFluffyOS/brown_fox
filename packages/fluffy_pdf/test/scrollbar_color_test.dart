import 'dart:math' as math;

import 'package:fluffy_pdf/fluffy_pdf.dart';
import 'package:fluffy_pdf/src/view/view_scrollbar.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'view_tester.dart';

double _contrast(Color one, Color other) {
  final a = one.computeLuminance();
  final b = other.computeLuminance();
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

void main() {
  const backgrounds = {
    'a white app': Color(0xFFFFFFFF),
    'a light app': Color(0xFFD5D6DB),
    'a dark app': Color(0xFF1E1E1E),
    'a blue app': Color(0xFF193549),
  };

  for (final MapEntry(key: app, value: background) in backgrounds.entries) {
    for (final isDark in [false, true]) {
      final pages = switch (isDark) {
        true => 'dark',
        false => 'light',
      };

      testWidgets('the scrollbar stands out from $pages pages in $app', (
        tester,
      ) async {
        final screen = GlobalKey();
        final controller = await showPdf(
          tester,
          (source, controller) => RepaintBoundary(
            key: screen,
            child: ColoredBox(
              color: background,
              child: PdfView(
                source,
                controller: controller,
                isDark: isDark,
                minZoom: 0.5,
              ),
            ),
          ),
          isReady: (controller) => controller.isReady,
        );

        /// How much the thumb differs from what is right beside it.
        Future<double> read() async {
          final bar = tester.getRect(
            find.descendant(
              of: find.byType(ViewScrollbar),
              matching: find.byType(Container),
            ),
          );
          final render = screen.currentContext?.findRenderObject();
          if (render is! RenderRepaintBoundary) fail('Nothing was drawn.');
          final colors = await tester.runAsync(() async {
            final image = await render.toImage();
            final data = await image.toByteData();
            image.dispose();
            Color at(double x, double y) {
              final index = (y.floor() * 800 + x.floor()) * 4;
              final rgba = data?.getUint32(index) ?? 0;
              return Color(0xFF000000 | rgba >> 8);
            }

            return (at(bar.right - 5, bar.center.dy), at(780, bar.center.dy));
          });
          if (colors == null) fail('Nothing was read.');
          return _contrast(colors.$1, colors.$2);
        }

        // Over the pages, and beside them once they are narrower.
        for (final zoom in [1.0, 0.5]) {
          controller
            ..setZoom(zoom)
            ..jumpToOffset(const Offset(0, 40));
          await tester.pump();
          expect(
            await read(),
            greaterThan(2.3),
            reason: 'zoom $zoom',
          );
        }
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
