import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffy_pdf/src/syntax/objects.dart';

/// Encrypts the strings or streams of one object.
typedef Encrypt = Uint8List Function(Uint8List bytes);

/// Writes objects the way they stand in a file.
final class ObjectWriter {
  final BytesBuilder _out = BytesBuilder();

  int get length => _out.length;

  Uint8List take() => _out.takeBytes();

  void bytes(List<int> bytes) => _out.add(bytes);

  void text(String text) => _out.add(latin1.encode(text));

  /// Writes [value], with a space before it if it needs one.
  void object(Object? value, {Encrypt? strings, Encrypt? streams}) {
    switch (value) {
      case null:
        text(' null');
      case bool() || int():
        text(' $value');
      case final double number:
        text(' ${formatNumber(number)}');
      case PdfName(:final value):
        _name(value);
      case final PdfString string:
        _string(strings?.call(string.bytes) ?? string.bytes);
      case PdfRef(:final number, :final generation):
        text(' $number $generation R');
      case final List<Object?> list:
        text('[');
        for (final item in list) {
          object(item, strings: strings, streams: streams);
        }
        text(']');
      case final PdfDict dict:
        _dict(dict.entries, strings);
      case PdfStream(:final dict, :final rawBytes):
        final data = streams?.call(rawBytes) ?? rawBytes;
        _dict({...dict.entries, 'Length': data.length}, strings);
        text('\nstream\n');
        bytes(data);
        text('\nendstream');
      default:
        text(' null');
    }
  }

  void _dict(Map<String, Object?> entries, Encrypt? strings) {
    text('<<');
    for (final MapEntry(:key, :value) in entries.entries) {
      _name(key);
      object(value, strings: strings);
    }
    text('>>');
  }

  void _name(String name) {
    final out = StringBuffer('/');
    // Names are bytes, which were read as Latin-1.
    final isBytes = name.codeUnits.every((unit) => unit < 256);
    final units = switch (isBytes) {
      true => name.codeUnits,
      false => utf8.encode(name),
    };
    for (final unit in units) {
      final isPlain =
          unit > 0x20 && unit < 0x7F && !'()<>[]{}/%#'.codeUnits.contains(unit);
      if (isPlain) {
        out.writeCharCode(unit);
      } else {
        out.write('#${unit.toRadixString(16).padLeft(2, '0')}');
      }
    }
    text(out.toString());
  }

  void _string(Uint8List value) {
    final isPlain = value.every((byte) => byte >= 0x20 && byte < 0x7F);
    if (!isPlain) {
      final out = StringBuffer('<');
      for (final byte in value) {
        out.write(byte.toRadixString(16).padLeft(2, '0'));
      }
      out.write('>');
      return text(out.toString());
    }
    final out = StringBuffer('(');
    for (final byte in value) {
      if (byte == 0x28 || byte == 0x29 || byte == 0x5C) out.write(r'\');
      out.writeCharCode(byte);
    }
    out.write(')');
    text(out.toString());
  }
}

/// [value] without an exponent, which PDF doesn't have.
String formatNumber(num value) {
  if (!value.isFinite) return '0';
  if (value == value.roundToDouble() && value.abs() < 1e15) {
    return value.toStringAsFixed(0);
  }
  var text = value.toStringAsFixed(4);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  if (text == '-0') return '0';
  return text;
}

/// The string that says [text], in a form all readers know.
PdfString textString(String text) {
  final isAscii = text.codeUnits.every(
    (unit) => unit < 0x7F && (unit >= 0x20 || unit == 9 || unit == 10),
  );
  if (isAscii) return PdfString(latin1.encode(text));
  final bytes = Uint8List(2 + text.length * 2)
    ..[0] = 0xFE
    ..[1] = 0xFF;
  for (final (i, unit) in text.codeUnits.indexed) {
    bytes[2 + i * 2] = unit >> 8;
    bytes[3 + i * 2] = unit & 255;
  }
  return PdfString(bytes);
}
