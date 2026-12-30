import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/image/jpx_block.dart';
import 'package:fluffy_pdf/src/image/jpx_packets.dart';
import 'package:fluffy_pdf/src/image/jpx_wavelet.dart';

/// The samples of one component, which may be coarser than the image.
final class JpxPlane {
  JpxPlane(this.width, this.height, this.across, this.down, this.depth)
    : samples = Int32List(width * height);

  final int width;
  final int height;

  /// How many pixels of the image a sample stands for.
  final int across;
  final int down;

  /// The bits of a sample. All are from 0 up to `1 << depth`.
  final int depth;
  final Int32List samples;
}

typedef JpxPicture = ({int width, int height, List<JpxPlane> planes});

typedef _Component = ({int depth, bool isSigned, int across, int down});

/// How a component is coded.
final class _Coding {
  int levels = 0;
  int blockWidth = 6;
  int blockHeight = 6;
  int style = 0;
  bool isReversible = false;

  /// The size of precincts by level, as two exponents: down in the high bits.
  List<int> precincts = const [];

  int precinctWidth(int level) => switch (level < precincts.length) {
    true => precincts[level] & 15,
    false => 15,
  };

  int precinctHeight(int level) => switch (level < precincts.length) {
    true => precincts[level] >> 4,
    false => 15,
  };
}

/// The steps that the numbers of a component were rounded to.
final class _Steps {
  int guard = 0;

  /// 0 for none, 1 if all follow from the first, or 2.
  int kind = 0;

  /// The step of each band: an exponent, and below it 11 bits of a fraction.
  List<int> steps = const [];
}

/// What headers say. That of a tile starts as a copy of the main one.
final class _Settings {
  _Settings(int count)
    : codings = List.filled(count, null),
      steps = List.filled(count, null);

  _Settings.of(_Settings other)
    : codings = [...other.codings],
      steps = [...other.steps],
      order = other.order,
      layers = other.layers,
      isMixed = other.isMixed,
      hasEnds = other.hasEnds,
      coding = other.coding,
      step = other.step,
      changes = [...other.changes];

  /// What only some components have.
  final List<_Coding?> codings;
  final List<_Steps?> steps;
  _Coding coding = _Coding();
  _Steps step = _Steps();
  int order = 0;
  int layers = 1;

  /// Whether the first three components are a color together.
  bool isMixed = false;
  bool hasEnds = false;
  List<_Change> changes = [];
}

/// A part of the packets, in an order of its own.
typedef _Change = ({
  int firstLevel,
  int firstComponent,
  int endLayer,
  int endLevel,
  int endComponent,
  int order,
});

final class _Tile {
  _Tile(this.settings);

  final _Settings settings;
  final BytesBuilder packets = BytesBuilder(copy: false);
}

/// How many more blocks and precincts a tile may have. Each is an object, and a
/// damaged header can ask for billions.
final class _Budget {
  int _left = 1 << 20;

  void take(int across, int down) {
    // Both are checked first, as their product may not fit a number.
    if (across > _left || down > _left || across * down > _left) {
      throw RangeError('Too many JPEG 2000 blocks');
    }
    _left -= across * down;
  }
}

/// One band of a level: where it goes and what its numbers mean.
typedef _Band = ({
  int kind,
  int left,
  int top,
  int toX,
  int toY,
  int planes,
  double step,
  List<CodeBlock> blocks,
});

/// Decodes a JPEG 2000 codestream. ITU-T T.800.
final class JpxCodestream {
  JpxCodestream(this._bytes);

  /// Larger pictures are not decoded.
  static const int _maxSamples = 1 << 27;

  /// Pictures up to this size are decoded however small their file is.
  static const int _plainSamples = 1 << 25;

  /// How many samples a byte may stand for in larger ones. Real scans stay
  /// far below; a damaged size does not.
  static const int _samplesPerByte = 1024;

  final Uint8List _bytes;
  int _left = 0;
  int _top = 0;
  int _right = 0;
  int _bottom = 0;
  int _tileLeft = 0;
  int _tileTop = 0;
  int _tileWidth = 0;
  int _tileHeight = 0;
  final List<_Component> _components = [];
  final Map<int, _Tile> _tiles = {};
  late final _Settings _main;
  final BlockDecoder _decoder = BlockDecoder();

  int _short(int at) => _bytes[at] << 8 | _bytes[at + 1];
  int _long(int at) => _short(at) << 16 | _short(at + 2);

  /// The width and the height of the picture.
  (int, int) get size => (_right - _left, _bottom - _top);

  int get componentCount => _components.length;

  /// Reads all headers. Returns false if this is no codestream.
  bool open(int start) {
    var at = start;
    if (at + 4 > _bytes.length || _short(at) != 0xFF4F) return false;
    at += 2;
    if (_short(at) != 0xFF51 || !_readSize(at + 2)) return false;
    _main = _Settings(_components.length);
    at += 2 + _short(at + 2);
    try {
      while (at + 4 <= _bytes.length) {
        final marker = _short(at);
        if (marker == 0xFFD9) break;
        if (marker == 0xFF90) {
          final next = _readTilePart(at);
          if (next == null) break;
          at = next;
          continue;
        }
        _readSegment(marker, at + 2, _main);
        at += 2 + _short(at + 2);
      }
    } on RangeError {
      // What is there of a cut file is drawn.
    }
    return _tiles.isNotEmpty;
  }

  bool _readSize(int at) {
    _right = _long(at + 4);
    _bottom = _long(at + 8);
    _left = _long(at + 12);
    _top = _long(at + 16);
    _tileWidth = _long(at + 20);
    _tileHeight = _long(at + 24);
    _tileLeft = _long(at + 28);
    _tileTop = _long(at + 32);
    final count = _short(at + 36);
    for (var i = 0; i < count; i++) {
      final from = at + 38 + i * 3;
      _components.add((
        depth: (_bytes[from] & 127) + 1,
        isSigned: _bytes[from] > 127,
        across: _bytes[from + 1],
        down: _bytes[from + 2],
      ));
    }
    return count > 0 &&
        _right > _left &&
        _bottom > _top &&
        _tileWidth > 0 &&
        _tileHeight > 0 &&
        _tileLeft < _right &&
        _tileTop < _bottom &&
        _components.every((c) => c.across > 0 && c.down > 0 && c.depth <= 24);
  }

  /// Reads the part of a tile at [at] and returns where it ends.
  int? _readTilePart(int at) {
    final index = _short(at + 4);
    final length = _long(at + 6);
    var end = at + length;
    if (length < 14 || end > _bytes.length) end = _bytes.length;
    final tile = _tiles[index] ??= _Tile(_Settings.of(_main));
    var from = at + 2 + _short(at + 2);
    while (_short(from) != 0xFF93) {
      if (_short(from) == 0xFF61) return null;
      _readSegment(_short(from), from + 2, tile.settings);
      from += 2 + _short(from + 2);
      if (from + 2 > end) return end;
    }
    tile.packets.add(Uint8List.sublistView(_bytes, from + 2, end));
    return end;
  }

  void _readSegment(int marker, int at, _Settings settings) {
    final end = at + _short(at);
    final wide = switch (_components.length > 256) {
      true => 2,
      false => 1,
    };
    int number(int at) => switch (wide == 2) {
      true => _short(at),
      false => _bytes[at],
    };
    switch (marker) {
      case 0xFF52:
        final flags = _bytes[at + 2];
        settings
          ..hasEnds = flags & 4 != 0
          ..order = _bytes[at + 3]
          ..layers = _short(at + 4)
          ..isMixed = _bytes[at + 6] == 1
          ..coding = _coding(at + 7, hasPrecincts: flags & 1 != 0);
      case 0xFF53:
        final component = number(at + 2);
        if (component >= _components.length) return;
        settings.codings[component] = _coding(
          at + 3 + wide,
          hasPrecincts: _bytes[at + 2 + wide] & 1 != 0,
        );
      case 0xFF5C:
        settings.step = _steps(at + 2, end);
      case 0xFF5D:
        final component = number(at + 2);
        if (component >= _components.length) return;
        settings.steps[component] = _steps(at + 2 + wide, end);
      case 0xFF5F:
        settings.changes = [
          for (var i = at + 2; i + 5 + wide * 2 <= end; i += 5 + wide * 2)
            (
              firstLevel: _bytes[i],
              firstComponent: number(i + 1),
              endLayer: _short(i + 1 + wide),
              endLevel: _bytes[i + 3 + wide],
              endComponent: switch (number(i + 4 + wide)) {
                0 => _components.length,
                final value => value,
              },
              order: _bytes[i + 4 + wide * 2],
            ),
        ];
    }
  }

  _Coding _coding(int at, {required bool hasPrecincts}) {
    final coding = _Coding()
      ..levels = math.min(32, _bytes[at])
      ..blockWidth = (_bytes[at + 1] & 15) + 2
      ..blockHeight = (_bytes[at + 2] & 15) + 2
      ..style = _bytes[at + 3]
      ..isReversible = _bytes[at + 4] == 1;
    if (hasPrecincts) {
      coding.precincts = _bytes.sublist(at + 5, at + 6 + coding.levels);
    }
    return coding;
  }

  _Steps _steps(int at, int end) {
    final kind = _bytes[at] & 31;
    return _Steps()
      ..guard = _bytes[at] >> 5
      ..kind = kind
      ..steps = [
        if (kind == 0)
          for (var i = at + 1; i < end; i++) _bytes[i] >> 3 << 11
        else
          for (var i = at + 1; i + 1 < end; i += 2) _short(i),
      ];
  }

  /// How often the size of the picture can be halved without decoding more
  /// than that.
  int get maxReduction {
    var least = 32;
    for (final settings in [_main, for (final t in _tiles.values) t.settings]) {
      for (var i = 0; i < _components.length; i++) {
        least = math.min(
          least,
          (settings.codings[i] ?? settings.coding).levels,
        );
      }
    }
    return least;
  }

  /// Decodes the picture at its size halved [reduction] times.
  JpxPicture? decode(int reduction) {
    final width = ceilShift(_right, reduction) - ceilShift(_left, reduction);
    final height = ceilShift(_bottom, reduction) - ceilShift(_top, reduction);
    final most = math.min(
      _maxSamples,
      math.max(_plainSamples, _bytes.length * _samplesPerByte),
    );
    // Each side is checked first, as the product may not fit a number.
    if (width > most || height > most) return null;
    if (width * height > most ~/ _components.length) return null;
    int across(int x, _Component c) =>
        ceilShift(ceilDivide(x, c.across), reduction);
    int down(int y, _Component c) =>
        ceilShift(ceilDivide(y, c.down), reduction);
    final planes = [
      for (final c in _components)
        JpxPlane(
          math.max(1, across(_right, c) - across(_left, c)),
          math.max(1, down(_bottom, c) - down(_top, c)),
          c.across,
          c.down,
          c.depth,
        ),
    ];
    final tilesAcross = ceilDivide(_right - _tileLeft, _tileWidth);
    for (final MapEntry(:key, value: tile) in _tiles.entries) {
      final column = key % tilesAcross;
      final row = key ~/ tilesAcross;
      final left = math.max(_left, _tileLeft + column * _tileWidth);
      final top = math.max(_top, _tileTop + row * _tileHeight);
      final right = math.min(_right, _tileLeft + (column + 1) * _tileWidth);
      final bottom = math.min(_bottom, _tileTop + (row + 1) * _tileHeight);
      if (left >= right || top >= bottom) continue;
      final budget = _Budget();
      final parts = [
        for (final (i, c) in _components.indexed)
          _TilePart(
            budget: budget,
            component: i,
            coding: tile.settings.codings[i] ?? tile.settings.coding,
            steps: tile.settings.steps[i] ?? tile.settings.step,
            depth: c.depth,
            across: c.across,
            down: c.down,
            tileLeft: left,
            tileTop: top,
            left: ceilDivide(left, c.across),
            top: ceilDivide(top, c.down),
            right: ceilDivide(right, c.across),
            bottom: ceilDivide(bottom, c.down),
          ),
      ];
      _readPackets(tile, parts);
      final data = [for (final part in parts) part.decode(_decoder, reduction)];
      if (tile.settings.isMixed && data.length > 2) _unmix(data);
      for (final (i, c) in _components.indexed) {
        _place(data[i], parts[i], planes[i], c, reduction);
      }
    }
    return (width: width, height: height, planes: planes);
  }

  void _readPackets(_Tile tile, List<_TilePart> parts) {
    final bytes = tile.packets.toBytes();
    final settings = tile.settings;
    final all = [for (final part in parts) ...part.precincts];
    final changes = switch (settings.changes) {
      [] => [
        (
          firstLevel: 0,
          firstComponent: 0,
          endLayer: settings.layers,
          endLevel: 33,
          endComponent: parts.length,
          order: settings.order,
        ),
      ],
      final list => list,
    };
    var at = 0;
    try {
      for (final change in changes) {
        final chosen = [
          for (final p in all)
            if (p.level >= change.firstLevel &&
                p.level < change.endLevel &&
                p.component >= change.firstComponent &&
                p.component < change.endComponent)
              p,
        ];
        _sort(chosen, change.order);
        final layers = math.min(change.endLayer, settings.layers);
        void read(Precinct precinct) => at = precinct.read(
          bytes,
          at,
          bytes.length,
          hasEnds: settings.hasEnds,
        );
        switch (change.order) {
          case 0:
            for (var layer = 0; layer < layers; layer++) {
              for (final p in chosen) {
                if (p.layer == layer) read(p);
              }
            }
          case 1:
            for (var from = 0; from < chosen.length;) {
              var to = from;
              while (to < chosen.length &&
                  chosen[to].level == chosen[from].level) {
                to++;
              }
              for (var layer = 0; layer < layers; layer++) {
                for (var i = from; i < to; i++) {
                  if (chosen[i].layer == layer) read(chosen[i]);
                }
              }
              from = to;
            }
          default:
            for (final p in chosen) {
              while (p.layer < layers) {
                read(p);
              }
            }
        }
      }
    } on FormatException {
      // The rest is cut off or damaged. What came before is enough to draw.
    } on RangeError {
      // The same.
    }
  }

  /// Sorts [precincts] by the order their packets come in, apart from layers.
  static void _sort(List<Precinct> precincts, int order) {
    int by(List<int Function(Precinct)> keys, Precinct a, Precinct b) {
      for (final key in keys) {
        final difference = key(a) - key(b);
        if (difference != 0) return difference;
      }
      return a.index - b.index;
    }

    int level(Precinct p) => p.level;
    int component(Precinct p) => p.component;
    int x(Precinct p) => p.x;
    int y(Precinct p) => p.y;
    final keys = switch (order) {
      2 => [level, y, x, component],
      3 => [y, x, component, level],
      4 => [component, y, x, level],
      _ => [level, component],
    };
    precincts.sort((a, b) => by(keys, a, b));
  }

  /// Turns the first three of [data] back into red, green and blue.
  static void _unmix(List<List<num>> data) {
    switch ((data[0], data[1], data[2])) {
      case (final Int32List a, final Int32List b, final Int32List c)
          when a.length == b.length && a.length == c.length:
        for (var i = 0; i < a.length; i++) {
          final green = a[i] - ((b[i] + c[i]) >> 2);
          a[i] = c[i] + green;
          c[i] = b[i] + green;
          b[i] = green;
        }
      case (final Float32List a, final Float32List b, final Float32List c)
          when a.length == b.length && a.length == c.length:
        for (var i = 0; i < a.length; i++) {
          final y = a[i];
          final blue = b[i];
          final red = c[i];
          a[i] = y + 1.402 * red;
          b[i] = y - 0.344136 * blue - 0.714136 * red;
          c[i] = y + 1.772 * blue;
        }
    }
  }

  void _place(
    List<num> data,
    _TilePart part,
    JpxPlane plane,
    _Component component,
    int reduction,
  ) {
    final width = part.widthAt(reduction);
    final height = part.heightAt(reduction);
    final left =
        ceilShift(part.left, reduction) -
        ceilShift(ceilDivide(_left, component.across), reduction);
    final top =
        ceilShift(part.top, reduction) -
        ceilShift(ceilDivide(_top, component.down), reduction);
    final largest = (1 << component.depth) - 1;
    // Samples with a sign are moved to where the others are.
    final middle = 1 << (component.depth - 1);
    final out = plane.samples;
    for (var y = 0; y < height; y++) {
      var to = (top + y) * plane.width + left;
      final from = y * width;
      switch (data) {
        case final Int32List values:
          for (var i = from; i < from + width; i++, to++) {
            final value = values[i] + middle;
            out[to] = math.max(0, math.min(value, largest));
          }
        case final Float32List values:
          for (var i = from; i < from + width; i++, to++) {
            final value = (values[i] + middle + 0.5).floor();
            out[to] = math.max(0, math.min(value, largest));
          }
      }
    }
  }
}

/// A component within a tile.
final class _TilePart {
  _TilePart({
    required _Budget budget,
    required this.component,
    required this.coding,
    required this.steps,
    required this.depth,
    required this.across,
    required this.down,
    required this.tileLeft,
    required this.tileTop,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  }) {
    for (var level = 0; level <= coding.levels; level++) {
      _addLevel(level, budget);
    }
  }

  final int component;
  final _Coding coding;
  final _Steps steps;
  final int depth;
  final int across;
  final int down;
  final int tileLeft;
  final int tileTop;
  final int left;
  final int top;
  final int right;
  final int bottom;
  final List<Precinct> precincts = [];
  final List<List<_Band>> _levels = [];

  int widthAt(int reduction) =>
      ceilShift(right, reduction) - ceilShift(left, reduction);
  int heightAt(int reduction) =>
      ceilShift(bottom, reduction) - ceilShift(top, reduction);

  (int, double) _planesOf(int level, int kind) {
    final index = switch (level) {
      0 => 0,
      _ => level * 3 - 3 + kind,
    };
    final list = steps.steps;
    if (list.isEmpty) return (0, 0);
    var step = 0;
    if (steps.kind == 1) {
      // All steps follow from the first, halved with each level.
      final lower = math.max(0, level - 1);
      step = list[0] - (lower << 11);
    } else if (index < list.length) {
      step = list[index];
    }
    final exponent = step >> 11;
    final planes = steps.guard + exponent - 1;
    if (coding.isReversible) return (planes, 1);
    final gain = switch (kind) {
      0 => 0,
      3 => 2,
      _ => 1,
    };
    final size =
        math.pow(2, depth + gain - exponent) * (1 + (step & 2047) / 2048);
    return (planes, size);
  }

  void _addLevel(int level, _Budget budget) {
    final up = coding.levels - level;
    final levelLeft = ceilShift(left, up);
    final levelTop = ceilShift(top, up);
    final levelRight = ceilShift(right, up);
    final levelBottom = ceilShift(bottom, up);
    final bands = <_Band>[];
    _levels.add(bands);
    // The low half is what the levels before have made.
    final lowWidth = ceilShift(right, up + 1) - ceilShift(left, up + 1);
    final lowHeight = ceilShift(bottom, up + 1) - ceilShift(top, up + 1);
    final kinds = switch (level) {
      0 => const [0],
      _ => const [1, 2, 3],
    };
    final edges = <(int, int, int, int)>[];
    for (final kind in kinds) {
      final depth = switch (level == 0) {
        true => up,
        false => up + 1,
      };
      int edge(int value, int isHigh) {
        if (level == 0) return ceilShift(value, depth);
        return ceilShift(value - (isHigh << (depth - 1)), depth);
      }

      final bandLeft = edge(left, kind & 1);
      final bandTop = edge(top, kind >> 1);
      edges.add((
        bandLeft,
        bandTop,
        edge(right, kind & 1),
        edge(bottom, kind >> 1),
      ));
      final (planes, step) = _planesOf(level, kind);
      bands.add((
        kind: kind,
        left: bandLeft,
        top: bandTop,
        toX: switch (kind & 1 == 1) {
          true => lowWidth,
          false => 0,
        },
        toY: switch (kind > 1) {
          true => lowHeight,
          false => 0,
        },
        planes: planes,
        step: step,
        blocks: [],
      ));
    }
    if (levelRight <= levelLeft || levelBottom <= levelTop) return;
    final wide = coding.precinctWidth(level);
    final high = coding.precinctHeight(level);
    final firstX = levelLeft >> wide;
    final firstY = levelTop >> high;
    final countX = ceilShift(levelRight, wide) - firstX;
    final countY = ceilShift(levelBottom, high) - firstY;
    budget.take(countX, countY);
    // Bands have half the size of their level, except the first.
    final half = switch (level == 0) {
      true => 0,
      false => 1,
    };
    final spanX = math.max(0, wide - half);
    final spanY = math.max(0, high - half);
    final blockX = math.min(coding.blockWidth, spanX);
    final blockY = math.min(coding.blockHeight, spanY);
    for (var py = 0; py < countY; py++) {
      for (var px = 0; px < countX; px++) {
        final grids = <BlockGrid>[];
        for (final (i, band) in bands.indexed) {
          final (x0, y0, x1, y1) = edges[i];
          final fromX = math.max(x0, (firstX + px) << spanX);
          final fromY = math.max(y0, (firstY + py) << spanY);
          final toX = math.min(x1, (firstX + px + 1) << spanX);
          final toY = math.min(y1, (firstY + py + 1) << spanY);
          if (fromX >= toX || fromY >= toY) continue;
          final blocks = <CodeBlock>[];
          final firstColumn = fromX >> blockX;
          final endColumn = ceilShift(toX, blockX);
          final firstRow = fromY >> blockY;
          final endRow = ceilShift(toY, blockY);
          budget.take(endColumn - firstColumn, endRow - firstRow);
          for (var y = firstRow; y < endRow; y++) {
            for (var x = firstColumn; x < endColumn; x++) {
              blocks.add(
                CodeBlock(
                  math.max(fromX, x << blockX),
                  math.max(fromY, y << blockY),
                  math.min(toX, (x + 1) << blockX),
                  math.min(toY, (y + 1) << blockY),
                ),
              );
            }
          }
          band.blocks.addAll(blocks);
          grids.add(BlockGrid(endColumn - firstColumn, blocks));
        }
        precincts.add(
          Precinct(
            component,
            level,
            py * countX + px,
            math.max(tileLeft, ((firstX + px) << (wide + up)) * across),
            math.max(tileTop, ((firstY + py) << (high + up)) * down),
            grids,
            coding.style,
          ),
        );
      }
    }
  }

  /// The numbers of the component at its size halved [reduction] times.
  List<num> decode(BlockDecoder decoder, int reduction) {
    final width = widthAt(reduction);
    final height = heightAt(reduction);
    final size = math.max(0, width * height);
    final List<num> data = switch (coding.isReversible) {
      true => Int32List(size),
      false => Float32List(size),
    };
    if (size == 0) return data;
    final last = coding.levels - reduction;
    for (var level = 0; level <= last; level++) {
      for (final band in _levels[level]) {
        for (final block in band.blocks) {
          if (block.passes > 0) _decodeBlock(decoder, block, band, data, width);
        }
      }
      if (level == 0) continue;
      final up = coding.levels - level;
      joinLevel(
        data,
        width,
        ceilShift(left, up),
        ceilShift(top, up),
        ceilShift(right, up) - ceilShift(left, up),
        ceilShift(bottom, up) - ceilShift(top, up),
      );
    }
    return data;
  }

  void _decodeBlock(
    BlockDecoder decoder,
    CodeBlock block,
    _Band band,
    List<num> data,
    int stride,
  ) {
    final width = block.right - block.left;
    final height = block.bottom - block.top;
    final planes = band.planes - block.zeroPlanes;
    if (planes <= 0 || planes > 30) return;
    final values = decoder.decode(
      block.segments,
      width: width,
      height: height,
      band: band.kind,
      planes: planes,
      style: coding.style,
    );
    var from = 0;
    for (var y = 0; y < height; y++) {
      var to =
          (band.toY + block.top - band.top + y) * stride +
          band.toX +
          block.left -
          band.left;
      switch (data) {
        case final Int32List out:
          for (var x = 0; x < width; x++) {
            out[to++] = values[from++] ~/ 2;
          }
        case final Float32List out:
          final step = band.step / 2;
          for (var x = 0; x < width; x++) {
            out[to++] = values[from++] * step;
          }
      }
    }
  }
}
