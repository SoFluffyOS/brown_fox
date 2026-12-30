import 'dart:typed_data';

import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// A page with the attributes it inherits filled in.
final class PdfPageNode {
  PdfPageNode._(this.dict, this.resources, this.box, this.rotation);

  factory PdfPageNode(PdfDict dict) {
    final media = _box(_inherited(dict, 'MediaBox'), dict) ?? _letter;
    final crop = _box(_inherited(dict, 'CropBox'), dict);
    final turns = switch (_inherited(dict, 'Rotate')) {
      final num value => (value / 90).round() % 4,
      _ => 0,
    };
    return PdfPageNode._(
      dict,
      switch (_inherited(dict, 'Resources')) {
        final PdfDict value => value,
        _ => PdfDict({}, dict.resolver),
      },
      _cropped(media, crop),
      turns,
    );
  }

  static final Float64List _letter = Float64List.fromList([0, 0, 612, 792]);

  final PdfDict dict;
  final PdfDict resources;

  /// Left, bottom, right and top of the visible part, in page space.
  final Float64List box;

  /// How many quarter turns clockwise the page is shown at.
  final int rotation;

  double get _boxWidth => box[2] - box[0];
  double get _boxHeight => box[3] - box[1];

  double get width => switch (rotation.isOdd) {
    true => _boxHeight,
    false => _boxWidth,
  };

  double get height => switch (rotation.isOdd) {
    true => _boxWidth,
    false => _boxHeight,
  };

  /// The matrix from page space to points from the top left corner.
  Float64List get matrix => Float64List.fromList(switch (rotation) {
    1 => [0, 1, 1, 0, -box[1], -box[0]],
    2 => [-1, 0, 0, 1, box[2], -box[1]],
    3 => [0, -1, -1, 0, box[3], box[2]],
    _ => [1, 0, 0, -1, -box[0], box[3]],
  });

  static Object? _inherited(PdfDict dict, String key) {
    PdfDict? node = dict;
    for (var depth = 0; node != null && depth < 64; depth++) {
      final value = node[key];
      if (value != null) return value;
      node = node.dict('Parent');
    }
    return null;
  }

  static Float64List? _box(Object? value, PdfDict dict) {
    if (value is! List<Object?>) return null;
    final numbers = PdfDict.asNumbers([
      for (final item in value) dict.resolver.resolve(item),
    ]);
    if (numbers == null || numbers.length < 4) return null;
    final [a, b, c, d, ...] = numbers;
    final box = Float64List.fromList([
      if (a < c) ...[a, b] else ...[c, b],
      if (a < c) ...[c, d] else ...[a, d],
    ]);
    if (box[1] > box[3]) {
      final bottom = box[3];
      box[3] = box[1];
      box[1] = bottom;
    }
    if (box[2] - box[0] < 0.01 || box[3] - box[1] < 0.01) return null;
    return box;
  }

  static Float64List _cropped(Float64List media, Float64List? crop) {
    if (crop == null) return media;
    final left = crop[0].clamp(media[0], media[2]);
    final bottom = crop[1].clamp(media[1], media[3]);
    final right = crop[2].clamp(media[0], media[2]);
    final top = crop[3].clamp(media[1], media[3]);
    if (right - left < 0.01 || top - bottom < 0.01) return media;
    return Float64List.fromList([left, bottom, right, top]);
  }
}

/// Finds pages by number without reading the ones before them.
final class PageTree {
  PageTree(this.file) {
    final root = file.catalog.dict('Pages');
    final declared = root?.integer('Count') ?? 0;
    // Each page is an object, so a larger count is a lie.
    if (root != null && declared > 0 && declared <= file.objectCount) {
      _count = declared;
      if (_descend(0) != null && _descend(declared - 1) != null) return;
    }
    _flatten();
  }

  final PdfFile file;
  int _count = 0;
  List<(int, PdfDict)>? _pages;
  final Map<int, PdfPageNode> _nodes = {};

  int get length => _count;

  /// The page at [index], or null if it is missing.
  PdfPageNode? operator [](int index) {
    final known = _nodes[index];
    if (known != null) return known;
    if (index < 0 || index >= _count) return null;
    final found = _find(index);
    if (found == null) return null;
    return _nodes[index] = PdfPageNode(found.$2);
  }

  (int, PdfDict)? _find(int index) {
    final pages = _pages;
    if (pages == null) return _descend(index);
    final (number, dict) = pages[index];
    // It may have been changed since.
    return switch (file.object(number)) {
      final PdfDict current when number > 0 => (number, current),
      _ => (number, dict),
    };
  }

  /// The number of the object that is the page at [index], or 0.
  int numberOf(int index) => _find(index)?.$1 ?? 0;

  /// Reads the page at [index] again, because it was changed.
  void forget(int index) => _nodes.remove(index);

  /// The number of the page that is the object [ref], or -1.
  int indexOf(PdfRef ref) {
    // Walk up, adding what comes before the node at each level.
    var number = ref.number;
    var node = file.resolve(ref);
    var index = 0;
    for (var depth = 0; node is PdfDict && depth < 64; depth++) {
      final parentRef = node.raw('Parent');
      final parent = node.dict('Parent');
      if (parent == null) {
        if (node.has('Kids') && index < _count) return index;
        return -1;
      }
      final kids = parent['Kids'];
      if (kids is! List<Object?>) return -1;
      final isFlat = parent.integer('Count') == kids.length;
      var isFound = false;
      for (final kid in kids) {
        if (kid is PdfRef && kid.number == number) {
          isFound = true;
          break;
        }
        index += switch (isFlat) {
          true => 1,
          false => _size(file.resolve(kid)),
        };
      }
      if (!isFound || parentRef is! PdfRef) return -1;
      number = parentRef.number;
      node = parent;
    }
    return -1;
  }

  static int _size(Object? node) {
    if (node is! PdfDict) return 0;
    if (!node.has('Kids')) return 1;
    return node.integer('Count') ?? 0;
  }

  (int, PdfDict)? _descend(int index) {
    var node = file.catalog.dict('Pages');
    var left = index;
    for (var depth = 0; node != null && depth < 64; depth++) {
      final kids = node['Kids'];
      if (kids is! List<Object?>) return null;
      // As many kids as pages: every kid is a page.
      if (node.integer('Count') == kids.length) {
        if (left >= kids.length) return null;
        final kid = file.resolve(kids[left]);
        if (kid is! PdfDict || kid.has('Kids')) return null;
        return (_number(kids[left]), kid);
      }
      PdfDict? next;
      for (final item in kids) {
        final kid = file.resolve(item);
        if (kid is! PdfDict) return null;
        final size = _size(kid);
        if (left < size) {
          if (!kid.has('Kids')) return (_number(item), kid);
          next = kid;
          break;
        }
        left -= size;
      }
      node = next;
    }
    return null;
  }

  static int _number(Object? ref) => switch (ref) {
    PdfRef(:final number) => number,
    _ => 0,
  };

  /// Walks the whole tree, for files whose counts are wrong.
  void _flatten() {
    final pages = <(int, PdfDict)>[];
    final seen = <PdfDict>{};
    void walk(Object? ref, int depth) {
      final node = file.resolve(ref);
      if (node is! PdfDict || depth > 64 || !seen.add(node)) return;
      final kids = node['Kids'];
      if (kids is List<Object?>) {
        for (final kid in kids) {
          walk(kid, depth + 1);
        }
        return;
      }
      pages.add((_number(ref), node));
    }

    walk(file.catalog.raw('Pages'), 0);
    if (pages.isEmpty) {
      for (var number = 0; number < file.objectCount; number++) {
        final value = file.object(number);
        if (value is PdfDict && value.name('Type') == 'Page') {
          pages.add((number, value));
        }
      }
    }
    _pages = pages;
    _count = pages.length;
  }
}
