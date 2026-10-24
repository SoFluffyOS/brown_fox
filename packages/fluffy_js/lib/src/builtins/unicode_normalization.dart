import 'package:fluffy_js/src/builtins/unicode_normalization_data.dart';

const int _hangulBase = 0xAC00;
const int _leadBase = 0x1100;
const int _vowelBase = 0x1161;
const int _trailBase = 0x11A7;
const int _vowelCount = 21;
const int _trailCount = 28;
const int _syllableCount = 19 * _vowelCount * _trailCount;

/// The four Unicode normalization forms `String.prototype.normalize` takes.
enum NormalizationForm {
  nfc,
  nfd,
  nfkc,
  nfkd;

  bool get composes => this == nfc || this == nfkc;

  bool get compatibility => this == nfkc || this == nfkd;
}

/// Decomposes and recomposes code points per the Unicode character database.
final class UnicodeNormalizer {
  UnicodeNormalizer._();

  static final UnicodeNormalizer instance = UnicodeNormalizer._();

  final Map<int, List<int>> _canonical = {};
  final Map<int, List<int>> _compatibility = {};
  final Map<int, int> _composition = {};
  final List<(int, int, int)> _classes = [];
  var _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    for (final entry in canonicalDecompositions.split(';')) {
      if (entry.isEmpty) continue;
      final colon = entry.indexOf(':');
      final code = int.parse(entry.substring(0, colon), radix: 16);
      final primary = entry.endsWith('*');
      final body = switch (primary) {
        true => entry.substring(colon + 1, entry.length - 1),
        false => entry.substring(colon + 1),
      };
      final sequence = [
        for (final part in body.split(' ')) int.parse(part, radix: 16),
      ];
      _canonical[code] = sequence;
      if (primary) _composition[_pairKey(sequence[0], sequence[1])] = code;
    }
    for (final entry in compatibilityDecompositions.split(';')) {
      if (entry.isEmpty) continue;
      final colon = entry.indexOf(':');
      final code = int.parse(entry.substring(0, colon), radix: 16);
      _compatibility[code] = [
        for (final part in entry.substring(colon + 1).split(' '))
          int.parse(part, radix: 16),
      ];
    }
    for (final entry in combiningClasses.split(';')) {
      if (entry.isEmpty) continue;
      final colon = entry.indexOf(':');
      final range = entry.substring(0, colon).split('-');
      _classes.add((
        int.parse(range[0], radix: 16),
        int.parse(range[1], radix: 16),
        int.parse(entry.substring(colon + 1)),
      ));
    }
  }

  int _pairKey(int first, int second) => first * 0x110000 + second;

  int _combiningClass(int code) {
    if (code < 0x300) return 0;
    var low = 0;
    var high = _classes.length - 1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      final (first, last, value) = _classes[middle];
      if (code < first) {
        high = middle - 1;
        continue;
      }
      if (code > last) {
        low = middle + 1;
        continue;
      }
      return value;
    }
    return 0;
  }

  /// Normalizes [text] to [form].
  String normalize(String text, NormalizationForm form) {
    if (_isSimple(text)) return text;
    _load();
    final decomposed = <int>[];
    for (final code in text.runes) {
      _decompose(code, form.compatibility, decomposed);
    }
    _reorder(decomposed);
    if (form.composes) return String.fromCharCodes(_compose(decomposed));
    return String.fromCharCodes(decomposed);
  }

  /// Text below U+00C0 is already in every form.
  bool _isSimple(String text) {
    for (final unit in text.codeUnits) {
      if (unit >= 0xC0) return false;
    }
    return true;
  }

  void _decompose(int code, bool compatibility, List<int> out) {
    if (code >= _hangulBase && code < _hangulBase + _syllableCount) {
      final index = code - _hangulBase;
      out.add(_leadBase + index ~/ (_vowelCount * _trailCount));
      out.add(
        _vowelBase + (index % (_vowelCount * _trailCount)) ~/ _trailCount,
      );
      final trail = index % _trailCount;
      if (trail != 0) out.add(_trailBase + trail);
      return;
    }
    final mapped = switch (compatibility) {
      true => _canonical[code] ?? _compatibility[code],
      false => _canonical[code],
    };
    if (mapped == null) {
      out.add(code);
      return;
    }
    for (final part in mapped) {
      _decompose(part, compatibility, out);
    }
  }

  /// Orders runs of combining marks by their combining class.
  void _reorder(List<int> codes) {
    var index = 0;
    while (index < codes.length) {
      if (_combiningClass(codes[index]) == 0) {
        index++;
        continue;
      }
      var end = index;
      while (end < codes.length && _combiningClass(codes[end]) != 0) {
        end++;
      }
      final run = codes.sublist(index, end);
      // A stable sort keeps marks of one class in their written order.
      final keyed =
          [
            for (var position = 0; position < run.length; position++)
              (_combiningClass(run[position]), position, run[position]),
          ]..sort((a, b) {
            final byClass = a.$1.compareTo(b.$1);
            if (byClass != 0) return byClass;
            return a.$2.compareTo(b.$2);
          });
      for (var offset = 0; offset < keyed.length; offset++) {
        codes[index + offset] = keyed[offset].$3;
      }
      index = end;
    }
  }

  int? _compose2(int first, int second) {
    final leadIndex = first - _leadBase;
    if (leadIndex >= 0 && leadIndex < 19) {
      final vowelIndex = second - _vowelBase;
      if (vowelIndex >= 0 && vowelIndex < _vowelCount) {
        return _hangulBase +
            (leadIndex * _vowelCount + vowelIndex) * _trailCount;
      }
    }
    final syllableIndex = first - _hangulBase;
    final isLeadVowel =
        syllableIndex >= 0 &&
        syllableIndex < _syllableCount &&
        syllableIndex % _trailCount == 0;
    if (isLeadVowel) {
      final trailIndex = second - _trailBase;
      if (trailIndex > 0 && trailIndex < _trailCount) return first + trailIndex;
    }
    return _composition[_pairKey(first, second)];
  }

  /// Canonical composition, after TR15: a character joins the last starter
  /// unless a mark of the same or higher class sits between them.
  List<int> _compose(List<int> codes) {
    if (codes.isEmpty) return codes;
    final out = <int>[codes.first];
    var starterIndex = 0;
    var lastClass = _combiningClass(codes.first);
    if (lastClass != 0) lastClass = 256;
    for (var index = 1; index < codes.length; index++) {
      final code = codes[index];
      final codeClass = _combiningClass(code);
      final composed = _compose2(out[starterIndex], code);
      final joins =
          composed != null && (lastClass < codeClass || lastClass == 0);
      if (composed != null && joins) {
        out[starterIndex] = composed;
        continue;
      }
      if (codeClass == 0) starterIndex = out.length;
      lastClass = codeClass;
      out.add(code);
    }
    return out;
  }
}
