import 'dart:typed_data';

import 'package:fluffy_pdf/src/crypto/digests.dart';
import 'package:fluffy_pdf/src/edit/object_writer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/pdf_file.dart';

/// The bytes of [file] with the changes made to it.
///
/// They are added at the end, as PDF means it: what was there stays as it is,
/// so signatures stay valid and nothing that this package doesn't know gets
/// lost. Only a file whose index is damaged is written anew.
Uint8List writeDocument(PdfFile file) {
  if (file.changes.isEmpty) return file.source.read(0, file.source.length);
  if (file.isRebuilt) return _DocumentWriter(file).writeAll();
  return _DocumentWriter(file).writeUpdate();
}

final class _DocumentWriter {
  _DocumentWriter(this.file);

  final PdfFile file;
  final ObjectWriter _out = ObjectWriter();

  /// Where each object that was written starts.
  final Map<int, int> _places = {};

  Uint8List writeUpdate() {
    final original = file.source.read(0, file.source.length);
    _out.bytes(original);
    if (original.last != 10 && original.last != 13) _out.text('\n');
    final numbers = file.changes.keys.toList()..sort();
    for (final number in numbers) {
      final value = file.changes[number];
      // Nothing refers to an object that was added and taken away again.
      if (value != null) _write(number, value);
    }
    _writeIndex(
      previous: file.indexOffset,
      asStream: file.hasIndexStream,
    );
    return _out.take();
  }

  Uint8List writeAll() {
    _out
      ..text('%PDF-1.7\n%')
      ..bytes(const [0xE2, 0xE3, 0xCF, 0xD3, 10]);
    for (var number = 1; number < file.nextNumber; number++) {
      final value = file.object(number);
      if (value == null) continue;
      if (value case PdfStream(:final dict)) {
        final kind = dict.name('Type');
        // What was in there is written on its own.
        if (kind == 'XRef' || kind == 'ObjStm') continue;
      }
      _write(number, value);
    }
    _writeIndex(previous: null, asStream: false);
    return _out.take();
  }

  void _write(int number, Object? value) {
    final generation = file.generationOf(number);
    final security = file.securityOf(number);
    _places[number] = _out.length;
    _out
      ..text('$number $generation obj\n')
      ..object(
        value,
        strings: switch (security) {
          null => null,
          final active => (bytes) => active.encryptString(
            bytes,
            number,
            generation,
          ),
        },
        streams: switch (security) {
          final active? when file.encrypts(value) =>
            (bytes) => active.encryptStream(bytes, number, generation),
          _ => null,
        },
      )
      ..text('\nendobj\n');
  }

  void _writeIndex({required int? previous, required bool asStream}) {
    final old = file.trailer;
    final start = _out.length;
    // The index is an object itself if it is a stream.
    final own = file.nextNumber;
    final size = switch (asStream) {
      true => own + 1,
      false => own,
    };
    final entries = <String, Object?>{
      'Size': size,
      for (final key in const ['Root', 'Info', 'Encrypt']) key: ?old.raw(key),
      'ID': ?_newId(old),
      'Prev': ?previous,
    };
    if (asStream) {
      _places[own] = start;
      _writeIndexStream(own, entries);
    } else {
      _writeTable(isWhole: previous == null);
      _out
        ..text('trailer\n')
        ..object(PdfDict(entries, file));
    }
    _out.text('\nstartxref\n$start\n%%EOF\n');
  }

  /// The first half says which document this is, the second which version.
  List<Object?>? _newId(PdfDict trailer) {
    if (trailer.array('ID') case [final PdfString first, ...]) {
      final digest = md5([
        ...first.bytes,
        for (final MapEntry(:key, :value) in _places.entries) ...[
          key & 255,
          key >> 8 & 255,
          value & 255,
          value >> 8 & 255,
          value >> 16 & 255,
        ],
      ]);
      return [first, PdfString(digest)];
    }
    return null;
  }

  /// The numbers that were written, in runs without gaps.
  List<(int, List<int>)> _runs() {
    final numbers = _places.keys.toList()..sort();
    final runs = <(int, List<int>)>[];
    for (final number in numbers) {
      if (runs.lastOrNull case (
        final first,
        final run,
      ) when first + run.length == number) {
        run.add(number);
        continue;
      }
      runs.add((number, [number]));
    }
    return runs;
  }

  void _writeTable({required bool isWhole}) {
    _out.text('xref\n');
    if (isWhole) _out.text('0 1\n0000000000 65535 f \n');
    for (final (first, run) in _runs()) {
      _out.text('$first ${run.length}\n');
      for (final number in run) {
        final place = '${_places[number]}'.padLeft(10, '0');
        final generation = '${file.generationOf(number)}'.padLeft(5, '0');
        _out.text('$place $generation n \n');
      }
    }
  }

  void _writeIndexStream(int number, Map<String, Object?> entries) {
    final runs = _runs();
    final rows = BytesBuilder();
    for (final (_, run) in runs) {
      for (final number in run) {
        final place = _places[number] ?? 0;
        final generation = file.generationOf(number);
        rows
          ..addByte(1)
          // Bit operations on the web only reach this far.
          ..addByte(place ~/ 0x1000000 & 255)
          ..addByte(place >> 16 & 255)
          ..addByte(place >> 8 & 255)
          ..addByte(place & 255)
          ..addByte(generation >> 8)
          ..addByte(generation & 255);
      }
    }
    final data = rows.takeBytes();
    _out
      ..text('$number 0 obj\n')
      ..object(
        PdfStream(
          PdfDict({
            'Type': const PdfName('XRef'),
            'W': const [1, 4, 2],
            'Index': [
              for (final (first, run) in runs) ...[first, run.length],
            ],
            ...entries,
          }, file),
          () => data,
        ),
      )
      ..text('\nendobj');
  }
}
