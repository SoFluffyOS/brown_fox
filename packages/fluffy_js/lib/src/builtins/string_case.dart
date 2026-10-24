import 'package:fluffy_js/src/builtins/string_case_data.dart';

Map<int, String>? _fullUppercase;

Map<int, String> _uppercaseTable() {
  final cached = _fullUppercase;
  if (cached != null) return cached;
  final table = <int, String>{};
  for (final entry in fullUppercase.split(';')) {
    if (entry.isEmpty) continue;
    final colon = entry.indexOf(':');
    table[int.parse(
      entry.substring(0, colon),
      radix: 16,
    )] = String.fromCharCodes([
      for (final part in entry.substring(colon + 1).split(' '))
        int.parse(part, radix: 16),
    ]);
  }
  _fullUppercase = table;
  return table;
}

final RegExp _letter = RegExp(r'\p{L}', unicode: true);

bool _isLetter(int code) => _letter.hasMatch(String.fromCharCode(code));

/// Whether every code unit of [text] is ASCII, where Dart's own case mapping
/// agrees with JavaScript's.
bool _isAscii(String text) {
  for (var index = 0; index < text.length; index++) {
    if (text.codeUnitAt(index) >= 0x80) return false;
  }
  return true;
}

/// `String.prototype.toUpperCase`: full case mapping, so `ß` becomes `SS`.
String upperCase(String text, {String? locale}) {
  final turkic = _isTurkic(locale);
  if (!turkic && _isAscii(text)) return text.toUpperCase();
  final table = _uppercaseTable();
  final buffer = StringBuffer();
  for (final code in text.runes) {
    if (turkic && code == 0x69) {
      buffer.write('İ');
      continue;
    }
    final special = table[code];
    if (special != null) {
      buffer.write(special);
      continue;
    }
    buffer.write(String.fromCharCode(code).toUpperCase());
  }
  return buffer.toString();
}

/// `String.prototype.toLowerCase`: handles dotted capital I and the final
/// form of sigma.
String lowerCase(String text, {String? locale}) {
  final turkic = _isTurkic(locale);
  if (!turkic && _isAscii(text)) return text.toLowerCase();
  final runes = text.runes.toList();
  final buffer = StringBuffer();
  for (var index = 0; index < runes.length; index++) {
    final code = runes[index];
    switch (code) {
      case 0x49 when turkic:
        buffer.write('ı');
      case 0x130:
        buffer.write(switch (turkic) {
          true => 'i',
          false => 'i̇',
        });
      case 0x3A3:
        final afterLetter = index > 0 && _isLetter(runes[index - 1]);
        final beforeLetter =
            index + 1 < runes.length && _isLetter(runes[index + 1]);
        buffer.write(switch (afterLetter && !beforeLetter) {
          true => 'ς',
          false => 'σ',
        });
      default:
        buffer.write(String.fromCharCode(code).toLowerCase());
    }
  }
  return buffer.toString();
}

bool _isTurkic(String? locale) {
  if (locale == null) return false;
  final language = locale.toLowerCase().split(RegExp('[-_]')).first;
  return language == 'tr' || language == 'az';
}
