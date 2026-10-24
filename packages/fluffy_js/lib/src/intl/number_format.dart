import 'dart:math' as math;

import 'package:fluffy_js/src/intl/decimal.dart';
import 'package:fluffy_js/src/intl/number_locale.dart';

/// One piece of a formatted number, as `formatToParts` reports it.
typedef Part = ({String type, String value});

/// What `Intl.NumberFormat` was asked for, with every default settled.
final class NumberFormatSpec {
  NumberFormatSpec({
    required this.locale,
    this.style = 'decimal',
    this.currency = '',
    this.currencyDisplay = 'symbol',
    this.currencySign = 'standard',
    this.unit = '',
    this.unitDisplay = 'short',
    this.notation = 'standard',
    this.compactDisplay = 'short',
    this.signDisplay = 'auto',
    this.grouping = 'auto',
    this.minInteger = 1,
    required this.minFraction,
    required this.maxFraction,
    this.minSignificant,
    this.maxSignificant,
    this.explicitDigits = false,
  }) : data = NumberLocale.of(locale);

  final String locale;
  final String style;
  final String currency;
  final String currencyDisplay;
  final String currencySign;
  final String unit;
  final String unitDisplay;
  final String notation;
  final String compactDisplay;
  final String signDisplay;

  /// `auto`, `always`, `min2` or `false`.
  final String grouping;
  final int minInteger;
  final int minFraction;
  final int maxFraction;
  final int? minSignificant;
  final int? maxSignificant;

  /// Whether the caller chose digit counts, which switches off the compact
  /// notation's own rounding.
  final bool explicitDigits;
  final NumberLocale data;

  /// Default fraction digit bounds for a style and notation.
  static (int, int) defaultFraction({
    required String style,
    required String currency,
    required String notation,
  }) {
    if (style == 'currency' && notation == 'standard') {
      final digits = Currencies.digits(currency);
      return (digits, digits);
    }
    return switch (style) {
      'percent' => (0, 0),
      _ => (0, 3),
    };
  }

  /// [value] as parts. [negative] carries the sign, which survives `-0`.
  List<Part> format(Decimal value, {required bool negative}) {
    final parts = <Part>[];
    var number = value;
    if (style == 'percent') number = number.shifted(2);

    var compact = '';
    var exponent = 0;
    var rounded = number;
    switch (notation) {
      case 'compact':
        final scaled = _compact(number);
        rounded = scaled.$1;
        compact = scaled.$2;
      case 'scientific' || 'engineering':
        final result = _scientific(number);
        rounded = result.$1;
        exponent = result.$2;
      default:
        rounded = _round(number);
    }

    final isZero = rounded.isZero;
    final sign = _sign(negative: negative, isZero: isZero);
    final body = <Part>[];
    final padded = _digits(rounded, compact: notation == 'compact');
    _group(body, padded.$1);
    if (padded.$2.isNotEmpty) {
      body.add((type: 'decimal', value: data.decimal));
      body.add((type: 'fraction', value: padded.$2));
    }
    if (notation == 'scientific' || notation == 'engineering') {
      body.add((type: 'exponentSeparator', value: 'E'));
      if (exponent < 0) {
        body.add((type: 'exponentMinusSign', value: data.minus));
      }
      body.add((type: 'exponentInteger', value: '${exponent.abs()}'));
    }
    if (compact.isNotEmpty) {
      final spaced = compactDisplay == 'long' || data.compactShort != null;
      if (spaced) {
        body.add((
          type: 'literal',
          value: switch (compactDisplay) {
            'long' => ' ',
            _ => '\u00A0',
          },
        ));
      }
      body.add((type: 'compact', value: compact.trim()));
    }
    _wrap(parts, body, sign: sign, negative: negative && sign.isNotEmpty);
    return parts;
  }

  /// Text for non-finite values.
  List<Part> special(double value) {
    final text = switch (value.isNaN) {
      true => (type: 'nan', value: 'NaN'),
      false => (type: 'infinity', value: '∞'),
    };
    final negative = value.isNegative && !value.isNaN;
    final sign = _sign(negative: negative, isZero: false, nan: value.isNaN);
    final parts = <Part>[];
    _wrap(parts, [text], sign: sign, negative: negative && sign.isNotEmpty);
    return parts;
  }

  String _sign({
    required bool negative,
    required bool isZero,
    bool nan = false,
  }) {
    switch (signDisplay) {
      case 'never':
        return '';
      case 'always':
        return switch (negative) {
          true => data.minus,
          false => '+',
        };
      case 'exceptZero':
        if (isZero || nan) return '';
        return switch (negative) {
          true => data.minus,
          false => '+',
        };
      case 'negative':
        if (isZero || !negative) return '';
        return data.minus;
      default:
        return switch (negative) {
          true => data.minus,
          false => '',
        };
    }
  }

  Decimal _round(Decimal number) {
    final significant = maxSignificant;
    if (significant != null) return number.roundedToSignificant(significant);
    return number.roundedToFraction(maxFraction);
  }

  /// Integer and fraction text of [number], padded to the minimums.
  (String, String) _digits(Decimal number, {required bool compact}) {
    var integer = number.integerPart;
    var fraction = number.fractionPart;
    final minSignificantDigits = minSignificant;
    if (maxSignificant != null && minSignificantDigits != null) {
      final shown = switch (number.isZero) {
        true => 1,
        false => number.digits.length,
      };
      final lead = switch (number.exponent > 0) {
        true => number.exponent,
        false => 0,
      };
      if (shown < minSignificantDigits) {
        final extra = minSignificantDigits - shown;
        fraction = switch (number.isZero) {
          true => '0' * (minSignificantDigits - 1),
          false => switch (lead >= shown) {
            true => fraction.padRight(
              math.max(0, minSignificantDigits - lead),
              '0',
            ),
            false => fraction.padRight(fraction.length + extra, '0'),
          },
        };
      }
    } else if (!compact || minFraction > 0) {
      fraction = fraction.padRight(minFraction, '0');
    }
    integer = integer.padLeft(minInteger, '0');
    return (integer, fraction);
  }

  void _group(List<Part> out, String integer) {
    final useGroups = switch (grouping) {
      'false' => false,
      'min2' => integer.length >= 5,
      'always' => integer.length > 3,
      _ => integer.length >= 3 + data.minGrouping,
    };
    if (!useGroups) {
      out.add((type: 'integer', value: integer));
      return;
    }
    final chunks = <String>[];
    var end = integer.length;
    var size = 3;
    while (end > 0) {
      final start = math.max(0, end - size);
      chunks.insert(0, integer.substring(start, end));
      end = start;
      if (data.indian) size = 2;
    }
    for (var index = 0; index < chunks.length; index++) {
      if (index > 0) out.add((type: 'group', value: data.group));
      out.add((type: 'integer', value: chunks[index]));
    }
  }

  (Decimal, String) _compact(Decimal number) {
    const suffixes = ['', 'K', 'M', 'B', 'T'];
    const longSuffixes = ['', ' thousand', ' million', ' billion', ' trillion'];
    var tier = switch (number.isZero) {
      true => 0,
      false => ((number.integerLength - 1) ~/ 3).clamp(0, 4),
    };
    final locale = data.compactShort;
    if (locale != null && compactDisplay == 'short') {
      while (tier > 0 && locale[tier].isEmpty) {
        tier--;
      }
    }
    while (true) {
      final scaled = number.shifted(-3 * tier);
      final Decimal rounded;
      if (maxSignificant != null || explicitDigits) {
        rounded = _round(scaled);
      } else if (scaled.integerLength >= 2) {
        rounded = scaled.roundedToFraction(0);
      } else {
        rounded = scaled.roundedToSignificant(2);
      }
      if (rounded.integerLength >= 4 && tier < 4) {
        tier++;
        continue;
      }
      final suffix = switch (compactDisplay) {
        'long' => longSuffixes[tier],
        _ => switch (locale) {
          final List<String> names => names[tier],
          _ => suffixes[tier],
        },
      };
      return (rounded, suffix);
    }
  }

  (Decimal, int) _scientific(Decimal number) {
    if (number.isZero) return (number, 0);
    var exponent = number.exponent - 1;
    if (notation == 'engineering') {
      exponent = (exponent / 3).floor() * 3;
    }
    var mantissa = number.shifted(-exponent);
    var rounded = _round(mantissa);
    final limit = switch (notation) {
      'engineering' => 1000,
      _ => 10,
    };
    if (rounded.integerLength >
        switch (limit) {
          10 => 1,
          _ => 3,
        }) {
      exponent += switch (notation) {
        'engineering' => 3,
        _ => 1,
      };
      mantissa = number.shifted(-exponent);
      rounded = _round(mantissa);
    }
    return (rounded, exponent);
  }

  void _wrap(
    List<Part> out,
    List<Part> body, {
    required String sign,
    required bool negative,
  }) {
    final signType = switch (sign) {
      '+' => 'plusSign',
      _ => 'minusSign',
    };
    void signPart() {
      if (sign.isNotEmpty) out.add((type: signType, value: sign));
    }

    switch (style) {
      case 'percent':
        if (data.percentBefore) {
          signPart();
          out.add((type: 'percentSign', value: '%'));
          out.addAll(body);
          return;
        }
        signPart();
        out.addAll(body);
        if (data.percentGap.isNotEmpty) {
          out.add((type: 'literal', value: data.percentGap));
        }
        out.add((type: 'percentSign', value: '%'));
      case 'currency':
        _currency(out, body, sign, signType, negative);
      case 'unit':
        signPart();
        out.addAll(body);
        _unit(out, body);
      default:
        signPart();
        out.addAll(body);
    }
  }

  void _currency(
    List<Part> out,
    List<Part> body,
    String sign,
    String signType,
    bool negative,
  ) {
    final accounting = currencySign == 'accounting' && sign == data.minus;
    final symbol = switch (currencyDisplay) {
      'code' => currency,
      'name' => currency,
      'narrowSymbol' =>
        Currencies.symbol(currency, locale, narrow: true) ?? currency,
      _ => Currencies.symbol(currency, locale) ?? currency,
    };
    if (currencyDisplay == 'name') {
      if (sign.isNotEmpty) out.add((type: signType, value: sign));
      out.addAll(body);
      final plural =
          body.any((part) => part.type == 'fraction') ||
          body.map((part) => part.value).join() != '1';
      out
        ..add((type: 'literal', value: ' '))
        ..add((
          type: 'currency',
          value: Currencies.name(currency, plural: plural),
        ));
      return;
    }
    final alphabetic = RegExp(r'[A-Za-z]$').hasMatch(symbol);
    final gap = switch (data.currencyGap.isNotEmpty) {
      true => data.currencyGap,
      false => switch (alphabetic) {
        true => ' ',
        false => '',
      },
    };
    if (data.currencyAfter) {
      if (accounting) out.add((type: 'literal', value: '('));
      if (sign.isNotEmpty && !accounting) {
        out.add((type: signType, value: sign));
      }
      out.addAll(body);
      out.add((
        type: 'literal',
        value: switch (gap.isEmpty) {
          true => '\u00A0',
          false => gap,
        },
      ));
      out.add((type: 'currency', value: symbol));
      if (accounting) out.add((type: 'literal', value: ')'));
      return;
    }
    if (accounting) {
      out.add((type: 'literal', value: '('));
    } else if (sign.isNotEmpty) {
      out.add((type: signType, value: sign));
    }
    out.add((type: 'currency', value: symbol));
    if (gap.isNotEmpty) out.add((type: 'literal', value: gap));
    out.addAll(body);
    if (accounting) out.add((type: 'literal', value: ')'));
  }

  void _unit(List<Part> out, List<Part> body) {
    final text = body.map((part) => part.value).join();
    final plural = text != '1';
    final forms = _units[unit];
    if (forms == null) {
      out
        ..add((type: 'literal', value: ' '))
        ..add((type: 'unit', value: unit));
      return;
    }
    final (short, long, narrow) = forms;
    final (singular, many) = long;
    final spelled = switch (unitDisplay) {
      'long' => (
        gap: ' ',
        text: switch (plural) {
          true => many,
          false => singular,
        },
      ),
      'narrow' => (gap: narrow.$1, text: narrow.$2),
      _ => (
        gap: short.$1,
        text: switch (plural && short.$3 != null) {
          true => short.$3 ?? short.$2,
          false => short.$2,
        },
      ),
    };
    if (spelled.gap.isNotEmpty) {
      out.add((type: 'literal', value: spelled.gap));
    }
    out.add((type: 'unit', value: spelled.text));
  }

  // short: (gap, text, plural text?), long: (singular, plural), narrow: (gap, text)
  static const _units =
      <
        String,
        (
          (String, String, String?),
          (String, String),
          (String, String),
        )
      >{
        'byte': ((' ', 'byte', null), ('byte', 'bytes'), ('', 'B')),
        'kilobyte': ((' ', 'kB', null), ('kilobyte', 'kilobytes'), ('', 'kB')),
        'megabyte': ((' ', 'MB', null), ('megabyte', 'megabytes'), ('', 'MB')),
        'gigabyte': ((' ', 'GB', null), ('gigabyte', 'gigabytes'), ('', 'GB')),
        'terabyte': ((' ', 'TB', null), ('terabyte', 'terabytes'), ('', 'TB')),
        'petabyte': ((' ', 'PB', null), ('petabyte', 'petabytes'), ('', 'PB')),
        'bit': ((' ', 'bit', null), ('bit', 'bits'), ('', 'bit')),
        'percent': (('', '%', null), ('percent', 'percent'), ('', '%')),
        'second': ((' ', 'sec', null), ('second', 'seconds'), ('', 's')),
        'minute': ((' ', 'min', null), ('minute', 'minutes'), ('', 'm')),
        'hour': ((' ', 'hr', null), ('hour', 'hours'), ('', 'h')),
        'day': ((' ', 'day', 'days'), ('day', 'days'), ('', 'd')),
        'week': ((' ', 'wk', 'wks'), ('week', 'weeks'), ('', 'w')),
        'month': ((' ', 'mth', 'mths'), ('month', 'months'), ('', 'm')),
        'year': ((' ', 'yr', 'yrs'), ('year', 'years'), ('', 'y')),
        'millisecond': (
          (' ', 'ms', null),
          ('millisecond', 'milliseconds'),
          ('', 'ms'),
        ),
        'meter': ((' ', 'm', null), ('meter', 'meters'), ('', 'm')),
        'kilometer': (
          (' ', 'km', null),
          ('kilometer', 'kilometers'),
          ('', 'km'),
        ),
        'centimeter': (
          (' ', 'cm', null),
          ('centimeter', 'centimeters'),
          ('', 'cm'),
        ),
        'millimeter': (
          (' ', 'mm', null),
          ('millimeter', 'millimeters'),
          ('', 'mm'),
        ),
        'mile': ((' ', 'mi', null), ('mile', 'miles'), ('', 'mi')),
        'foot': ((' ', 'ft', null), ('foot', 'feet'), ('', '′')),
        'inch': ((' ', 'in', null), ('inch', 'inches'), ('', '″')),
        'yard': ((' ', 'yd', null), ('yard', 'yards'), ('', 'yd')),
        'kilogram': ((' ', 'kg', null), ('kilogram', 'kilograms'), ('', 'kg')),
        'gram': ((' ', 'g', null), ('gram', 'grams'), ('', 'g')),
        'pound': ((' ', 'lb', null), ('pound', 'pounds'), ('', '#')),
        'ounce': ((' ', 'oz', null), ('ounce', 'ounces'), ('', 'oz')),
        'liter': ((' ', 'L', null), ('liter', 'liters'), ('', 'L')),
        'milliliter': (
          (' ', 'mL', null),
          ('milliliter', 'milliliters'),
          ('', 'mL'),
        ),
        'celsius': (
          ('', '°C', null),
          ('degree Celsius', 'degrees Celsius'),
          ('', '°C'),
        ),
        'fahrenheit': (
          ('', '°F', null),
          ('degree Fahrenheit', 'degrees Fahrenheit'),
          ('', '°'),
        ),
        'degree': ((' ', 'deg', null), ('degree', 'degrees'), ('', '°')),
        'kilometer-per-hour': (
          (' ', 'km/h', null),
          ('kilometer per hour', 'kilometers per hour'),
          ('', 'km/h'),
        ),
        'mile-per-hour': (
          (' ', 'mph', null),
          ('mile per hour', 'miles per hour'),
          ('', 'mph'),
        ),
        'meter-per-second': (
          (' ', 'm/s', null),
          ('meter per second', 'meters per second'),
          ('', 'm/s'),
        ),
      };
}

/// `Intl.NumberFormat` output as text.
String partsToString(List<Part> parts) =>
    parts.map((part) => part.value).join();
