import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_pdf/src/crypto/security.dart';
import 'package:fluffy_pdf/src/document/pdf_exception.dart';
import 'package:fluffy_pdf/src/filters/stream_decoder.dart';
import 'package:fluffy_pdf/src/syntax/lexer.dart';
import 'package:fluffy_pdf/src/syntax/objects.dart';
import 'package:fluffy_pdf/src/syntax/source.dart';

/// Where each object is: at a byte offset, or inside an object stream.
final class _Index {
  /// Offsets, or -2 minus the object stream's number, or -1 for no object.
  Float64List _places = Float64List(0);
  Int32List _extras = Int32List(0);
  int length = 0;

  static const int _maxObjects = 1 << 23;

  void reserve(int count) {
    if (count <= _places.length || count > _maxObjects) return;
    var capacity = 64;
    while (capacity < count) {
      capacity *= 2;
    }
    _places = Float64List(capacity)
      ..fillRange(0, capacity, -1)
      ..setRange(0, length, _places);
    _extras = Int32List(capacity)..setRange(0, length, _extras);
  }

  /// Adds an entry unless a newer part of the file had one already.
  void add(int number, int place, int extra, {bool replaces = false}) {
    if (number < 0 || number >= _maxObjects) return;
    reserve(number + 1);
    if (number >= length) length = number + 1;
    if (!replaces && _places[number] != -1) return;
    _places[number] = place.toDouble();
    _extras[number] = extra;
  }

  int place(int number) => switch (number >= 0 && number < length) {
    true => _places[number].toInt(),
    false => -1,
  };

  int extra(int number) => _extras[number];

  void clear() {
    _places.fillRange(0, _places.length, -1);
    length = 0;
  }
}

/// The objects of a PDF file, read when they are asked for.
///
/// Opening reads the index at the end of the file and nothing else, so it
/// takes as long for ten thousand pages as for ten.
final class PdfFile implements PdfResolver {
  PdfFile(this.source, {List<int> password = const []}) : _password = password {
    if (!_readIndex()) _rebuild();
    // The pages may be in an encrypted object stream.
    if (_security == null) _unlock();
    if (catalog.dict('Pages') == null && !_isRebuilt) _rebuild();
  }

  final PdfSource source;
  final List<int> _password;
  final _Index _index = _Index();
  final Map<int, Object?> _objects = {};
  final Map<int, Map<int, Object?>> _objectStreams = {};
  final Set<int> _loading = {};
  PdfSecurity? _security;
  int _encryptId = -1;
  bool _isRebuilt = false;

  /// The objects that were changed since the file was read.
  final Map<int, Object?> _changes = {};

  /// The generations of the few objects whose number was used before.
  final Map<int, int> _generations = {};

  /// The first trailer dictionary with a `/Root`.
  late PdfDict trailer = PdfDict({}, this);

  static const int _free = -3000000000;

  /// The document catalog.
  PdfDict get catalog => trailer.dict('Root') ?? PdfDict({}, this);

  /// Whether the index was missing or wrong.
  bool get isRebuilt => _isRebuilt;

  /// Where the newest part of the index is, and whether it is a stream.
  int indexOffset = 0;
  bool hasIndexStream = false;

  /// The changed objects by their number.
  Map<int, Object?> get changes => _changes;

  /// The first number that no object has.
  int get nextNumber {
    var next = math.max(1, _index.length);
    final size = trailer.integer('Size') ?? 0;
    if (size < _Index._maxObjects) next = math.max(next, size);
    for (final number in _changes.keys) {
      next = math.max(next, number + 1);
    }
    return next;
  }

  /// Whether the object with [number] was changed, and what it is then.
  (bool, Object?) changeOf(int number) =>
      (_changes.containsKey(number), _changes[number]);

  /// Puts [value] in place of the object with [number].
  void change(int number, Object? value) => _changes[number] = value;

  /// Makes the object with [number] what it is in the file.
  void restore(int number) => _changes.remove(number);

  int generationOf(int number) => _generations[number] ?? 0;

  /// What encrypts the object with [number], or null.
  PdfSecurity? securityOf(int number) {
    if (number == _encryptId) return null;
    return _security;
  }

  /// Whether the bytes of [value], a stream, are encrypted in the file.
  bool encrypts(Object? value) {
    final security = _security;
    if (security == null || value is! PdfStream) return false;
    final dict = value.dict;
    if (_hasIdentityCrypt(dict)) return false;
    return switch (dict.name('Type')) {
      'XRef' => false,
      'Metadata' => security.encryptsMetadata,
      _ => true,
    };
  }

  /// The number of objects the file may have.
  int get objectCount => _index.length;

  void _unlock() {
    final encrypt = trailer.dict('Encrypt');
    if (encrypt == null) return;
    if (trailer.raw('Encrypt') case PdfRef(:final number)) _encryptId = number;
    final id = switch (trailer.array('ID')) {
      [PdfString(:final bytes), ...] => bytes,
      _ => Uint8List(0),
    };
    _security = PdfSecurity(encrypt, id, _password);
    // Whatever was read so far has encrypted strings in it.
    _objects.clear();
    _objectStreams.clear();
  }

  @override
  Object? resolve(Object? value) {
    var current = value;
    for (var hop = 0; current is PdfRef; hop++) {
      if (hop > 32) return null;
      current = object(current.number);
    }
    return current;
  }

  /// The object with [number], or null if the file has none.
  Object? object(int number) {
    if (_changes.containsKey(number)) return _changes[number];
    if (_objects.containsKey(number)) return _objects[number];
    if (!_loading.add(number)) return null;
    try {
      var value = _load(number);
      if (value is _Misplaced) {
        value = null;
        if (!_isRebuilt) {
          _rebuild();
          value = _load(number);
          if (value is _Misplaced) value = null;
        }
      }
      return _objects[number] = value;
    } finally {
      _loading.remove(number);
    }
  }

  Object? _load(int number) {
    final place = _index.place(number);
    if (place == -1 || place == _free) return null;
    if (place < -1) return _compressed(-place - 2, number);
    return _objectAt(place, number);
  }

  Object? _objectAt(int offset, int number) {
    if (offset >= source.length) return const _Misplaced();
    var window = 2048;
    while (true) {
      final bytes = source.read(offset, offset + window);
      final isWhole = offset + bytes.length >= source.length;
      final lexer = Lexer(bytes);
      final head = _header(lexer);
      if (head == null || head.$1 != number) return const _Misplaced();
      final (_, generation) = head;
      if (generation != 0) _generations[number] = generation;
      final security = switch (number == _encryptId) {
        true => null,
        false => _security,
      };
      final parser = ObjectParser(
        lexer,
        this,
        decryptString: switch (security) {
          null => null,
          final active => (data) => active.decryptString(
            data,
            number,
            generation,
          ),
        },
      );
      final value = parser.read();
      if (value is PdfDict) {
        final after = lexer.next();
        final isStream =
            after == Token.keyword && lexer.keywordCode == 0x65727473;
        if (!isWhole && lexer.position + 2 >= bytes.length) {
          window *= 8;
          continue;
        }
        if (isStream) {
          return _stream(value, offset + lexer.position, number, generation);
        }
        return value;
      }
      if (!isWhole && lexer.isAtEnd) {
        window *= 8;
        continue;
      }
      if (value is PdfKeyword) return null;
      return value;
    }
  }

  /// Reads `12 0 obj` and returns the two numbers.
  static (int, int)? _header(Lexer lexer) {
    if (lexer.next() != Token.integer) return null;
    final number = lexer.numberValue.toInt();
    if (lexer.next() != Token.integer) return null;
    final generation = lexer.numberValue.toInt();
    if (lexer.next() != Token.keyword) return null;
    if (lexer.keywordCode != 0x6A626F) {
      // `obj` can be glued to what follows it.
      if (lexer.keywordCode & 0xFFFFFF != 0x6A626F) return null;
      lexer.position = lexer.tokenStart + 3;
    }
    return (number, generation);
  }

  PdfStream _stream(
    PdfDict dict,
    int afterKeyword,
    int number,
    int generation,
  ) {
    final lineEnd = source.read(afterKeyword, afterKeyword + 2);
    var start = afterKeyword;
    if (lineEnd.isNotEmpty && lineEnd[0] == 13) start++;
    if (start - afterKeyword < lineEnd.length &&
        lineEnd[start - afterKeyword] == 10) {
      start++;
    }
    late final PdfStream stream;
    return stream = PdfStream(dict, () {
      final bytes = _streamBytes(dict, start);
      if (!encrypts(stream)) return bytes;
      return _security?.decryptStream(bytes, number, generation) ?? bytes;
    }, id: number);
  }

  static bool _hasIdentityCrypt(PdfDict dict) {
    final filter = dict['Filter'];
    if (filter is PdfName) return filter.value == 'Crypt';
    return switch (dict.array('Filter')) {
      [PdfName(value: 'Crypt'), ...] => true,
      _ => false,
    };
  }

  static const List<int> _endStream = [
    0x65, 0x6E, 0x64, 0x73, 0x74, 0x72, 0x65, 0x61, 0x6D, //
  ];
  static const List<int> _endObject = [0x65, 0x6E, 0x64, 0x6F, 0x62, 0x6A];

  Uint8List _streamBytes(PdfDict dict, int start) {
    final length = dict.integer('Length');
    if (length != null && length >= 0 && start + length <= source.length) {
      final tail = source.read(start + length, start + length + 24);
      final lexer = Lexer(tail);
      final hasEnd =
          lexer.next() == Token.keyword && lexer.keywordCode == 0x73646E65;
      if (hasEnd) return source.read(start, start + length);
    }
    // The length is wrong or missing: the stream ends where `endstream` is.
    var end = _find(_endStream, start);
    if (end < 0) end = _find(_endObject, start);
    if (end < 0) end = source.length;
    final bytes = source.read(start, end);
    var size = bytes.length;
    if (size > 0 && bytes[size - 1] == 10) size--;
    if (size > 0 && bytes[size - 1] == 13) size--;
    return Uint8List.sublistView(bytes, 0, size);
  }

  int _find(List<int> pattern, int start) {
    const step = 1 << 17;
    for (var at = start; at < source.length; at += step) {
      final found = _indexOf(
        source.read(at, at + step + pattern.length),
        pattern,
        0,
      );
      if (found >= 0) return at + found;
    }
    return -1;
  }

  static int _indexOf(Uint8List bytes, List<int> pattern, int from) {
    final last = bytes.length - pattern.length;
    final first = pattern[0];
    for (var i = from; i <= last; i++) {
      if (bytes[i] != first) continue;
      var n = 1;
      while (n < pattern.length && bytes[i + n] == pattern[n]) {
        n++;
      }
      if (n == pattern.length) return i;
    }
    return -1;
  }

  Object? _compressed(int streamNumber, int number) {
    final known = _objectStreams[streamNumber];
    if (known != null) return known[number];
    final stream = object(streamNumber);
    if (stream is! PdfStream) return null;
    final bytes = decodeStream(stream).bytes;
    final count = stream.dict.integer('N') ?? 0;
    final first = stream.dict.integer('First') ?? 0;
    final header = Lexer(bytes);
    final places = <(int, int)>[];
    for (var i = 0; i < count; i++) {
      if (header.next() != Token.integer) break;
      final id = header.numberValue.toInt();
      if (header.next() != Token.integer) break;
      places.add((id, first + header.numberValue.toInt()));
    }
    final objects = <int, Object?>{};
    for (final (id, offset) in places) {
      if (offset >= bytes.length) continue;
      final value = ObjectParser(Lexer(bytes, offset), this).read();
      if (value is! PdfKeyword) objects[id] = value;
    }
    _objectStreams[streamNumber] = objects;
    return objects[number];
  }

  bool _readIndex() {
    final tailStart = (source.length - 2048).clamp(0, source.length);
    final tail = source.read(tailStart, source.length);
    const word = [0x73, 0x74, 0x61, 0x72, 0x74, 0x78, 0x72, 0x65, 0x66];
    var at = -1;
    for (var i = _indexOf(tail, word, 0); i >= 0;) {
      at = i;
      i = _indexOf(tail, word, i + 1);
    }
    if (at < 0) return false;
    final lexer = Lexer(tail, at + word.length);
    if (lexer.next() != Token.integer) return false;
    final seen = <int>{};
    final pending = [indexOffset = lexer.numberValue.toInt()];
    while (pending.isNotEmpty) {
      final offset = pending.removeLast();
      if (!seen.add(offset)) continue;
      if (offset < 0 || offset >= source.length) return false;
      final dict = _readSection(offset);
      if (dict == null) return seen.length > 1 && trailer.has('Root');
      if (!trailer.has('Root') && dict.has('Root')) trailer = dict;
      if (dict.integer('Prev') case final previous?) pending.add(previous);
      if (dict.integer('XRefStm') case final hybrid?) pending.add(hybrid);
    }
    return trailer.has('Root');
  }

  PdfDict? _readSection(int offset) {
    var window = 1 << 16;
    while (true) {
      final bytes = source.read(offset, offset + window);
      final isWhole = offset + bytes.length >= source.length;
      final lexer = Lexer(bytes);
      final token = lexer.next();
      if (token == Token.integer) {
        final stream = _objectAt(offset, lexer.numberValue.toInt());
        if (stream is! PdfStream) return null;
        if (offset == indexOffset) hasIndexStream = true;
        return _readIndexStream(stream);
      }
      if (token != Token.keyword || lexer.keywordCode != 0x66657278) {
        return null;
      }
      final (:dict, :isCut) = _readTable(lexer);
      if (!isCut || isWhole) return dict;
      window *= 4;
    }
  }

  ({PdfDict? dict, bool isCut}) _readTable(Lexer lexer) {
    const cut = (dict: null, isCut: true);
    const broken = (dict: null, isCut: false);
    final bytes = lexer.bytes;
    while (true) {
      final token = lexer.next();
      if (token == Token.end) return cut;
      if (token == Token.keyword) break;
      if (token != Token.integer) return broken;
      final start = lexer.numberValue.toInt();
      if (lexer.next() != Token.integer) return cut;
      final count = lexer.numberValue.toInt();
      lexer.skipSpace();
      final isRegular =
          lexer.position + count * 20 <= bytes.length &&
          _isEntry(bytes, lexer.position);
      if (isRegular) {
        _index.reserve(start + count);
        var at = lexer.position;
        for (var i = 0; i < count; i++, at += 20) {
          if (!_isEntry(bytes, at)) return broken;
          var offset = 0;
          for (var n = 0; n < 10; n++) {
            offset = offset * 10 + bytes[at + n] - 0x30;
          }
          final isUsed = bytes[at + 17] == 0x6E;
          _index.add(
            start + i,
            switch (isUsed && offset > 0) {
              true => offset,
              false => _free,
            },
            0,
          );
        }
        lexer.position = at;
        continue;
      }
      for (var i = 0; i < count; i++) {
        final first = lexer.next();
        if (first == Token.end) return cut;
        if (first == Token.keyword) {
          lexer.position = lexer.tokenStart;
          break;
        }
        final offset = lexer.numberValue.toInt();
        lexer.next();
        if (lexer.next() != Token.keyword) return cut;
        final isUsed = lexer.keywordCode == 0x6E && offset > 0;
        _index.add(
          start + i,
          switch (isUsed) {
            true => offset,
            false => _free,
          },
          0,
        );
      }
    }
    if (lexer.keywordCode != 0x69617274) return cut;
    final value = ObjectParser(lexer, this).read();
    if (lexer.isAtEnd) return cut;
    return switch (value) {
      final PdfDict dict => (dict: dict, isCut: false),
      _ => broken,
    };
  }

  /// Whether `0000000017 00000 n` stands at [at].
  static bool _isEntry(Uint8List bytes, int at) {
    if (at + 18 > bytes.length) return false;
    final kind = bytes[at + 17];
    return bytes[at + 10] == 0x20 &&
        bytes[at + 16] == 0x20 &&
        (kind == 0x6E || kind == 0x66) &&
        bytes[at] >= 0x30 &&
        bytes[at] <= 0x39;
  }

  PdfDict? _readIndexStream(PdfStream stream) {
    final dict = stream.dict;
    final widths = dict.numbers('W');
    if (widths == null || widths.length < 3) return null;
    final [w0, w1, w2, ...] = [for (final width in widths) width.toInt()];
    final row = w0 + w1 + w2;
    if (row <= 0 || w0 < 0 || w1 < 0 || w2 < 0) return null;
    final bytes = decodeStream(stream).bytes;
    final ranges =
        dict.numbers('Index') ?? [0, (dict.integer('Size') ?? 0).toDouble()];
    var at = 0;
    int field(int width) {
      var value = 0;
      for (var i = 0; i < width; i++) {
        value = value * 256 + bytes[at++];
      }
      return value;
    }

    for (var r = 0; r + 1 < ranges.length; r += 2) {
      final start = ranges[r].toInt();
      final count = ranges[r + 1].toInt();
      for (var i = 0; i < count && at + row <= bytes.length; i++) {
        final kind = switch (w0) {
          0 => 1,
          _ => field(w0),
        };
        final second = field(w1);
        final third = field(w2);
        final place = switch (kind) {
          1 => second,
          2 => -second - 2,
          _ => _free,
        };
        _index.add(start + i, place, third);
      }
    }
    return dict;
  }

  /// Finds every object by looking through the whole file.
  void _rebuild() {
    // It looks at everything, and must not stop halfway.
    source.require(0, source.length);
    _isRebuilt = true;
    _index.clear();
    _objects.clear();
    _objectStreams.clear();
    PdfDict? found;
    final streams = <int>[];
    final indexes = <int>[];
    const step = 1 << 20;
    const overlap = 4096;
    for (var base = 0; base < source.length; base += step) {
      final bytes = source.read(base, base + step + overlap);
      for (var i = 0; i < bytes.length && i < step; i++) {
        final byte = bytes[i];
        if (byte == 0x6F &&
            i + 2 < bytes.length &&
            bytes[i + 1] == 0x62 &&
            bytes[i + 2] == 0x6A) {
          final head = _headerBefore(bytes, i);
          if (head == null) continue;
          final (number, start) = head;
          _index.add(number, base + start, 0, replaces: true);
          final near = String.fromCharCodes(
            bytes,
            i,
            (i + 300).clamp(0, bytes.length),
          );
          if (near.contains('/ObjStm')) streams.add(number);
          if (near.contains('/XRef')) indexes.add(number);
        }
        if (byte == 0x74 &&
            i + 7 < bytes.length &&
            bytes[i + 1] == 0x72 &&
            bytes[i + 2] == 0x61 &&
            bytes[i + 6] == 0x72) {
          final value = ObjectParser(Lexer(bytes, i + 7), this).read();
          if (value is PdfDict && value.has('Root')) found = value;
        }
      }
    }
    for (final number in indexes.reversed) {
      if (found != null) break;
      final value = object(number);
      if (value is PdfStream && value.dict.has('Root')) found = value.dict;
    }
    if (found != null) trailer = found;
    if (_security == null) _unlock();
    // Later ones are newer.
    streams.reversed.forEach(_indexObjectStream);
    if (trailer.dict('Root')?.dict('Pages') != null) return;
    // There is no trailer: look for the catalog itself.
    for (var number = 0; number < _index.length; number++) {
      final value = object(number);
      if (value is PdfDict && value.name('Type') == 'Catalog') {
        trailer = PdfDict({
          ...trailer.entries,
          'Root': PdfRef(number, 0),
        }, this);
      }
    }
  }

  void _indexObjectStream(int number) {
    final stream = object(number);
    if (stream is! PdfStream) return;
    final header = Lexer(decodeStream(stream).bytes);
    final count = stream.dict.integer('N') ?? 0;
    for (var i = 0; i < count; i++) {
      if (header.next() != Token.integer) return;
      _index.add(header.numberValue.toInt(), -number - 2, i);
      if (header.next() != Token.integer) return;
    }
  }

  /// The object number before the word `obj` at [at], and where it starts.
  static (int, int)? _headerBefore(Uint8List bytes, int at) {
    var i = at - 1;
    bool skipSpaces() {
      final start = i;
      while (i >= 0 && isPdfSpace(bytes[i])) {
        i--;
      }
      return i < start;
    }

    int digits() {
      final end = i;
      while (i >= 0 && bytes[i] >= 0x30 && bytes[i] <= 0x39) {
        i--;
      }
      if (i == end || end - i > 10) return -1;
      return int.parse(String.fromCharCodes(bytes, i + 1, end + 1));
    }

    skipSpaces();
    if (digits() < 0 || !skipSpaces()) return null;
    final number = digits();
    if (number < 0) return null;
    return (number, i + 1);
  }

  void close() => source.close();
}

/// Stands for an object that is not where the index says it is.
final class _Misplaced {
  const _Misplaced();
}

/// Opens [source], or says why that failed.
PdfFile openPdfFile(PdfSource source, {List<int> password = const []}) {
  final file = PdfFile(source, password: password);
  if (file.catalog.dict('Pages') == null) {
    throw const PdfException(
      PdfError.invalid,
      'This is not a PDF document, or it is too damaged to read.',
    );
  }
  return file;
}
