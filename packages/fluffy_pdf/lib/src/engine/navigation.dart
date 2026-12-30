import 'dart:math' as math;

import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/engine/messages.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

typedef _Target = ({int page, double? x, double? y, String? uri});

/// Reads the links and the table of contents of a document.
final class Navigation {
  Navigation(this.file, this.pages);

  final PdfFile file;
  final PageTree pages;

  static const _Target _nowhere = (page: -1, x: null, y: null, uri: null);

  /// The links of the page at [index].
  List<PageLink> links(int index) {
    final page = pages[index];
    if (page == null) return const [];
    final [a, b, c, d, e, f] = page.matrix;
    final links = <PageLink>[];
    for (final item in page.dict.array('Annots') ?? const <Object?>[]) {
      if (item is! PdfDict || item.name('Subtype') != 'Link') continue;
      final rect = item.numbers('Rect');
      if (rect == null || rect.length < 4) continue;
      final target = _target(item);
      if (target.page < 0 && target.uri == null) continue;
      final x0 = a * rect[0] + c * rect[1] + e;
      final y0 = b * rect[0] + d * rect[1] + f;
      final x1 = a * rect[2] + c * rect[3] + e;
      final y1 = b * rect[2] + d * rect[3] + f;
      links.add((
        left: math.min(x0, x1),
        top: math.min(y0, y1),
        right: math.max(x0, x1),
        bottom: math.max(y0, y1),
        uri: target.uri,
        page: target.page,
        x: target.x,
        y: target.y,
      ));
    }
    return links;
  }

  /// The table of contents.
  List<OutlineNode> outline() {
    final root = file.catalog.dict('Outlines');
    if (root == null) return const [];
    return _children(root, {}, 0);
  }

  List<OutlineNode> _children(PdfDict parent, Set<PdfDict> seen, int depth) {
    final nodes = <OutlineNode>[];
    if (depth > 32) return nodes;
    var item = parent.dict('First');
    while (item != null && seen.add(item) && seen.length < 100000) {
      final target = _target(item);
      nodes.add(
        OutlineNode(
          title: item.string('Title')?.text.trim() ?? '',
          page: target.page,
          x: target.x,
          y: target.y,
          uri: target.uri,
          children: _children(item, seen, depth + 1),
        ),
      );
      item = item.dict('Next');
    }
    return nodes;
  }

  _Target _target(PdfDict item) {
    if (item['Dest'] case final destination?) return _destination(destination);
    final action = item.dict('A');
    if (action == null) return _nowhere;
    switch (action.name('S')) {
      case 'GoTo':
        return _destination(action['D']);
      case 'URI':
        final uri = action.string('URI')?.text;
        return (page: -1, x: null, y: null, uri: uri);
      case 'Named':
        final page = switch (action.name('N')) {
          'FirstPage' => 0,
          'LastPage' => pages.length - 1,
          _ => -1,
        };
        return (page: page, x: null, y: null, uri: null);
    }
    return _nowhere;
  }

  late final Map<String, Object?> _names = _readNames();

  Map<String, Object?> _readNames() {
    final names = <String, Object?>{};
    void walk(PdfDict? node, int depth) {
      if (node == null || depth > 32) return;
      final pairs = node.array('Names') ?? const <Object?>[];
      for (var i = 0; i + 1 < pairs.length; i += 2) {
        if (pairs[i] case final PdfString key) names[key.text] = pairs[i + 1];
      }
      for (final kid in node.array('Kids') ?? const <Object?>[]) {
        if (kid is PdfDict) walk(kid, depth + 1);
      }
    }

    walk(file.catalog.dict('Names')?.dict('Dests'), 0);
    return names;
  }

  _Target _destination(Object? value, [int depth = 0]) {
    if (depth > 4) return _nowhere;
    switch (value) {
      case PdfName(:final value):
        return _destination(
          file.catalog.dict('Dests')?[value] ?? _names[value],
          depth + 1,
        );
      case final PdfString name:
        return _destination(_names[name.text], depth + 1);
      case final PdfDict dict:
        return _destination(dict['D'], depth + 1);
      case [final first, ...final rest]:
        final index = switch (first) {
          final PdfRef ref => pages.indexOf(ref),
          final int number => number,
          _ => -1,
        };
        final page = pages[index];
        if (page == null) return _nowhere;
        final items = [for (final item in rest) file.resolve(item)];
        final kind = switch (items.firstOrNull) {
          PdfName(:final value) => value,
          _ => '',
        };
        double? number(int at) => switch (items.elementAtOrNull(at)) {
          final num value => value.toDouble(),
          _ => null,
        };
        final (left, top) = switch (kind) {
          'XYZ' => (number(1), number(2)),
          'FitH' || 'FitBH' => (null, number(1)),
          'FitV' || 'FitBV' => (number(1), null),
          'FitR' => (number(1), number(4)),
          _ => (null, null),
        };
        final [a, b, c, d, e, f] = page.matrix;
        final x = left ?? page.box[0];
        final y = top ?? page.box[3];
        return (
          page: index,
          x: switch (left) {
            null => null,
            _ => a * x + c * y + e,
          },
          y: switch (top) {
            null => null,
            _ => b * x + d * y + f,
          },
          uri: null,
        );
    }
    return _nowhere;
  }
}
