import 'dart:convert';
import 'dart:math' as math;

import 'package:fluffy_pdf/src/api/pdf_annotation.dart';
import 'package:fluffy_pdf/src/document/page_tree.dart';
import 'package:fluffy_pdf/src/edit/document_edits.dart';
import 'package:fluffy_pdf/src/edit/object_writer.dart';
import 'package:fluffy_pdf/src/engine/annotations.dart';
import 'package:fluffy_pdf/src/engine/drawing_path.dart';
import 'package:fluffy_pdf/src/engine/page_boxes.dart';
import 'package:fluffy_pdf/src/engine/page_marks.dart';
import 'package:fluffy_pdf/src/graphics/path_buffer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// The annotations of a document that people add, unlike links and fields.
final class AnnotationModel {
  AnnotationModel(this.file, this.pages, this.edits);

  final PdfFile file;
  final PageTree pages;
  final DocumentEdits edits;

  static const Map<PdfAnnotationKind, String> _names = {
    PdfAnnotationKind.highlight: 'Highlight',
    PdfAnnotationKind.underline: 'Underline',
    PdfAnnotationKind.strikeout: 'StrikeOut',
    PdfAnnotationKind.squiggly: 'Squiggly',
    PdfAnnotationKind.note: 'Text',
    PdfAnnotationKind.ink: 'Ink',
    PdfAnnotationKind.rectangle: 'Square',
    PdfAnnotationKind.ellipse: 'Circle',
    PdfAnnotationKind.arrow: 'Line',
    PdfAnnotationKind.line: 'Line',
  };

  static final Map<String, PdfAnnotationKind> _kinds = {
    for (final MapEntry(:key, :value) in _names.entries) value: key,
  };

  /// The annotations of the page at [page], from the lowest to the topmost.
  List<PdfAnnotation> on(int page) => [
    for (final number in annotationNumbers(pages, page))
      ?_describe(number, page),
  ];

  PdfAnnotation? _describe(int number, int page) {
    final item = file.object(number);
    final node = pages[page];
    if (item is! PdfDict || node == null) return null;
    final name = item.name('Subtype');
    if (name == null || const {'Link', 'Widget', 'Popup'}.contains(name)) {
      return null;
    }
    if ((item.integer('F') ?? 0) & (hiddenFlag | noViewFlag) != 0) return null;
    final box = boxOnPage(node, item.numbers('Rect'));
    if (box == null) return null;
    final color = annotationColor(item.numbers('C'));
    final kind = switch (_kinds[name]) {
      PdfAnnotationKind.line when _isArrow(item) => PdfAnnotationKind.arrow,
      final known? => known,
      null => PdfAnnotationKind.other,
    };
    if (kind.isDrawing) {
      return _describeDrawing(number, page, node, item, kind, box, color);
    }
    return PdfAnnotation(
      id: number,
      page: page,
      kind: kind,
      boxes: _boxes(node, item) ?? [box.left, box.top, box.right, box.bottom],
      color: 0xFF000000 | (color ?? 0xFFFF00),
      opacity: item.number('CA') ?? 1,
      text: item.string('Contents')?.text ?? '',
      author: item.string('T')?.text ?? '',
      modified: parseDate(item.string('M')?.text ?? ''),
    );
  }

  static bool _isArrow(PdfDict item) => switch (item['LE']) {
    [_, PdfName(value: 'OpenArrow' || 'ClosedArrow')] => true,
    _ => false,
  };

  static PdfAnnotation _describeDrawing(
    int number,
    int page,
    PdfPageNode node,
    PdfDict item,
    PdfAnnotationKind kind,
    PageBox box,
    int? color,
  ) {
    final width =
        item.dict('BS')?.number('W') ??
        item.numbers('Border')?.elementAtOrNull(2) ??
        1;
    final strokes = [
      for (final points in _strokes(item, kind))
        if (points.length >= 2) pointsOnPage(node, points),
    ];
    final inside = annotationColor(item.numbers('IC'));
    return PdfAnnotation(
      id: number,
      page: page,
      kind: kind,
      boxes: switch (strokes.isEmpty) {
        true =>
          _inner(node, item, width) ??
              [box.left, box.top, box.right, box.bottom],
        false => boundsOf(strokes),
      },
      strokes: strokes,
      lineWidth: width,
      fillColor: switch (inside) {
        null => null,
        _ => 0xFF000000 | inside,
      },
      color: 0xFF000000 | (color ?? 0),
      opacity: item.number('CA') ?? 1,
      text: item.string('Contents')?.text ?? '',
      author: item.string('T')?.text ?? '',
      modified: parseDate(item.string('M')?.text ?? ''),
    );
  }

  static List<List<double>> _strokes(PdfDict item, PdfAnnotationKind kind) =>
      switch (kind) {
        PdfAnnotationKind.ink => [
          for (final list in item.array('InkList') ?? const <Object?>[])
            if (list is List<Object?>)
              PdfDict.asNumbers([
                    for (final value in list) item.resolver.resolve(value),
                  ]) ??
                  const [],
        ],
        PdfAnnotationKind.line ||
        PdfAnnotationKind.arrow => [item.numbers('L') ?? const []],
        _ => const [],
      };

  /// The box that the middle of the line around a shape runs in.
  static List<double>? _inner(PdfPageNode page, PdfDict item, double width) {
    final rect = item.numbers('Rect');
    if (rect == null || rect.length < 4) return null;
    final [left, bottom, right, top] = switch (item.numbers('RD')) {
      [final a, final b, final c, final d] => [a, b, c, d],
      _ => const [0.0, 0.0, 0.0, 0.0],
    };
    final half = width / 2;
    final box = boxOnPage(page, [
      math.min(rect[0], rect[2]) + left + half,
      math.min(rect[1], rect[3]) + bottom + half,
      math.max(rect[0], rect[2]) - right - half,
      math.max(rect[1], rect[3]) - top - half,
    ]);
    if (box == null) return null;
    return [box.left, box.top, box.right, box.bottom];
  }

  static List<double>? _boxes(PdfPageNode page, PdfDict item) {
    final quads = item.numbers('QuadPoints');
    if (quads == null || quads.length < 8) return null;
    final boxes = <double>[];
    for (var i = 0; i + 7 < quads.length; i += 8) {
      final xs = [quads[i], quads[i + 2], quads[i + 4], quads[i + 6]];
      final ys = [quads[i + 1], quads[i + 3], quads[i + 5], quads[i + 7]];
      final box = boxOnPage(page, [
        xs.reduce(math.min),
        ys.reduce(math.min),
        xs.reduce(math.max),
        ys.reduce(math.max),
      ]);
      if (box == null) continue;
      boxes.addAll([box.left, box.top, box.right, box.bottom]);
    }
    return boxes;
  }

  static const double _noteSize = 20;

  /// Adds [annotation], whose id doesn't matter, and returns it as it is now.
  PdfAnnotation? add(PdfAnnotation annotation) {
    final page = annotation.page;
    final name = _names[annotation.kind];
    if (name == null) throw ArgumentError('This kind cannot be made.');
    if (pages[page] == null) return null;
    final hasPlace = switch (annotation.kind) {
      PdfAnnotationKind.ink => annotation.strokes.any((s) => s.length >= 2),
      PdfAnnotationKind.line ||
      PdfAnnotationKind.arrow => annotation.strokes.any((s) => s.length >= 4),
      _ => annotation.boxes.length >= 4,
    };
    if (!hasPlace) return null;
    final before = annotationNumbers(pages, page);
    final number = edits.run({page}, () {
      final ref = edits.add(
        PdfDict({
          'Type': const PdfName('Annot'),
          'Subtype': PdfName(name),
          // It is printed.
          'F': 4,
          'P': PdfRef(pages.numberOf(page), 0),
        }, file),
      );
      _fill(ref.number, annotation);
      setAnnotations(edits, pages, page, [
        for (final number in before) PdfRef(number, file.generationOf(number)),
        ref,
      ]);
      return ref.number;
    });
    return _describe(number, page);
  }

  /// Makes the annotation with the same id look like [annotation].
  PdfAnnotation? update(PdfAnnotation annotation) {
    final page = annotation.page;
    final known = _describe(annotation.id, page);
    if (known == null) return null;
    edits.run({page}, () {
      if (known.kind != PdfAnnotationKind.other) {
        return _fill(annotation.id, annotation);
      }
      edits.update(annotation.id, _words(annotation));
    });
    return _describe(annotation.id, page);
  }

  /// Removes the annotations with [ids] from the page at [page].
  void remove(int page, Set<int> ids) {
    final numbers = annotationNumbers(pages, page);
    final kept = [
      for (final number in numbers)
        if (!ids.contains(number) && !_belongsTo(number, ids))
          PdfRef(number, file.generationOf(number)),
    ];
    if (kept.length == numbers.length) return;
    edits.run({page}, () => setAnnotations(edits, pages, page, kept));
  }

  /// Whether the object with [number] is the window or an answer of one of
  /// [ids].
  bool _belongsTo(int number, Set<int> ids) {
    final item = file.object(number);
    if (item is! PdfDict) return false;
    for (final key in const ['Parent', 'IRT']) {
      if (item.raw(key) case PdfRef(:final number) when ids.contains(number)) {
        return true;
      }
    }
    return false;
  }

  Map<String, Object?> _words(PdfAnnotation annotation) => {
    'Contents': textString(annotation.text),
    'T': switch (annotation.author) {
      '' => null,
      final author => textString(author),
    },
    'M': textString(formatDate(DateTime.now())),
  };

  void _fill(int number, PdfAnnotation annotation) {
    final page = pages[annotation.page];
    if (page == null) return;
    if (annotation.kind.isDrawing) return _draw(number, annotation, page);
    final isNote = annotation.kind == PdfAnnotationKind.note;
    final boxes = switch (isNote) {
      true => [
        annotation.boxes[0],
        annotation.boxes[1],
        annotation.boxes[0] + _noteSize,
        annotation.boxes[1] + _noteSize,
      ],
      false => annotation.boxes,
    };
    final quads = <double>[];
    for (var i = 0; i + 3 < boxes.length; i += 4) {
      for (final (x, y) in [
        (boxes[i], boxes[i + 1]),
        (boxes[i + 2], boxes[i + 1]),
        (boxes[i], boxes[i + 3]),
        (boxes[i + 2], boxes[i + 3]),
      ]) {
        final (px, py) = toPageSpace(page, x, y);
        quads.addAll([px, py]);
      }
    }
    final xs = [for (var i = 0; i < quads.length; i += 2) quads[i]];
    final ys = [for (var i = 1; i < quads.length; i += 2) quads[i]];
    // Lines are a little thicker than the text they are under.
    final slack = switch (isNote) {
      true => 0,
      false => 2,
    };
    final rect = [
      xs.reduce(math.min) - slack,
      ys.reduce(math.min) - slack,
      xs.reduce(math.max) + slack,
      ys.reduce(math.max) + slack,
    ];
    final color = annotation.color;
    final channels = _channels(color);
    final paint = channels.map(formatNumber).join(' ');
    final content = switch (isNote) {
      true => _noteContent(rect, paint),
      false => _markContent(annotation.kind, quads, paint),
    };
    edits.update(number, {
      ..._words(annotation),
      'Rect': rect,
      'C': channels,
      'CA': annotation.opacity.clamp(0, 1).toDouble(),
      if (isNote) 'Name': const PdfName('Comment') else 'QuadPoints': quads,
      'AP': _look(annotation, rect, content),
    });
  }

  static List<double> _channels(int color) => [
    (color >> 16 & 255) / 255,
    (color >> 8 & 255) / 255,
    (color & 255) / 255,
  ];

  /// What makes every viewer draw [annotation] with [content].
  PdfDict _look(PdfAnnotation annotation, List<double> rect, String content) {
    final bytes = latin1.encode('/G gs\n$content');
    final opacity = annotation.opacity.clamp(0, 1).toDouble();
    final look = PdfStream(
      PdfDict({
        'Type': const PdfName('XObject'),
        'Subtype': const PdfName('Form'),
        'BBox': rect,
        'Resources': PdfDict({
          'ExtGState': PdfDict({
            'G': PdfDict({
              'ca': opacity,
              'CA': opacity,
              if (annotation.kind == PdfAnnotationKind.highlight)
                'BM': const PdfName('Multiply'),
            }, file),
          }, file),
        }, file),
      }, file),
      () => bytes,
    );
    return PdfDict({'N': addStream(edits, look)}, file);
  }

  /// Writes the drawing [annotation] into the object with [number].
  void _draw(int number, PdfAnnotation annotation, PdfPageNode page) {
    List<double> own(List<double> points) => [
      for (var i = 0; i + 1 < points.length; i += 2) ...[
        ...switch (toPageSpace(page, points[i], points[i + 1])) {
          (final x, final y) => [x, y],
        },
      ],
    ];

    final kind = annotation.kind;
    final width = math.max(0, annotation.lineWidth).toDouble();
    final strokes = [
      for (final stroke in annotation.strokes)
        if (stroke.length >= 2) own(stroke),
    ];
    final hasEnds =
        kind == PdfAnnotationKind.line || kind == PdfAnnotationKind.arrow;
    // Turned pages turn the box as well.
    final box = switch (kind) {
      PdfAnnotationKind.rectangle || PdfAnnotationKind.ellipse => boundsOf([
        own(annotation.boxes.sublist(0, 4)),
      ]),
      _ => boundsOf(strokes),
    };
    final slack = switch (kind) {
      PdfAnnotationKind.arrow => width + arrowReach(width),
      // With some room for soft edges.
      PdfAnnotationKind.ink || PdfAnnotationKind.line => width / 2 + 1,
      _ => width / 2,
    };
    final rect = [
      box[0] - slack,
      box[1] - slack,
      box[2] + slack,
      box[3] + slack,
    ];
    final inside = switch (kind) {
      PdfAnnotationKind.rectangle ||
      PdfAnnotationKind.ellipse => annotation.fillColor,
      _ => null,
    };
    final channels = _channels(annotation.color);
    final fill = switch (inside) {
      null => null,
      _ => _channels(inside),
    };
    final out = StringBuffer(
      '${channels.map(formatNumber).join(' ')} RG '
      '${formatNumber(width)} w 1 J 1 j\n',
    );
    if (fill != null) out.write('${fill.map(formatNumber).join(' ')} rg\n');
    _writePath(out, drawingPath(kind, strokes, box, width));
    out.write(switch ((fill != null, width > 0)) {
      (true, true) => 'B\n',
      (true, false) => 'f\n',
      (false, true) => 'S\n',
      (false, false) => 'n\n',
    });
    edits.update(number, {
      ..._words(annotation),
      'Rect': rect,
      'C': channels,
      'IC': fill,
      'CA': annotation.opacity.clamp(0, 1).toDouble(),
      'BS': PdfDict({'W': width, 'S': const PdfName('S')}, file),
      // Another program may have left some room, or clouds, around it.
      'RD': null,
      'BE': null,
      if (kind == PdfAnnotationKind.ink) 'InkList': strokes,
      if (hasEnds) ...{
        'L': strokes.first.sublist(0, 4),
        'LE': switch (kind) {
          PdfAnnotationKind.arrow => const [
            PdfName('None'),
            PdfName('OpenArrow'),
          ],
          _ => null,
        },
      },
      'AP': _look(annotation, rect, '$out'),
    });
  }

  static void _writePath(StringBuffer out, PathBuffer path) {
    var at = 0;
    void write(int count, String operator) {
      for (final end = at + count; at < end; at++) {
        out.write('${formatNumber(path.points[at])} ');
      }
      out.write('$operator\n');
    }

    for (var i = 0; i < path.verbCount; i++) {
      switch (path.verbs[i]) {
        case PathVerb.move:
          write(2, 'm');
        case PathVerb.line:
          write(2, 'l');
        case PathVerb.cubic:
          write(6, 'c');
        default:
          write(0, 'h');
      }
    }
  }

  static String _noteContent(List<double> rect, String paint) {
    final out = StringBuffer(
      'q 1 0 0 1 ${formatNumber(rect[0])} ${formatNumber(rect[1])} cm\n'
      '$paint rg 0.2 G 1 w\n',
    );
    for (var i = 0; i < noteOutline.length; i += 2) {
      final operator = switch (i) {
        0 => 'm',
        _ => 'l',
      };
      out.write(
        '${formatNumber(noteOutline[i])} '
        '${formatNumber(noteOutline[i + 1])} $operator\n',
      );
    }
    out.write('b\n4 9 m 16 9 l 4 12.5 m 16 12.5 l 4 16 m 16 16 l S\nQ\n');
    return out.toString();
  }

  static String _markContent(
    PdfAnnotationKind kind,
    List<double> quads,
    String paint,
  ) {
    final out = StringBuffer();
    String at(double x, double y) => '${formatNumber(x)} ${formatNumber(y)}';
    for (var i = 0; i + 7 < quads.length; i += 8) {
      // Top left, top right, bottom left, bottom right.
      final [x0, y0, x1, y1, x2, y2, x3, y3] = quads.sublist(i, i + 8);
      if (kind == PdfAnnotationKind.highlight) {
        out.write(
          '$paint rg ${at(x0, y0)} m ${at(x1, y1)} l '
          '${at(x3, y3)} l ${at(x2, y2)} l h f\n',
        );
        continue;
      }
      final height = math.sqrt(math.pow(x0 - x2, 2) + math.pow(y0 - y2, 2));
      final line = math.max(0.5, height / 16);
      out.write('$paint RG ${formatNumber(line)} w\n');
      (double, double) point(double along, double up) {
        final x = x2 + (x3 - x2) * along + (x0 - x2) * up;
        final y = y2 + (y3 - y2) * along + (y0 - y2) * up;
        return (x, y);
      }

      if (kind == PdfAnnotationKind.squiggly) {
        final width = math.sqrt(math.pow(x3 - x2, 2) + math.pow(y3 - y2, 2));
        final waves = math.max(1, (width / (line * 2)).round());
        for (var n = 0; n <= waves; n++) {
          final (x, y) = point(n / waves, switch (n.isOdd) {
            true => 0.12,
            false => 0.02,
          });
          final operator = switch (n) {
            0 => 'm',
            _ => 'l',
          };
          out.write('${at(x, y)} $operator\n');
        }
        out.write('S\n');
        continue;
      }
      final up = switch (kind) {
        PdfAnnotationKind.strikeout => 0.42,
        _ => 0.06,
      };
      final (ax, ay) = point(0, up);
      final (bx, by) = point(1, up);
      out.write('${at(ax, ay)} m ${at(bx, by)} l S\n');
    }
    return out.toString();
  }
}

final RegExp _date = RegExp(
  r'^(?:D:)?(\d{4})(\d\d)?(\d\d)?(\d\d)?(\d\d)?(\d\d)?'
  r"(?:([Z+-])(?:(\d\d)'?(\d\d)?)?)?",
);

/// The time that a string such as `D:20240131120000+02'00'` says.
DateTime? parseDate(String text) {
  final match = _date.firstMatch(text);
  if (match == null) return null;
  int part(int group, int other) =>
      int.tryParse(match.group(group) ?? '') ?? other;
  final time = DateTime.utc(
    part(1, 0),
    part(2, 1),
    part(3, 1),
    part(4, 0),
    part(5, 0),
    part(6, 0),
  );
  final offset = Duration(hours: part(8, 0), minutes: part(9, 0));
  return switch (match.group(7)) {
    '+' => time.subtract(offset),
    '-' => time.add(offset),
    _ => time,
  };
}

String formatDate(DateTime time) {
  final utc = time.toUtc();
  String two(int value) => '$value'.padLeft(2, '0');
  return 'D:${utc.year}${two(utc.month)}${two(utc.day)}'
      '${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
}
