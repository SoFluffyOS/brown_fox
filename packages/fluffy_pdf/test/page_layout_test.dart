import 'dart:typed_data';

import 'package:fluffy_pdf/src/view/page_layout.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stacks the pages at the width of the view', () {
    final layout = PageLayout(3, Float32List.fromList([100, 200, 100, 200]))
      ..place(const Size(50, 80), const PageArrangement(gap: 10));
    expect(layout.rect(0), const Rect.fromLTWH(0, 0, 50, 100));
    expect(layout.rect(2), const Rect.fromLTWH(0, 220, 50, 100));
    expect(layout.length, 320);
    expect(layout.pageAt(const Offset(10, -5)), 0);
    expect(layout.pageAt(const Offset(10, 105)), 0);
    expect(layout.pageAt(const Offset(10, 110)), 1);
    expect(layout.pageAt(const Offset(10, 9999)), 2);
  });

  test('moves the pages below one that turns out to be another size', () {
    final layout = PageLayout(3, Float32List.fromList([100, 100]))
      ..place(const Size(100, 100), const PageArrangement());
    expect(layout.resize(1, Float32List.fromList([100, 100])), isFalse);
    expect(layout.resize(1, Float32List.fromList([100, 300])), isTrue);
    expect(layout.rect(2).top, 400);
  });

  test('fits whole pages into the view', () {
    final layout = PageLayout(1, Float32List.fromList([100, 200]))
      ..place(
        const Size(100, 100),
        const PageArrangement(fit: PdfFit.page),
      );
    expect(layout.rect(0), const Rect.fromLTWH(25, 0, 50, 100));
  });

  test('puts pages one after the other sideways, in either direction', () {
    PageLayout place(TextDirection direction) =>
        PageLayout(3, Float32List.fromList([100, 200]))..place(
          const Size(300, 100),
          PageArrangement(axis: Axis.horizontal, gap: 10, direction: direction),
        );
    final layout = place(TextDirection.ltr);
    expect(layout.rect(0), const Rect.fromLTWH(0, 0, 50, 100));
    expect(layout.rect(2), const Rect.fromLTWH(120, 0, 50, 100));
    expect(layout.size, const Size(170, 100));
    expect(layout.pageAt(const Offset(70, 5)), 1);

    final mirrored = place(TextDirection.rtl);
    expect(mirrored.rect(0), const Rect.fromLTWH(120, 0, 50, 100));
    expect(mirrored.rect(2), const Rect.fromLTWH(0, 0, 50, 100));
    expect(mirrored.pageAt(const Offset(130, 5)), 0);
    expect(mirrored.pageAt(const Offset(5, 5)), 2);
  });

  test('gives each page the whole view when they are turned', () {
    final layout = PageLayout(3, Float32List.fromList([100, 100]))
      ..place(
        const Size(300, 200),
        const PageArrangement(isPaged: true, gap: 10),
      );
    expect(layout.rect(0), const Rect.fromLTWH(50, 0, 200, 200));
    expect(layout.rect(1), const Rect.fromLTWH(50, 210, 200, 200));
    expect(layout.slot(1), const Rect.fromLTWH(0, 210, 300, 200));
  });

  test('shows two pages side by side, with or without a cover', () {
    PageLayout place(PdfSpread spread, [Size view = const Size(210, 100)]) =>
        PageLayout(5, Float32List.fromList([100, 200]))
          ..place(view, PageArrangement(spread: spread, gap: 10));
    final book = place(PdfSpread.double);
    expect(book.rowCount, 3);
    expect(book.rect(0), const Rect.fromLTWH(0, 0, 100, 200));
    expect(book.rect(1), const Rect.fromLTWH(110, 0, 100, 200));
    expect(book.rect(2), const Rect.fromLTWH(0, 210, 100, 200));
    expect(book.pageAt(const Offset(150, 50)), 1);

    final cover = place(PdfSpread.cover);
    expect(cover.rowCount, 3);
    expect(cover.rowOf(2), 1);
    expect(cover.rect(0), const Rect.fromLTWH(110, 0, 100, 200));
    expect(cover.rect(1), const Rect.fromLTWH(0, 210, 100, 200));
    expect((cover.firstOf(0), cover.lastOf(0)), (0, 0));

    expect(place(PdfSpread.auto).perRow, 1);
    expect(place(PdfSpread.auto, const Size(800, 600)).perRow, 2);
  });
}
