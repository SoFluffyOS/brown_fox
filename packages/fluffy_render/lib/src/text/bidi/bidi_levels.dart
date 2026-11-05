import 'dart:typed_data';

import 'package:fluffy_render/src/text/bidi/bidi_class.dart';
import 'package:fluffy_render/src/text/script_runs/script_runs.dart';

/// The embedding levels of a paragraph's text by the Unicode Bidirectional
/// Algorithm (UAX #9), as ICU resolves them for a paragraph of a direction
/// given: explicit embeddings, overrides and isolates, weak types, bracket
/// pairs and neutrals, then implicit levels. Levels are per UTF-16 code
/// unit, both units of a pair taking their character's.
final class BidiLevels {
  BidiLevels._(this.paragraphLevel, this.classes, this.levels);

  /// The levels of [text] in a paragraph of [paragraphLevel], 0 for one
  /// that reads from the left and 1 for one that reads from the right. A
  /// paragraph separator starts a paragraph of the same level.
  factory BidiLevels.resolve(String text, int paragraphLevel) {
    final count = text.length;
    final classes = Uint8List(count);
    final codes = Int32List(count);
    for (var index = 0; index < count; index++) {
      final unit = text.codeUnitAt(index);
      final pairs = unit >= 0xD800 && unit <= 0xDBFF && index + 1 < count;
      if (pairs) {
        final low = text.codeUnitAt(index + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          final code = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
          final type = BidiClass.of(code);
          classes[index] = type;
          classes[index + 1] = type;
          codes[index] = code;
          codes[index + 1] = code;
          index++;
          continue;
        }
      }
      classes[index] = BidiClass.of(unit);
      codes[index] = unit;
    }
    final levels = Uint8List(count);
    final resolver = _Resolver(classes, codes, levels, paragraphLevel);
    var start = 0;
    for (var index = 0; index < count; index++) {
      if (classes[index] != BidiClass.b) continue;
      resolver.resolve(start, index + 1);
      start = index + 1;
    }
    if (start < count) resolver.resolve(start, count);
    return BidiLevels._(paragraphLevel, classes, levels);
  }

  /// The levels of [text], in which the box at each offset of [boxTexts]
  /// stands for the text it holds: its directions are read with the text
  /// around it, as Chrome reads an inline element the text engine sets as
  /// a box, and the box takes the lowest level of its text.
  factory BidiLevels.withBoxes(
    String text,
    int paragraphLevel,
    Map<int, String> boxTexts,
  ) {
    if (boxTexts.isEmpty) return BidiLevels.resolve(text, paragraphLevel);
    final count = text.length;
    final starts = Int32List(count + 1);
    final whole = StringBuffer();
    var from = 0;
    final offsets = boxTexts.keys.toList()..sort();
    for (final at in offsets) {
      if (at < from || at >= count) continue;
      for (var index = from; index < at; index++) {
        starts[index] = whole.length + index - from;
      }
      whole.write(text.substring(from, at));
      starts[at] = whole.length;
      final inner = boxTexts[at] ?? '';
      whole.write(switch (inner.isEmpty) {
        true => text[at],
        false => inner,
      });
      from = at + 1;
    }
    for (var index = from; index < count; index++) {
      starts[index] = whole.length + index - from;
    }
    whole.write(text.substring(from));
    starts[count] = whole.length;
    final resolved = BidiLevels.resolve(whole.toString(), paragraphLevel);
    final classes = Uint8List(count);
    final levels = Uint8List(count);
    for (var index = 0; index < count; index++) {
      final start = starts[index];
      final end = starts[index + 1];
      final isBox = boxTexts.containsKey(index);
      classes[index] = switch (isBox) {
        true => BidiClass.on,
        false => resolved.classes[start],
      };
      var level = resolved.levels[start];
      for (var unit = start + 1; unit < end; unit++) {
        if (resolved.levels[unit] < level) level = resolved.levels[unit];
      }
      levels[index] = level;
    }
    return BidiLevels._(paragraphLevel, classes, levels);
  }

  final int paragraphLevel;

  /// The class of each code unit as the text gives it.
  final Uint8List classes;

  /// The level of each code unit, before lines are set apart.
  final Uint8List levels;

  /// Whether some code unit has an odd level.
  bool get anyOdd {
    for (final level in levels) {
      if (level.isOdd) return true;
    }
    return false;
  }

  /// The levels of the code units from [start] to [end] as they stand on
  /// one line (rule L1): segment and paragraph separators, the whitespace
  /// before them and the whitespace that ends the line take the
  /// paragraph's level.
  Uint8List lineLevels(int start, int end) {
    final line = Uint8List.fromList(levels.sublist(start, end));
    var trailing = true;
    for (var index = end - 1; index >= start; index--) {
      final type = classes[index];
      final separates = type == BidiClass.s || type == BidiClass.b;
      if (separates) {
        line[index - start] = paragraphLevel;
        trailing = true;
        continue;
      }
      if (trailing && _isLineSpace(type)) {
        line[index - start] = paragraphLevel;
        continue;
      }
      trailing = false;
    }
    return line;
  }

  /// How many code units at the end of [start] to [end] are whitespace a
  /// line ends with (rule L1).
  int trailingSpaces(int start, int end) {
    var count = 0;
    for (var index = end - 1; index >= start; index--) {
      final type = classes[index];
      final spaces =
          _isLineSpace(type) || type == BidiClass.s || type == BidiClass.b;
      if (!spaces) break;
      count++;
    }
    return count;
  }

  static bool _isLineSpace(int type) =>
      type == BidiClass.ws ||
      type == BidiClass.fsi ||
      type == BidiClass.lri ||
      type == BidiClass.rli ||
      type == BidiClass.pdi ||
      type == BidiClass.bn ||
      _isEmbedding(type);

  static bool _isEmbedding(int type) =>
      type == BidiClass.lre ||
      type == BidiClass.rle ||
      type == BidiClass.lro ||
      type == BidiClass.rlo ||
      type == BidiClass.pdf;

  /// The order, from the left, in which pieces of the levels given, in
  /// their logical order, stand on a line (rule L2): from the highest level
  /// down to the lowest odd one, every stretch at that level or above is
  /// reversed.
  static Int32List visualOrder(List<int> pieceLevels) {
    final count = pieceLevels.length;
    final order = Int32List(count);
    for (var index = 0; index < count; index++) {
      order[index] = index;
    }
    if (count == 0) return order;
    var highest = 0;
    var lowestOdd = 255;
    for (final level in pieceLevels) {
      if (level > highest) highest = level;
      if (level.isOdd && level < lowestOdd) lowestOdd = level;
    }
    for (var level = highest; level >= lowestOdd; level--) {
      var index = 0;
      while (index < count) {
        if (pieceLevels[order[index]] < level) {
          index++;
          continue;
        }
        var end = index;
        while (end < count && pieceLevels[order[end]] >= level) {
          end++;
        }
        for (var low = index, high = end - 1; low < high; low++, high--) {
          final kept = order[low];
          order[low] = order[high];
          order[high] = kept;
        }
        index = end;
      }
    }
    return order;
  }
}

/// Resolves one paragraph after another of a text.
final class _Resolver {
  _Resolver(this.classes, this.codes, this.levels, this.paragraphLevel)
    : types = Uint8List.fromList(classes),
      removed = Uint8List(classes.length),
      matchingPdi = Int32List(classes.length),
      matched = Uint8List(classes.length),
      _embedding = Uint8List(classes.length);

  final Uint8List classes;
  final Int32List codes;
  final Uint8List levels;
  final int paragraphLevel;

  /// Each code unit's class as the rules change it.
  final Uint8List types;

  /// 1 for the code units rule X9 takes out.
  final Uint8List removed;

  /// The PDI that matches each isolate initiator, or -1.
  final Int32List matchingPdi;

  /// 1 for each PDI that matches an isolate initiator.
  final Uint8List matched;

  /// The levels rules X1 to X8 give, which every isolating run sequence
  /// compares its neighbours' with while the levels are being resolved.
  final Uint8List _embedding;

  static const int _maxDepth = 125;
  static const int _maxBrackets = 63;
  static const int _noOverride = 255;

  void resolve(int start, int end) {
    _matchIsolates(start, end);
    _explicit(start, end);
    _embedding.setRange(start, end, levels, start);
    _resolveSequences(start, end);
    _levelRemoved(start, end);
  }

  static bool _isInitiator(int type) =>
      type == BidiClass.lri || type == BidiClass.rli || type == BidiClass.fsi;

  void _matchIsolates(int start, int end) {
    final open = <int>[];
    for (var index = start; index < end; index++) {
      matchingPdi[index] = -1;
      final type = classes[index];
      if (_isInitiator(type)) {
        open.add(index);
        continue;
      }
      if (type == BidiClass.pdi && open.isNotEmpty) {
        matchingPdi[open.removeLast()] = index;
        matched[index] = 1;
      }
    }
  }

  /// Whether the first strong character from [start] up to [end], past
  /// isolates, reads from the right (rules P2 and P3).
  bool _firstStrongIsRight(int start, int end) {
    var nested = 0;
    for (var index = start; index < end; index++) {
      final type = classes[index];
      if (_isInitiator(type)) {
        nested++;
        continue;
      }
      if (type == BidiClass.pdi) {
        if (nested == 0) return false;
        nested--;
        continue;
      }
      if (nested > 0) continue;
      if (type == BidiClass.l) return false;
      if (type == BidiClass.r || type == BidiClass.al) return true;
    }
    return false;
  }

  /// Rules X1 to X9.
  void _explicit(int start, int end) {
    final stackLevel = Uint8List(_maxDepth + 2);
    final stackOverride = Uint8List(_maxDepth + 2);
    final stackIsolate = Uint8List(_maxDepth + 2);
    stackLevel[0] = paragraphLevel;
    stackOverride[0] = _noOverride;
    var depth = 1;
    var overflowIsolates = 0;
    var overflowEmbeddings = 0;
    var validIsolates = 0;
    for (var index = start; index < end; index++) {
      final type = classes[index];
      final top = depth - 1;
      final level = stackLevel[top];
      switch (type) {
        case BidiClass.rle || BidiClass.lre || BidiClass.rlo || BidiClass.lro:
          final next = switch (type == BidiClass.rle || type == BidiClass.rlo) {
            true => (level + 1) | 1,
            false => (level + 2) & ~1,
          };
          levels[index] = level;
          removed[index] = 1;
          final fits =
              next <= _maxDepth &&
              overflowIsolates == 0 &&
              overflowEmbeddings == 0;
          if (fits) {
            stackLevel[depth] = next;
            stackOverride[depth] = switch (type) {
              BidiClass.rlo => BidiClass.r,
              BidiClass.lro => BidiClass.l,
              _ => _noOverride,
            };
            stackIsolate[depth] = 0;
            depth++;
            continue;
          }
          if (overflowIsolates == 0) overflowEmbeddings++;
        case BidiClass.rli || BidiClass.lri || BidiClass.fsi:
          levels[index] = level;
          _override(index, stackOverride[top]);
          final rightToLeft = switch (type) {
            BidiClass.rli => true,
            BidiClass.lri => false,
            _ => _firstStrongIsRight(index + 1, switch (matchingPdi[index]) {
              -1 => end,
              final pdi => pdi,
            }),
          };
          final next = switch (rightToLeft) {
            true => (level + 1) | 1,
            false => (level + 2) & ~1,
          };
          final fits =
              next <= _maxDepth &&
              overflowIsolates == 0 &&
              overflowEmbeddings == 0;
          if (fits) {
            validIsolates++;
            stackLevel[depth] = next;
            stackOverride[depth] = _noOverride;
            stackIsolate[depth] = 1;
            depth++;
            continue;
          }
          overflowIsolates++;
        case BidiClass.pdi:
          if (overflowIsolates > 0) {
            overflowIsolates--;
          } else if (validIsolates > 0) {
            overflowEmbeddings = 0;
            while (stackIsolate[depth - 1] == 0) {
              depth--;
            }
            depth--;
            validIsolates--;
          }
          levels[index] = stackLevel[depth - 1];
          _override(index, stackOverride[depth - 1]);
        case BidiClass.pdf:
          levels[index] = level;
          removed[index] = 1;
          if (overflowIsolates > 0) continue;
          if (overflowEmbeddings > 0) {
            overflowEmbeddings--;
            continue;
          }
          if (stackIsolate[top] == 0 && depth >= 2) depth--;
        case BidiClass.b:
          levels[index] = paragraphLevel;
        case BidiClass.bn:
          levels[index] = level;
          removed[index] = 1;
        default:
          levels[index] = level;
          _override(index, stackOverride[top]);
      }
    }
  }

  void _override(int index, int override) {
    if (override != _noOverride) types[index] = override;
  }

  /// Rule X10 and the rules that resolve each isolating run sequence.
  void _resolveSequences(int start, int end) {
    // The code units left after X9, cut into level runs.
    final kept = <int>[];
    for (var index = start; index < end; index++) {
      if (removed[index] == 0) kept.add(index);
    }
    if (kept.isEmpty) return;
    final runStarts = <int>[0];
    for (var at = 1; at < kept.length; at++) {
      if (levels[kept[at]] != levels[kept[at - 1]]) runStarts.add(at);
    }
    runStarts.add(kept.length);
    final runOf = <int, int>{};
    for (var run = 0; run + 1 < runStarts.length; run++) {
      runOf[kept[runStarts[run]]] = run;
    }
    for (var run = 0; run + 1 < runStarts.length; run++) {
      final first = kept[runStarts[run]];
      final continues = classes[first] == BidiClass.pdi && matched[first] == 1;
      if (continues) continue;
      final sequence = <int>[];
      var current = run;
      while (true) {
        for (var at = runStarts[current]; at < runStarts[current + 1]; at++) {
          sequence.add(kept[at]);
        }
        final last = sequence.last;
        if (!_isInitiator(classes[last])) break;
        final pdi = matchingPdi[last];
        if (pdi < 0) break;
        final next = runOf[pdi];
        if (next == null) break;
        current = next;
      }
      _resolveSequence(sequence, start, end);
    }
  }

  int _previousKept(int index, int start) {
    for (var at = index - 1; at >= start; at--) {
      if (removed[at] == 0) return at;
    }
    return -1;
  }

  int _nextKept(int index, int end) {
    for (var at = index + 1; at < end; at++) {
      if (removed[at] == 0) return at;
    }
    return -1;
  }

  static int _directionOf(int level) => switch (level.isOdd) {
    true => BidiClass.r,
    false => BidiClass.l,
  };

  void _resolveSequence(List<int> sequence, int start, int end) {
    final count = sequence.length;
    final first = sequence.first;
    final last = sequence.last;
    final embedding = _embedding;
    final level = embedding[first];
    final before = _previousKept(first, start);
    final beforeLevel = switch (before) {
      -1 => paragraphLevel,
      _ => embedding[before],
    };
    final after = switch (_isInitiator(classes[last])) {
      true => -1,
      false => _nextKept(last, end),
    };
    final afterLevel = switch (after) {
      -1 => paragraphLevel,
      _ => embedding[after],
    };
    final sos = _directionOf(switch (beforeLevel > level) {
      true => beforeLevel,
      false => level,
    });
    final eos = _directionOf(switch (afterLevel > embedding[last]) {
      true => afterLevel,
      false => embedding[last],
    });
    final t = Uint8List(count);
    for (var at = 0; at < count; at++) {
      t[at] = types[sequence[at]];
    }
    _resolveWeak(sequence, t, sos);
    _resolveBrackets(sequence, t, sos, level);
    _resolveNeutrals(t, sos, eos, level);
    for (var at = 0; at < count; at++) {
      final index = sequence[at];
      final own = levels[index];
      final type = t[at];
      final isNumber = type == BidiClass.an || type == BidiClass.en;
      if (own.isEven) {
        if (type == BidiClass.r) levels[index] = own + 1;
        if (isNumber) levels[index] = own + 2;
        continue;
      }
      if (type == BidiClass.l || isNumber) levels[index] = own + 1;
    }
  }

  /// Rules W1 to W7.
  void _resolveWeak(List<int> sequence, Uint8List t, int sos) {
    final count = t.length;
    for (var at = 0; at < count; at++) {
      if (t[at] != BidiClass.nsm) continue;
      if (at == 0) {
        t[at] = sos;
        continue;
      }
      final previous = classes[sequence[at - 1]];
      final afterIsolate = _isInitiator(previous) || previous == BidiClass.pdi;
      t[at] = switch (afterIsolate) {
        true => BidiClass.on,
        false => t[at - 1],
      };
    }
    var strong = sos;
    for (var at = 0; at < count; at++) {
      final type = t[at];
      if (type == BidiClass.l || type == BidiClass.r || type == BidiClass.al) {
        strong = type;
        continue;
      }
      if (type == BidiClass.en && strong == BidiClass.al) t[at] = BidiClass.an;
    }
    for (var at = 0; at < count; at++) {
      if (t[at] == BidiClass.al) t[at] = BidiClass.r;
    }
    for (var at = 1; at + 1 < count; at++) {
      final type = t[at];
      final previous = t[at - 1];
      final next = t[at + 1];
      if (type == BidiClass.es &&
          previous == BidiClass.en &&
          next == BidiClass.en) {
        t[at] = BidiClass.en;
        continue;
      }
      final numbers = previous == BidiClass.en || previous == BidiClass.an;
      if (type == BidiClass.cs && numbers && next == previous) {
        t[at] = previous;
      }
    }
    var at = 0;
    while (at < count) {
      if (t[at] != BidiClass.et) {
        at++;
        continue;
      }
      var stop = at;
      while (stop < count && t[stop] == BidiClass.et) {
        stop++;
      }
      final touchesNumber =
          (at > 0 && t[at - 1] == BidiClass.en) ||
          (stop < count && t[stop] == BidiClass.en);
      if (touchesNumber) {
        for (var index = at; index < stop; index++) {
          t[index] = BidiClass.en;
        }
      }
      at = stop;
    }
    for (var index = 0; index < count; index++) {
      final type = t[index];
      final separates =
          type == BidiClass.es || type == BidiClass.et || type == BidiClass.cs;
      if (separates) t[index] = BidiClass.on;
    }
    strong = sos;
    for (var index = 0; index < count; index++) {
      final type = t[index];
      if (type == BidiClass.l || type == BidiClass.r) {
        strong = type;
        continue;
      }
      if (type == BidiClass.en && strong == BidiClass.l) t[index] = BidiClass.l;
    }
  }

  /// The strong direction [type] counts as within and beside brackets, or
  /// -1 for none.
  static int _strongOf(int type) => switch (type) {
    BidiClass.l => BidiClass.l,
    BidiClass.r || BidiClass.en || BidiClass.an => BidiClass.r,
    _ => -1,
  };

  /// The bracket [code] stands for, a canonical equivalent taken as its
  /// pair.
  static int _canonical(int code) => switch (code) {
    0x2329 => 0x3008,
    0x232A => 0x3009,
    _ => code,
  };

  /// Rule N0.
  void _resolveBrackets(
    List<int> sequence,
    Uint8List t,
    int sos,
    int level,
  ) {
    final count = t.length;
    final openers = <(int, int)>[];
    final pairs = <(int, int)>[];
    for (var at = 0; at < count; at++) {
      if (t[at] != BidiClass.on) continue;
      final code = codes[sequence[at]];
      final kind = UnicodeScripts.bracketTypeOf(code);
      if (kind == 1) {
        if (openers.length == _maxBrackets) break;
        openers.add((_canonical(UnicodeScripts.pairOf(code)), at));
        continue;
      }
      if (kind != 2) continue;
      final closing = _canonical(code);
      for (var depth = openers.length - 1; depth >= 0; depth--) {
        if (openers[depth].$1 != closing) continue;
        pairs.add((openers[depth].$2, at));
        openers.length = depth;
        break;
      }
    }
    if (pairs.isEmpty) return;
    pairs.sort((a, b) => a.$1.compareTo(b.$1));
    final embedding = _directionOf(level);
    for (final (open, close) in pairs) {
      var sameFound = false;
      var otherFound = false;
      for (var at = open + 1; at < close; at++) {
        final strong = _strongOf(t[at]);
        if (strong == -1) continue;
        if (strong == embedding) {
          sameFound = true;
          break;
        }
        otherFound = true;
      }
      if (!sameFound && !otherFound) continue;
      var resolved = embedding;
      if (!sameFound) {
        var context = sos;
        for (var at = open - 1; at >= 0; at--) {
          final strong = _strongOf(t[at]);
          if (strong == -1) continue;
          context = strong;
          break;
        }
        resolved = switch (context == embedding) {
          true => embedding,
          false => context,
        };
      }
      for (final at in [open, close]) {
        t[at] = resolved;
        for (var mark = at + 1; mark < count; mark++) {
          if (classes[sequence[mark]] != BidiClass.nsm) break;
          t[mark] = resolved;
        }
      }
    }
  }

  static bool _isNeutral(int type) =>
      type == BidiClass.b ||
      type == BidiClass.s ||
      type == BidiClass.ws ||
      type == BidiClass.on ||
      type == BidiClass.lri ||
      type == BidiClass.rli ||
      type == BidiClass.fsi ||
      type == BidiClass.pdi;

  /// Rules N1 and N2.
  void _resolveNeutrals(Uint8List t, int sos, int eos, int level) {
    final count = t.length;
    final embedding = _directionOf(level);
    var at = 0;
    while (at < count) {
      if (!_isNeutral(t[at])) {
        at++;
        continue;
      }
      var stop = at;
      while (stop < count && _isNeutral(t[stop])) {
        stop++;
      }
      final leading = switch (at) {
        0 => sos,
        _ => _strongOf(t[at - 1]),
      };
      final trailing = switch (stop == count) {
        true => eos,
        false => _strongOf(t[stop]),
      };
      final resolved = switch (leading == trailing && leading != -1) {
        true => leading,
        false => embedding,
      };
      for (var index = at; index < stop; index++) {
        t[index] = resolved;
      }
      at = stop;
    }
  }

  /// Gives the code units X9 took out the level of the one before them,
  /// so they join its run.
  void _levelRemoved(int start, int end) {
    var previous = paragraphLevel;
    for (var index = start; index < end; index++) {
      if (removed[index] == 1) {
        levels[index] = previous;
        continue;
      }
      previous = levels[index];
    }
  }
}
