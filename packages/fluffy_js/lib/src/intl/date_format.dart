import 'dart:math' as math;

import 'package:fluffy_js/src/intl/date_locale.dart';
import 'package:fluffy_js/src/intl/number_format.dart';
import 'package:fluffy_js/src/intl/zones.dart';

/// What `Intl.DateTimeFormat` was asked for, with defaults settled.
final class DateFormatSpec {
  DateFormatSpec({
    required this.locale,
    required this.zone,
    this.weekday,
    this.era,
    this.year,
    this.month,
    this.day,
    this.hour,
    this.minute,
    this.second,
    this.fractionalDigits,
    this.zoneName,
    this.hourCycle,
    this.dayPeriod,
    this.dateStyle,
    this.timeStyle,
  }) : data = DateLocale.of(locale);

  final String locale;

  /// The zone to show times in, or `null` for the device's own.
  final Zone? zone;
  final String? weekday;
  final String? era;
  final String? year;
  final String? month;
  final String? day;
  final String? hour;
  final String? minute;
  final String? second;
  final int? fractionalDigits;
  final String? zoneName;
  final String? hourCycle;
  final String? dayPeriod;
  final String? dateStyle;
  final String? timeStyle;
  final DateLocale data;

  bool get hasDate =>
      dateStyle != null ||
      weekday != null ||
      era != null ||
      year != null ||
      month != null ||
      day != null;

  bool get hasTime =>
      timeStyle != null ||
      hour != null ||
      minute != null ||
      second != null ||
      fractionalDigits != null;

  /// The pattern this spec writes, in CLDR letters.
  late final String pattern = _pattern();

  /// The 12-hour or 24-hour cycle in effect when the pattern shows an hour.
  String get cycle =>
      hourCycle ??
      switch (data.hour12) {
        true => 'h12',
        false => 'h23',
      };

  String _pattern() {
    final date = _datePattern();
    final time = _timePattern();
    if (date.isEmpty) return time;
    if (time.isEmpty) return date;
    final long = switch (dateStyle) {
      'full' || 'long' => true,
      'medium' || 'short' => false,
      _ => month == 'long' && year != null || month == 'long' && day != null,
    };
    final onlyWeekday =
        dateStyle == null &&
        weekday != null &&
        year == null &&
        month == null &&
        day == null &&
        era == null;
    final glue = switch (onlyWeekday) {
      true => ' ',
      false => switch (long) {
        true => data.glueLong,
        false => data.gluePlain,
      },
    };
    return '$date$glue$time';
  }

  String _datePattern() {
    final style = dateStyle;
    if (style != null) {
      return data.dateStyles[switch (style) {
        'full' => 0,
        'long' => 1,
        'medium' => 2,
        _ => 3,
      }];
    }
    if (!hasDate) return '';
    final wantYear = year != null;
    final wantMonth = month != null;
    final wantDay = day != null;
    final textual = month == 'long' || month == 'short' || month == 'narrow';
    var base = switch (month) {
      'long' => data.dateStyles[1],
      'short' || 'narrow' => data.abbreviated ?? data.dateStyles[2],
      _ => data.numeric,
    };
    if (!textual && wantDay && !wantMonth && !wantYear && weekday != null) {
      base = 'd EEE';
    }
    final tokens = _tokenize(base);
    final keep = {
      'y': wantYear,
      'M': wantMonth,
      'd': wantDay,
    };
    final built = _derive(tokens, keep);
    var text = built;
    text = _widths(text);
    if (data.standaloneMonths != null && wantMonth && !wantDay && textual) {
      text = switch (wantYear) {
        true => text.replaceAll('MMMM', 'LLLL'),
        false => 'LLLL',
      };
    }
    if (weekday != null) {
      final name = switch (weekday) {
        'long' => 'EEEE',
        'narrow' => 'EEEEE',
        _ => 'EEE',
      };
      if (!text.contains('E')) {
        if (text.isEmpty) {
          text = name;
        } else if (data.weekdayAfter) {
          text = '$text$name';
        } else {
          text = '$name${data.weekdayJoin}$text';
        }
      } else {
        text = text.replaceAll(RegExp('E+'), name);
      }
    }
    if (era != null) {
      final letters = switch (era) {
        'long' => 'GGGG',
        'narrow' => 'GGGGG',
        _ => 'G',
      };
      text = _withEra(text, letters);
    }
    return text;
  }

  String _withEra(String text, String letters) {
    final year = RegExp('y+').firstMatch(text);
    if (year == null) return '$text $letters';
    final tail = text.substring(year.end);
    if (tail.isEmpty || tail.startsWith('年')) {
      return '${text.substring(0, year.end)} $letters$tail';
    }
    return '${text.substring(0, year.end)} $letters$tail';
  }

  /// Adjusts the field widths of a derived date pattern to what was asked.
  String _widths(String text) {
    final out = StringBuffer();
    for (final token in _tokenize(text)) {
      if (token.literal != null) {
        out.write(token.raw);
        continue;
      }
      final letter = token.letter;
      final count = token.count;
      switch (letter) {
        case 'y':
          out.write(switch (year) {
            '2-digit' => 'yy',
            _ => 'y' * math.max(1, count == 2 ? 1 : count),
          });
        case 'M':
          out.write(switch (month) {
            _ when data.cjk && count == 1 && month != '2-digit' => 'M',
            'long' => 'MMMM',
            'short' => 'MMM',
            'narrow' => 'MMMMM',
            '2-digit' => 'MM',
            _ => 'M' * count,
          });
        case 'd':
          out.write(switch (day) {
            '2-digit' => 'dd',
            _ => 'd' * count,
          });
        default:
          out.write(letter * count);
      }
    }
    return out.toString();
  }

  static List<_Token> _tokenize(String pattern) {
    final tokens = <_Token>[];
    var index = 0;
    while (index < pattern.length) {
      final char = pattern[index];
      if (char == "'") {
        final end = pattern.indexOf("'", index + 1);
        final stop = switch (end < 0) {
          true => pattern.length,
          false => end,
        };
        _addLiteral(
          tokens,
          pattern.substring(index + 1, stop),
          pattern.substring(index, math.min(stop + 1, pattern.length)),
        );
        index = stop + 1;
        continue;
      }
      if (RegExp('[A-Za-z]').hasMatch(char)) {
        var end = index;
        while (end < pattern.length && pattern[end] == char) {
          end++;
        }
        tokens.add(_Token.field(char, end - index));
        index = end;
        continue;
      }
      var end = index;
      while (end < pattern.length &&
          pattern[end] != "'" &&
          !RegExp('[A-Za-z]').hasMatch(pattern[end])) {
        end++;
      }
      final plain = pattern.substring(index, end);
      _addLiteral(tokens, plain, plain);
      index = end;
    }
    return tokens;
  }

  static void _addLiteral(List<_Token> tokens, String text, String raw) {
    if (tokens.isNotEmpty && tokens.last.literal != null) {
      final last = tokens.removeLast();
      tokens.add(_Token.literal('${last.literal}$text', '${last.raw}$raw'));
      return;
    }
    tokens.add(_Token.literal(text, raw));
  }

  /// [tokens] without the fields [keep] turns off, taking each dropped
  /// field's trailing text with it, or its leading text when it is last.
  static String _derive(List<_Token> tokens, Map<String, bool> keep) {
    final kept = List<_Token?>.of(tokens);
    for (var index = 0; index < kept.length; index++) {
      final token = kept[index];
      if (token == null || token.literal != null) continue;
      if (keep[token.letter] ?? true) continue;
      kept[index] = null;
      final trailing = switch (index + 1 < kept.length) {
        true => kept[index + 1],
        false => null,
      };
      final hasLaterField = kept
          .skip(index + 1)
          .any((later) => later != null && later.literal == null);
      if (trailing != null && trailing.literal != null && hasLaterField) {
        kept[index + 1] = null;
        continue;
      }
      final trailingText = trailing?.literal;
      if (trailingText != null &&
          !hasLaterField &&
          RegExp(r'^[^\s\d/.,\-]+$').hasMatch(trailingText)) {
        kept[index + 1] = null;
        continue;
      }
      if (!hasLaterField) {
        var back = index - 1;
        while (back >= 0 && kept[back] == null) {
          back--;
        }
        if (back >= 0 && kept[back]?.literal != null) kept[back] = null;
        if (trailing != null &&
            trailing.literal != null &&
            kept[index + 1] != null) {
          kept[index + 1] = null;
        }
      }
    }
    final buffer = StringBuffer();
    for (final token in kept) {
      if (token == null) continue;
      if (token.literal != null) {
        buffer.write(token.raw);
      } else {
        buffer.write(token.letter * token.count);
      }
    }
    return buffer.toString().trim();
  }

  String _timePattern() {
    final style = timeStyle;
    if (style != null) {
      final base = _cycled(data.timeFull);
      return switch (style) {
        'full' => '$base zzzz',
        'long' => '$base z',
        'medium' => base,
        _ => base.replaceAll(RegExp(r':ss'), ''),
      };
    }
    if (!hasTime && zoneName == null) return '';
    final parts = <String>[];
    final twelve = cycle == 'h12' || cycle == 'h11';
    if (hour != null) {
      final padded = hour == '2-digit' || (!twelve && data.timePadded);
      final letter = switch (cycle) {
        'h12' => 'h',
        'h11' => 'K',
        'h24' => 'k',
        _ => 'H',
      };
      parts.add(switch (padded) {
        true => letter * 2,
        false => letter,
      });
    }
    if (minute != null) {
      parts.add(switch (hour != null || second != null) {
        true => 'mm',
        false => 'm',
      });
    }
    if (second != null || fractionalDigits != null) {
      var token = switch (minute != null) {
        true => 'ss',
        false => 's',
      };
      if (second == null) token = '';
      final digits = fractionalDigits;
      if (digits != null) {
        final dot = switch (token.isEmpty) {
          true => '',
          false => '.',
        };
        token = '$token$dot${'S' * digits}';
      }
      parts.add(token);
    }
    var text = parts.join(':');
    if (hour != null && twelve) {
      final marker = switch (dayPeriod) {
        null => 'a',
        _ => 'B',
      };
      text = switch (data.ampmBefore) {
        true => '$marker $text',
        false => '$text $marker',
      };
    }
    if (zoneName != null) {
      final letters = switch (zoneName) {
        'long' || 'longGeneric' || 'longOffset' => 'zzzz',
        _ => 'z',
      };
      text = switch (text.isEmpty) {
        true => letters,
        false => '$text $letters',
      };
    }
    return text;
  }

  String _cycled(String base) {
    final twelve = cycle == 'h12' || cycle == 'h11';
    final hasAmPm = base.contains('a');
    if (twelve && !hasAmPm) {
      return '${base.replaceAll(RegExp('H+'), 'h')} a';
    }
    if (!twelve && hasAmPm) {
      final letter = switch (data.timePadded) {
        true => 'HH',
        false => 'H',
      };
      return base.replaceAll(RegExp('h+'), letter).replaceAll(' a', '');
    }
    return base;
  }

  /// [utcMillis] as parts in the spec's zone.
  List<Part> format(int utcMillis) {
    final offset = _offsetMinutes(utcMillis);
    final shifted = DateTime.fromMillisecondsSinceEpoch(
      utcMillis + offset * 60000,
      isUtc: true,
    );
    final parts = <Part>[];
    final literal = StringBuffer();
    void flush() {
      if (literal.isEmpty) return;
      parts.add((type: 'literal', value: literal.toString()));
      literal.clear();
    }

    void field(String type, String value) {
      flush();
      parts.add((type: type, value: value));
    }

    for (final token in _tokenize(pattern)) {
      final text = token.literal;
      if (text != null) {
        literal.write(text);
        continue;
      }
      final count = token.count;
      switch (token.letter) {
        case 'G':
          field('era', _era(shifted.year, count));
        case 'y':
          final year = switch (shifted.year > 0) {
            true => shifted.year,
            false => 1 - shifted.year,
          };
          field(
            'year',
            switch (count) {
              2 => '${year % 100}'.padLeft(2, '0'),
              _ => '$year'.padLeft(count, '0'),
            },
          );
        case 'M':
          field(
            'month',
            switch (count) {
              1 => '${shifted.month}',
              2 => '${shifted.month}'.padLeft(2, '0'),
              3 => data.monthsShort[shifted.month - 1],
              4 => data.months[shifted.month - 1],
              _ => data.months[shifted.month - 1].substring(0, 1),
            },
          );
        case 'L':
          field(
            'month',
            (data.standaloneMonths ?? data.months)[shifted.month - 1],
          );
        case 'd':
          field('day', '${shifted.day}'.padLeft(count, '0'));
        case 'E':
          final index = shifted.weekday % 7;
          field(
            'weekday',
            switch (count) {
              4 => data.weekdays[index],
              5 || 6 => data.weekdays[index].substring(0, 1).toUpperCase(),
              _ => data.weekdaysShort[index],
            },
          );
        case 'a':
          field(
            'dayPeriod',
            switch (shifted.hour < 12) {
              true => data.am,
              false => data.pm,
            },
          );
        case 'B':
          field('dayPeriod', _flexibleDayPeriod(shifted.hour));
        case 'h':
          final hour = switch (shifted.hour % 12) {
            0 => 12,
            final other => other,
          };
          field('hour', '$hour'.padLeft(count, '0'));
        case 'K':
          field('hour', '${shifted.hour % 12}'.padLeft(count, '0'));
        case 'H':
          field('hour', '${shifted.hour}'.padLeft(count, '0'));
        case 'k':
          final hour = switch (shifted.hour) {
            0 => 24,
            final other => other,
          };
          field('hour', '$hour'.padLeft(count, '0'));
        case 'm':
          field('minute', '${shifted.minute}'.padLeft(count, '0'));
        case 's':
          field('second', '${shifted.second}'.padLeft(count, '0'));
        case 'S':
          final millis = '${shifted.millisecond}'.padLeft(3, '0');
          field('fractionalSecond', millis.substring(0, count.clamp(1, 3)));
        case 'z':
          field('timeZoneName', _zoneName(utcMillis, offset, long: count >= 4));
        default:
          literal.write(token.letter * count);
      }
    }
    flush();
    return parts;
  }

  static String _flexibleDayPeriod(int hour) {
    if (hour < 12) return 'in the morning';
    if (hour < 18) return 'in the afternoon';
    if (hour < 21) return 'in the evening';
    return 'at night';
  }

  int _offsetMinutes(int utcMillis) {
    final fixed = zone;
    if (fixed != null) return fixed.offsetAt(utcMillis);
    return DateTime.fromMillisecondsSinceEpoch(
      utcMillis,
    ).timeZoneOffset.inMinutes;
  }

  String _era(int year, int count) {
    final bc = year <= 0;
    return switch (count) {
      4 => switch (bc) {
        true => 'Before Christ',
        false => 'Anno Domini',
      },
      5 => switch (bc) {
        true => 'B',
        false => 'A',
      },
      _ => switch (bc) {
        true => 'BC',
        false => 'AD',
      },
    };
  }

  String _zoneName(int utcMillis, int offset, {required bool long}) {
    final fixed = zone;
    final english = DateLocale.of(locale) == DateLocale.english;
    if (fixed != null &&
        fixed.standardMinutes == 0 &&
        fixed.rule == DaylightRule.none &&
        fixed.id == 'UTC') {
      return switch (long) {
        true => 'Coordinated Universal Time',
        false => 'UTC',
      };
    }
    if (fixed != null && english) {
      final daylight = fixed.isDaylight(utcMillis);
      final named = switch (long) {
        true => Zones.longName(fixed, daylight: daylight),
        false => switch (daylight) {
          true => fixed.daylightShort,
          false => fixed.standardShort,
        },
      };
      if (named != null) return named;
    }
    final sign = switch (offset < 0) {
      true => '-',
      false => '+',
    };
    final absolute = offset.abs();
    final hours = absolute ~/ 60;
    final minutes = absolute % 60;
    if (offset == 0) return 'GMT+0';
    if (long) {
      return 'GMT$sign${'$hours'.padLeft(2, '0')}:${'$minutes'.padLeft(2, '0')}';
    }
    if (minutes == 0) return 'GMT$sign$hours';
    return 'GMT$sign$hours:${'$minutes'.padLeft(2, '0')}';
  }
}

final class _Token {
  _Token.field(this.letter, this.count) : literal = null, raw = '';
  _Token.literal(this.literal, this.raw) : letter = '', count = 0;

  final String letter;
  final int count;

  /// The text of a literal, without pattern quoting; `null` for a field.
  final String? literal;

  /// The literal as it reads in a pattern, quotes included.
  final String raw;
}
