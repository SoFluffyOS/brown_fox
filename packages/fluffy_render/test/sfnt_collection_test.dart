import 'dart:typed_data';

import 'package:fluffy_render/fluffy_render.dart';
import 'package:flutter_test/flutter_test.dart';

/// A collection of two faces, each one table `abcd` holding its own bytes.
Uint8List _collection() {
  final out = BytesBuilder();
  void u32(int value) => out.add([
    value >> 24 & 0xFF,
    value >> 16 & 0xFF,
    value >> 8 & 0xFF,
    value & 0xFF,
  ]);
  void u16(int value) => out.add([value >> 8 & 0xFF, value & 0xFF]);
  out.add('ttcf'.codeUnits);
  u32(0x00010000);
  u32(2);
  // Offsets of the two offset tables, then each table's data.
  const first = 20;
  const second = first + 28;
  const data = second + 28;
  u32(first);
  u32(second);
  for (final (face, dataAt) in [(0, data), (1, data + 4)]) {
    u32(0x00010000);
    u16(1);
    u16(16);
    u16(0);
    u16(0);
    out.add('abcd'.codeUnits);
    u32(face);
    u32(dataAt);
    u32(face + 1);
  }
  out
    ..add([0x11, 0, 0, 0])
    ..add([0x22, 0x23, 0, 0]);
  return out.toBytes();
}

/// A font file that counts the bytes read from it.
final class _CountingFile implements FontFile {
  _CountingFile(this.bytes, {this.failsFrom});

  final Uint8List bytes;

  /// Where reads start to fail, as of a file cut short on disk.
  final int? failsFrom;
  final List<(int, int)> reads = [];
  var closed = false;

  @override
  int get length => bytes.length;

  @override
  bool readInto(int offset, Uint8List target, int start, int end) {
    reads.add((offset, end - start));
    if (failsFrom case final cut? when offset >= cut) return false;
    target.setRange(start, end, bytes, offset);
    return true;
  }

  @override
  void close() => closed = true;
}

/// Buffers that start full of stray bytes, as memory of the C library may,
/// and count what was given out and handed back.
final class _DirtyBuffers implements FontBuffers {
  final List<Uint8List> given = [];
  final List<Uint8List> released = [];

  @override
  Uint8List? allocate(int length) {
    final buffer = Uint8List(length)..fillRange(0, length, 0xAA);
    given.add(buffer);
    return buffer;
  }

  @override
  void release(Uint8List buffer) => released.add(buffer);
}

void main() {
  test('a face is read straight into a buffer the host gives', () {
    final bytes = _collection();
    final buffers = _DirtyBuffers();
    final face = SfntCollection.read(_CountingFile(bytes), 1, buffers: buffers);
    expect(buffers.given, hasLength(1));
    expect(identical(face, buffers.given.single), isTrue);
    // The padding after a table is zero, whatever the buffer held.
    expect(face, SfntCollection.face(bytes, 1));
    expect(buffers.released, isEmpty);
  });

  test('a buffer a face could not be read into is handed back', () {
    final bytes = _collection();
    final buffers = _DirtyBuffers();
    final damaged = _CountingFile(bytes, failsFrom: 20 + 28 + 28);
    expect(SfntCollection.read(damaged, 1, buffers: buffers), isNull);
    expect(buffers.released, buffers.given);
  });

  test('a loaded face is handed back once the text engine has it', () {
    final bytes = _collection();
    final buffers = _DirtyBuffers();
    final registered = <int>[];
    final loader = SystemFontLoader(
      open: (path) => _CountingFile(bytes),
      buffers: buffers,
      register: (face, family) => registered.add(face.length),
    );
    final face = SystemFontFace(
      path: '/f/pair.ttc',
      index: 1,
      families: ['Pair'],
      coverage: CodepointCoverage('20-7e'),
    );
    expect(loader.load(face), isTrue);
    expect(registered, [buffers.given.single.length]);
    expect(buffers.released, buffers.given);
    expect(loader.loadedBytes, registered.single);
  });

  test('a face of a collection is read without the rest of the file', () {
    final bytes = _collection();
    final file = _CountingFile(bytes);
    final face = SfntCollection.read(file, 1);
    expect(face, isNotNull);
    if (face == null) return;
    expect(face, SfntCollection.face(bytes, 1));
    // The first face's own table, at the start of the data, is never read.
    const firstTableAt = 20 + 28 + 28;
    expect(
      file.reads.any(
        (read) => read.$1 <= firstTableAt && read.$1 + read.$2 > firstTableAt,
      ),
      isFalse,
    );
    expect(
      file.reads.fold<int>(0, (sum, read) => sum + read.$2),
      lessThan(bytes.length),
    );
  });

  test('the loader opens a face, reads it and lets the file go', () {
    final file = _CountingFile(_collection());
    final registered = <Uint8List>[];
    final loader = SystemFontLoader(
      open: (path) => file,
      register: (bytes, family) => registered.add(bytes),
    );
    final face = SystemFontFace(
      path: '/fonts/pair.ttc',
      index: 1,
      families: const ['Pair'],
      coverage: CodepointCoverage('20-7e'),
    );
    expect(loader.load(face), isTrue);
    expect(file.closed, isTrue);
    expect(registered.single, SfntCollection.face(file.bytes, 1));
  });

  test('a face is taken out of a collection as a font of its own', () {
    final bytes = _collection();
    expect(SfntCollection.isCollection(bytes), isTrue);
    final face = SfntCollection.face(bytes, 1);
    expect(face, isNotNull);
    if (face == null) return;
    expect(SfntCollection.isCollection(face), isFalse);
    final view = ByteData.sublistView(face);
    expect(view.getUint16(4), 1);
    final offset = view.getUint32(12 + 8);
    final length = view.getUint32(12 + 12);
    expect(length, 2);
    expect(face.sublist(offset, offset + length), [0x22, 0x23]);
  });

  test('a plain font file is its own face, a missing face nothing', () {
    final plain = Uint8List.fromList([0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    expect(SfntCollection.face(plain, 0), same(plain));
    expect(SfntCollection.face(_collection(), 2), isNull);
  });

  test('a face that cannot be read is not tried again', () {
    var reads = 0;
    final loader = SystemFontLoader(
      read: (path) {
        reads++;
        return null;
      },
      register: (bytes, family) {},
    );
    final face = SystemFontFace(
      path: '/missing.ttf',
      index: 0,
      families: const ['Missing'],
      coverage: CodepointCoverage('20-7e'),
    );
    expect(loader.load(face), isFalse);
    expect(loader.load(face), isFalse);
    expect(reads, 1);
    expect(loader.loadedFaces, 0);
  });
}
