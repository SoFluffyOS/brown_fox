import 'dart:typed_data';

/// A PDF name such as `/Type`, without the slash.
final class PdfName {
  const PdfName(this.value);

  final String value;

  @override
  bool operator ==(Object other) => other is PdfName && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '/$value';
}

/// A PDF string: bytes whose meaning depends on where the string stands.
final class PdfString {
  const PdfString(this.bytes);

  final Uint8List bytes;

  /// The text of a string that is meant for people: UTF-16 or UTF-8 with a
  /// byte order mark, or PDFDocEncoding, which this reads as Latin-1.
  String get text {
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          (bytes[i] << 8) | bytes[i + 1],
      ]);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return String.fromCharCodes([
        for (var i = 2; i + 1 < bytes.length; i += 2)
          bytes[i] | (bytes[i + 1] << 8),
      ]);
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return _utf8(Uint8List.sublistView(bytes, 3));
    }
    return String.fromCharCodes([for (final byte in bytes) _docEncoding(byte)]);
  }

  static String _utf8(Uint8List bytes) {
    final buffer = StringBuffer();
    var i = 0;
    while (i < bytes.length) {
      final lead = bytes[i++];
      final extra = switch (lead) {
        < 0xC0 => 0,
        < 0xE0 => 1,
        < 0xF0 => 2,
        _ => 3,
      };
      var code = switch (extra) {
        0 => lead,
        1 => lead & 0x1F,
        2 => lead & 0x0F,
        _ => lead & 0x07,
      };
      for (var n = 0; n < extra && i < bytes.length; n++) {
        code = (code << 6) | (bytes[i++] & 0x3F);
      }
      if (code > 0x10FFFF) code = 0xFFFD;
      buffer.writeCharCode(code);
    }
    return buffer.toString();
  }

  static int _docEncoding(int byte) => switch (byte) {
    0x80 => 0x2022,
    0x81 => 0x2020,
    0x82 => 0x2021,
    0x83 => 0x2026,
    0x84 => 0x2014,
    0x85 => 0x2013,
    0x8A => 0x2212,
    0x8D => 0x201C,
    0x8E => 0x201D,
    0x8F => 0x2018,
    0x90 => 0x2019,
    0x92 => 0x2122,
    0xA0 => 0x20AC,
    _ => byte,
  };
}

/// A reference to an indirect object.
final class PdfRef {
  const PdfRef(this.number, this.generation);

  final int number;
  final int generation;

  @override
  bool operator ==(Object other) => other is PdfRef && other.number == number;

  @override
  int get hashCode => number;

  @override
  String toString() => '$number $generation R';
}

/// An operator of a content stream, or a word such as `obj` in a file.
final class PdfKeyword {
  const PdfKeyword(this.value);

  final String value;
}

/// Follows references. Values that are not references come back unchanged.
abstract interface class PdfResolver {
  Object? resolve(Object? value);
}

/// A dictionary whose getters follow references and check types, so a file
/// with the wrong kind of value reads as if the value were missing.
final class PdfDict {
  PdfDict(this.entries, this.resolver);

  final Map<String, Object?> entries;
  final PdfResolver resolver;

  Object? operator [](String key) {
    final value = entries[key];
    if (value is PdfRef) return resolver.resolve(value);
    return value;
  }

  /// The value as it stands in the file, which may be a [PdfRef].
  Object? raw(String key) => entries[key];

  bool has(String key) => entries.containsKey(key);

  int? integer(String key) => switch (this[key]) {
    final int value => value,
    final double value when value.isFinite => value.truncate(),
    _ => null,
  };

  double? number(String key) => switch (this[key]) {
    final num value => value.toDouble(),
    _ => null,
  };

  bool? boolean(String key) => switch (this[key]) {
    final bool value => value,
    _ => null,
  };

  String? name(String key) => switch (this[key]) {
    PdfName(:final value) => value,
    _ => null,
  };

  PdfString? string(String key) => switch (this[key]) {
    final PdfString value => value,
    _ => null,
  };

  /// A dictionary, or the dictionary of a stream.
  PdfDict? dict(String key) => switch (this[key]) {
    final PdfDict value => value,
    PdfStream(:final dict) => dict,
    _ => null,
  };

  PdfStream? stream(String key) => switch (this[key]) {
    final PdfStream value => value,
    _ => null,
  };

  /// An array with its references followed.
  List<Object?>? array(String key) => switch (this[key]) {
    final List<Object?> value => [
      for (final item in value) resolver.resolve(item),
    ],
    _ => null,
  };

  /// An array of numbers, or null if it is missing or holds anything else.
  List<double>? numbers(String key) => asNumbers(array(key));

  static List<double>? asNumbers(List<Object?>? values) {
    if (values == null) return null;
    final numbers = <double>[];
    for (final value in values) {
      if (value is! num) return null;
      numbers.add(value.toDouble());
    }
    return numbers;
  }
}

/// A stream. Its bytes are read from the file only when asked for.
final class PdfStream {
  PdfStream(this.dict, this._read, {this.id = 0});

  final PdfDict dict;

  /// The object number, or 0 for a stream that is not an object of its own.
  final int id;
  final Uint8List Function() _read;

  /// The bytes as they stand in the file, decrypted but still encoded.
  Uint8List get rawBytes => _read();
}
