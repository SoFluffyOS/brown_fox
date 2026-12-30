import 'dart:typed_data';

import 'package:fluffy_pdf/src/filters/inflate.dart';
import 'package:fluffy_pdf/src/fonts/cmap.dart';

/// The character collections of Chinese, Japanese and Korean fonts.
enum CharacterCollection {
  gb1('GB1', 'UniGB-UTF16', 'GBK-EUC-H'),
  cns1('CNS1', 'UniCNS-UTF16', 'ETen-B5-H'),
  japan1('Japan1', 'UniJIS-UTF16', '90ms-RKSJ-H'),
  korea1('Korea1', 'UniKS-UTF16', 'KSCms-UHC-HW-H');

  const CharacterCollection(this.ordering, this.unicode, this.narrow);

  /// The name in a `/CIDSystemInfo`, and of the file that has the maps.
  final String ordering;

  /// The map from text, without its direction.
  final String unicode;

  /// A map whose Latin letters have half the width of the others.
  final String narrow;

  static CharacterCollection? ofOrdering(String ordering) {
    for (final collection in values) {
      if (collection.ordering == ordering) return collection;
    }
    return null;
  }

  static final RegExp _gb1 = RegExp('^(GB|UniGB)');
  static final RegExp _cns1 = RegExp('^(B5|ETen|ETHK|HK|CNS|UniCNS)');
  static final RegExp _japan1 = RegExp(
    r'^(UniJIS|78|83pv|90|Add|Ext|EUC-|RKSJ|NWP|[HV]$)',
  );
  static final RegExp _korea1 = RegExp('^(KSC|UniKS)');

  /// The collection that the predefined CMap [name] belongs to, or null.
  static CharacterCollection? ofMap(String name) => switch (name) {
    _ when _gb1.hasMatch(name) => gb1,
    _ when _cns1.hasMatch(name) => cns1,
    _ when _japan1.hasMatch(name) => japan1,
    _ when _korea1.hasMatch(name) => korea1,
    _ => null,
  };
}

/// Ranges of codes in order. Those of [base] count where these say nothing.
final class CodeRanges {
  CodeRanges(this.low, this.high, this.first, this.base);

  final Uint32List low;
  final Uint32List high;
  final Int32List first;
  final CodeRanges? base;

  /// The character identifier of [code], or 0.
  int operator [](int code) {
    var from = 0;
    var to = low.length;
    while (from < to) {
      final middle = (from + to) >> 1;
      if (high[middle] < code) {
        from = middle + 1;
      } else {
        to = middle;
      }
    }
    if (from < low.length && low[from] <= code) {
      return first[from] + code - low[from];
    }
    return base?[code] ?? 0;
  }
}

/// The predefined CMaps, as far as they were loaded.
final class CharacterMaps {
  final Map<CharacterCollection, Map<String, CMap>> _maps = {};
  final Map<CharacterCollection, Int32List> _text = {};

  bool has(CharacterCollection collection) => _maps.containsKey(collection);

  /// Adds the file [bytes], which `tool/make_cmap_data.py` describes.
  void add(CharacterCollection collection, Uint8List bytes) {
    final data = inflate(bytes);
    var at = 0;
    int number() {
      var value = 0;
      for (var shift = 0; ; shift += 7) {
        final byte = data[at++];
        value += (byte & 127) << shift;
        if (byte < 128) return value;
      }
    }

    final maps = _maps[collection] = {};
    final all = <CodeRanges>[];
    for (var count = number(); count > 0; count--) {
      final length = number();
      final name = String.fromCharCodes(data, at, at + length);
      at += length;
      final base = number();
      final isVertical = number() == 1;
      final spaces = [
        for (var left = number(); left > 0; left--)
          (bytes: number(), low: number(), high: number()),
      ];
      final size = number();
      final low = Uint32List(size);
      final high = Uint32List(size);
      final first = Int32List(size);
      var code = 0;
      var cid = 0;
      for (var i = 0; i < size; i++) {
        low[i] = code += number();
        high[i] = code += number();
        final step = number();
        first[i] = cid += (step >> 1) ^ -(step & 1);
        cid += high[i] - low[i] + 1;
        code++;
      }
      final ranges = CodeRanges(low, high, first, switch (base) {
        0 => null,
        _ => all[base - 1],
      });
      all.add(ranges);
      maps[name] = CMap.predefined(ranges, spaces, isVertical: isVertical);
    }
  }

  CMap? map(CharacterCollection collection, String name) =>
      _maps[collection]?[name];

  /// The text of the character [cid], or null.
  String? text(CharacterCollection collection, int cid) {
    final table = _text[collection] ??= _reversed(collection);
    if (cid <= 0 || cid >= table.length || table[cid] == 0) return null;
    return String.fromCharCode(table[cid]);
  }

  Int32List _reversed(CharacterCollection collection) {
    final table = Int32List(32768);
    for (final direction in const ['-H', '-V']) {
      final map = _rangesOf(collection, '${collection.unicode}$direction');
      for (var ranges = map; ranges != null; ranges = ranges.base) {
        for (var i = 0; i < ranges.low.length; i++) {
          var cid = ranges.first[i];
          for (var code = ranges.low[i]; code <= ranges.high[i]; code++) {
            _enter(table, cid++, code);
          }
        }
      }
    }
    final narrow = _rangesOf(collection, collection.narrow);
    for (var code = 32; code < 127 && narrow != null; code++) {
      _enter(table, narrow[code], code);
    }
    return table;
  }

  CodeRanges? _rangesOf(CharacterCollection collection, String name) =>
      map(collection, name)?.ranges;

  static void _enter(Int32List table, int cid, int code) {
    if (cid <= 0 || cid >= table.length) return;
    final text = switch (code) {
      > 0xFFFF => 0x10000 + (((code >> 16) & 0x3FF) << 10) + (code & 0x3FF),
      _ => code,
    };
    final known = table[cid];
    // The radicals look like characters but fonts often do not have them.
    final isRadical = known >= 0x2E80 && known < 0x2FE0;
    if (known == 0 || isRadical) table[cid] = text;
  }
}
