import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/builtins/intl_support.dart';
import 'package:fluffy_js/src/intl/collator.dart';
import 'package:fluffy_js/src/intl/decimal.dart';
import 'package:fluffy_js/src/intl/display_names.dart';
import 'package:fluffy_js/src/intl/list_format.dart';
import 'package:fluffy_js/src/intl/locale.dart';
import 'package:fluffy_js/src/intl/number_format.dart';
import 'package:fluffy_js/src/intl/plural.dart';
import 'package:fluffy_js/src/intl/relative_time.dart';
import 'package:fluffy_js/src/intl/segmenter.dart';
import 'package:fluffy_js/src/intl/zones.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

final class JsPluralRules extends JsObject {
  JsPluralRules(super.proto, this.locale, this.ordinal);

  final String locale;
  final bool ordinal;

  @override
  String get className => 'Intl.PluralRules';
}

final class JsRelativeTimeFormat extends JsObject {
  JsRelativeTimeFormat(super.proto, this.locale, this.style, this.numeric);

  final String locale;
  final String style;
  final String numeric;

  @override
  String get className => 'Intl.RelativeTimeFormat';
}

final class JsListFormat extends JsObject {
  JsListFormat(super.proto, this.locale, this.type, this.style);

  final String locale;
  final String type;
  final String style;

  @override
  String get className => 'Intl.ListFormat';
}

final class JsCollator extends JsObject {
  JsCollator(super.proto, this.locale, this.usage, this.collation);

  final String locale;
  final String usage;
  final Collation collation;

  @override
  String get className => 'Intl.Collator';
}

final class JsSegmenter extends JsObject {
  JsSegmenter(super.proto, this.locale, this.granularity);

  final String locale;
  final String granularity;

  @override
  String get className => 'Intl.Segmenter';
}

final class JsDisplayNames extends JsObject {
  JsDisplayNames(
    super.proto,
    this.locale,
    this.type,
    this.style,
    this.fallback,
  );

  final String locale;
  final String type;
  final String style;
  final String fallback;

  @override
  String get className => 'Intl.DisplayNames';
}

T _self<T>(Interpreter vm, Object? value, String what) {
  if (value is T) return value;
  vm.throwError('TypeError', 'Method $what called on incompatible receiver');
}

void installPluralRules(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  support.constructor('PluralRules', proto, (args, target) {
    final options = support.options(argAt(args, 1));
    final type =
        support.string(options, 'type', const [
          'cardinal',
          'ordinal',
        ], 'PluralRules') ??
        'cardinal';
    return JsPluralRules(
      vm.prototypeFor(target, proto),
      support.locale(argAt(args, 0)),
      type == 'ordinal',
    );
  }, callable: false);
  String select(Object? thisValue, Object? value) {
    final rules = _self<JsPluralRules>(vm, thisValue, 'select');
    final number = vm.toNumber(value).toDouble();
    if (number.isNaN || number.isInfinite) return 'other';
    return PluralRules.select(
      Locales.language(rules.locale),
      number,
      ordinal: rules.ordinal,
    );
  }

  vm.method(
    proto,
    'select',
    (thisValue, args) => select(thisValue, argAt(args, 0)),
    arity: 1,
  );
  vm.method(
    proto,
    'selectRange',
    (thisValue, args) => select(thisValue, argAt(args, 1)),
    arity: 2,
  );
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final rules = _self<JsPluralRules>(vm, thisValue, 'resolvedOptions');
    return vm.newObject()
      ..put('locale', rules.locale)
      ..put('type', switch (rules.ordinal) {
        true => 'ordinal',
        false => 'cardinal',
      })
      ..put('minimumIntegerDigits', 1)
      ..put('minimumFractionDigits', 0)
      ..put('maximumFractionDigits', 3)
      ..put(
        'pluralCategories',
        vm.newArray(
          PluralRules.categories(
            Locales.language(rules.locale),
            ordinal: rules.ordinal,
          ),
        ),
      )
      ..put('roundingIncrement', 1)
      ..put('roundingMode', 'halfExpand')
      ..put('roundingPriority', 'auto')
      ..put('trailingZeroDisplay', 'auto');
  });
}

void installRelativeTimeFormat(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  support.constructor('RelativeTimeFormat', proto, (args, target) {
    final options = support.options(argAt(args, 1));
    final style =
        support.string(options, 'style', const [
          'long',
          'short',
          'narrow',
        ], 'RelativeTimeFormat') ??
        'long';
    final numeric =
        support.string(options, 'numeric', const [
          'always',
          'auto',
        ], 'RelativeTimeFormat') ??
        'always';
    return JsRelativeTimeFormat(
      vm.prototypeFor(target, proto),
      support.locale(argAt(args, 0)),
      style,
      numeric,
    );
  }, callable: false);

  List<RelativePart> parts(Object? thisValue, List<Object?> args) {
    final format = _self<JsRelativeTimeFormat>(vm, thisValue, 'format');
    final value = vm.toNumber(argAt(args, 0)).toDouble();
    final text = vm.toStringValue(argAt(args, 1));
    final unit = RelativeTime.canonical(text);
    if (unit == null) {
      vm.throwError('RangeError', "Invalid unit argument for format() '$text'");
    }
    if (value.isNaN || value.isInfinite) {
      vm.throwError(
        'RangeError',
        'Value need to be finite number for Intl.RelativeTimeFormat.prototype.format()',
      );
    }
    final spec = NumberFormatSpec(
      locale: format.locale,
      minFraction: 0,
      maxFraction: 3,
    );
    return RelativeTime.format(
      value: value,
      unit: unit,
      style: format.style,
      numeric: format.numeric,
      number: (absolute) =>
          spec.format(Decimal.fromDouble(absolute), negative: false),
    );
  }

  vm.method(
    proto,
    'format',
    (thisValue, args) =>
        parts(thisValue, args).map((part) => part.value).join(),
    arity: 2,
  );
  vm.method(proto, 'formatToParts', (thisValue, args) {
    return vm.newArray([
      for (final part in parts(thisValue, args))
        support.partObject(part.type, part.value)..let((object) {
          if (part.unit != null) object.put('unit', part.unit);
        }),
    ]);
  }, arity: 2);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final format = _self<JsRelativeTimeFormat>(
      vm,
      thisValue,
      'resolvedOptions',
    );
    return vm.newObject()
      ..put('locale', format.locale)
      ..put('style', format.style)
      ..put('numeric', format.numeric)
      ..put('numberingSystem', 'latn');
  });
}

extension on JsObject {
  JsObject let(void Function(JsObject object) action) {
    action(this);
    return this;
  }
}

void installListFormat(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  support.constructor('ListFormat', proto, (args, target) {
    final options = support.options(argAt(args, 1));
    final type =
        support.string(options, 'type', const [
          'conjunction',
          'disjunction',
          'unit',
        ], 'ListFormat') ??
        'conjunction';
    final style =
        support.string(options, 'style', const [
          'long',
          'short',
          'narrow',
        ], 'ListFormat') ??
        'long';
    return JsListFormat(
      vm.prototypeFor(target, proto),
      support.locale(argAt(args, 0)),
      type,
      style,
    );
  }, callable: false);

  List<String> items(Object? value) {
    if (identical(value, undefined)) return const [];
    final out = <String>[];
    for (final item in vm.listFrom(value)) {
      if (item is! String) {
        vm.throwError(
          'TypeError',
          'Iterable yielded ${vm.toStringValue(item)} which is not a string',
        );
      }
      out.add(item);
    }
    return out;
  }

  String join(JsListFormat format, List<String> list) => ListPatterns.join(
    list,
    language: Locales.language(format.locale),
    region: Locales.region(format.locale),
    type: format.type,
    style: format.style,
  );

  vm.method(proto, 'format', (thisValue, args) {
    final format = _self<JsListFormat>(vm, thisValue, 'format');
    return join(format, items(argAt(args, 0)));
  }, arity: 1);
  vm.method(proto, 'formatToParts', (thisValue, args) {
    final format = _self<JsListFormat>(vm, thisValue, 'formatToParts');
    final list = items(argAt(args, 0));
    final markers = [
      for (var index = 0; index < list.length; index++) '\u0000$index\u0000',
    ];
    final joined = join(format, markers);
    final out = <Object?>[];
    var cursor = 0;
    for (final match in RegExp('\u0000(\\d+)\u0000').allMatches(joined)) {
      if (match.start > cursor) {
        out.add(
          support.partObject('literal', joined.substring(cursor, match.start)),
        );
      }
      out.add(
        support.partObject(
          'element',
          list[int.parse(match.group(1) ?? '0')],
        ),
      );
      cursor = match.end;
    }
    if (cursor < joined.length) {
      out.add(support.partObject('literal', joined.substring(cursor)));
    }
    return vm.newArray(out);
  }, arity: 1);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final format = _self<JsListFormat>(vm, thisValue, 'resolvedOptions');
    return vm.newObject()
      ..put('locale', format.locale)
      ..put('type', format.type)
      ..put('style', format.style);
  });
}

/// A collator for `localeCompare` and `Intl.Collator`.
JsCollator makeCollator(
  IntlSupport support,
  Object? locales,
  Object? rawOptions,
  JsObject proto,
) {
  final options = support.options(rawOptions);
  final locale = support.locale(locales);
  const service = 'Collator';
  final usage =
      support.string(options, 'usage', const ['sort', 'search'], service) ??
      'sort';
  final sensitivity =
      support.string(options, 'sensitivity', const [
        'base',
        'accent',
        'case',
        'variant',
      ], service) ??
      'variant';
  final ignore = support.boolean(options, 'ignorePunctuation') ?? false;
  final numericOption = support.boolean(options, 'numeric');
  final caseFirstOption = support.string(options, 'caseFirst', const [
    'upper',
    'lower',
    'false',
  ], service);
  final numeric =
      numericOption ??
      (support.extension(locales, 'kn') == 'true' ||
          support.extension(locales, 'kn') == '');
  final caseFirst =
      caseFirstOption ?? support.extension(locales, 'kf') ?? 'false';
  return JsCollator(
    proto,
    locale,
    usage,
    Collation(
      language: Locales.language(locale),
      numeric: numeric,
      caseFirst: caseFirst,
      sensitivity: sensitivity,
      ignorePunctuation: ignore,
    ),
  );
}

JsObject installCollatorService(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  final bound = Expando<JsFunction>();
  support.constructor(
    'Collator',
    proto,
    (args, target) => makeCollator(
      support,
      argAt(args, 0),
      argAt(args, 1),
      vm.prototypeFor(target, proto),
    ),
  );
  support.boundGetter(proto, 'compare', bound, (object, args) {
    final collator = _self<JsCollator>(vm, object, 'compare');
    final a = vm.toStringValue(argAt(args, 0));
    final b = vm.toStringValue(argAt(args, 1));
    return collator.collation.compare(a, b);
  }, arity: 2);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final collator = _self<JsCollator>(vm, thisValue, 'resolvedOptions');
    final data = collator.collation;
    return vm.newObject()
      ..put('locale', collator.locale)
      ..put('usage', collator.usage)
      ..put('sensitivity', data.sensitivity)
      ..put('ignorePunctuation', data.ignorePunctuation)
      ..put('collation', 'default')
      ..put('numeric', data.numeric)
      ..put('caseFirst', data.caseFirst);
  });
  return proto;
}

void installSegmenter(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  final segmentsProto = support.newProto();
  support.constructor('Segmenter', proto, (args, target) {
    final options = support.options(argAt(args, 1));
    final granularity =
        support.string(options, 'granularity', const [
          'grapheme',
          'word',
          'sentence',
        ], 'Segmenter') ??
        'grapheme';
    return JsSegmenter(
      vm.prototypeFor(target, proto),
      support.locale(argAt(args, 0)),
      granularity,
    );
  }, callable: false);

  JsObject describe(String text, Segment segment, String granularity) {
    final object = vm.newObject()
      ..put('segment', text.substring(segment.start, segment.end))
      ..put('index', segment.start)
      ..put('input', text);
    if (granularity == 'word') object.put('isWordLike', segment.wordLike);
    return object;
  }

  vm.method(proto, 'segment', (thisValue, args) {
    final segmenter = _self<JsSegmenter>(vm, thisValue, 'segment');
    final text = vm.toStringValue(argAt(args, 0));
    final list = switch (segmenter.granularity) {
      'word' => Segmenter.words(text),
      'sentence' => Segmenter.sentences(text),
      _ => Segmenter.graphemes(text),
    };
    final result = JsObject(segmentsProto);
    result.put(
      '@@segments',
      vm.newArray([
        for (final s in list) describe(text, s, segmenter.granularity),
      ]),
    );
    result.nonEnumerable = {'@@segments'};
    return result;
  }, arity: 1);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final segmenter = _self<JsSegmenter>(vm, thisValue, 'resolvedOptions');
    return vm.newObject()
      ..put('locale', segmenter.locale)
      ..put('granularity', segmenter.granularity);
  });
  vm.method(segmentsProto, 'containing', (thisValue, args) {
    final holder = thisValue;
    if (holder is! JsObject) return undefined;
    final list = holder.lookup('@@segments');
    if (list is! JsArray) return undefined;
    final index = vm.toNumber(argAt(args, 0)).toInt();
    for (final item in list.list) {
      if (item is! JsObject) continue;
      final start = item.lookup('index');
      final text = item.lookup('segment');
      if (start is num &&
          text is String &&
          index >= start &&
          index < start + text.length) {
        return item;
      }
    }
    return undefined;
  }, arity: 1);
  vm.method(segmentsProto, '@@iterator', (thisValue, _) {
    final holder = thisValue;
    final list = switch (holder) {
      final JsObject object => object.lookup('@@segments'),
      _ => null,
    };
    return vm.listIterator(switch (list) {
      final JsArray array => array.list,
      _ => const <Object?>[],
    });
  });
}

void installDisplayNames(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  support.constructor('DisplayNames', proto, (args, target) {
    final options = support.options(argAt(args, 1));
    if (options == null) {
      vm.throwError('TypeError', 'Required option "type" is missing');
    }
    final type = support.string(options, 'type', const [
      'language',
      'region',
      'script',
      'currency',
      'calendar',
      'dateTimeField',
    ], 'DisplayNames');
    if (type == null) {
      vm.throwError('TypeError', 'Required option "type" is missing');
    }
    final style =
        support.string(options, 'style', const [
          'narrow',
          'short',
          'long',
        ], 'DisplayNames') ??
        'long';
    final fallback =
        support.string(options, 'fallback', const [
          'code',
          'none',
        ], 'DisplayNames') ??
        'code';
    return JsDisplayNames(
      vm.prototypeFor(target, proto),
      support.locale(argAt(args, 0)),
      type,
      style,
      fallback,
    );
  }, callable: false);

  vm.method(proto, 'of', (thisValue, args) {
    final names = _self<JsDisplayNames>(vm, thisValue, 'of');
    final code = vm.toStringValue(argAt(args, 0));
    String? found;
    var shown = code;
    switch (names.type) {
      case 'region':
        shown = code.toUpperCase();
        found = DisplayNameData.regions[shown];
      case 'currency':
        shown = code.toUpperCase();
        found = DisplayNameData.currencies[shown];
      case 'script':
        shown = code.isEmpty
            ? code
            : '${code[0].toUpperCase()}${code.substring(1).toLowerCase()}';
        found = DisplayNameData.scripts[shown];
      case 'calendar':
        found = DisplayNameData.calendars[code];
      case 'dateTimeField':
        found = DisplayNameData.dateTimeFields[code];
      default:
        shown = Locales.canonical(code) ?? code;
        found = DisplayNameData.languages[shown];
        if (found == null) {
          final parts = shown.split('-');
          final language = DisplayNameData.languages[parts.first];
          if (language != null && parts.length > 1) {
            final extra = <String>[];
            for (final part in parts.skip(1)) {
              final name =
                  DisplayNameData.regions[part] ??
                  DisplayNameData.scripts[part];
              if (name != null) extra.add(name);
            }
            if (extra.isNotEmpty) found = '$language (${extra.join(', ')})';
          }
        }
    }
    if (found != null) return found;
    return switch (names.fallback) {
      'none' => undefined,
      _ => shown,
    };
  }, arity: 1);
  vm.method(proto, 'resolvedOptions', (thisValue, _) {
    final names = _self<JsDisplayNames>(vm, thisValue, 'resolvedOptions');
    final result = vm.newObject()
      ..put('locale', names.locale)
      ..put('style', names.style)
      ..put('type', names.type)
      ..put('fallback', names.fallback);
    if (names.type == 'language') result.put('languageDisplay', 'dialect');
    return result;
  });
}

/// The parts of a language tag that `Intl.Locale` reads.
final class _Tag {
  _Tag(this.language, this.script, this.region, this.variants, this.keywords);

  final String language;
  final String script;
  final String region;
  final List<String> variants;
  final Map<String, String> keywords;

  factory _Tag.parse(String tag) {
    final parts = tag.split('-');
    var index = 1;
    var script = '';
    var region = '';
    final variants = <String>[];
    if (index < parts.length &&
        parts[index].length == 4 &&
        RegExp(r'^[A-Za-z]+$').hasMatch(parts[index])) {
      script = parts[index++];
    }
    if (index < parts.length &&
        (parts[index].length == 2 &&
                RegExp(r'^[A-Za-z]+$').hasMatch(parts[index]) ||
            RegExp(r'^\d{3}$').hasMatch(parts[index]))) {
      region = parts[index++];
    }
    while (index < parts.length && parts[index].length > 1) {
      variants.add(parts[index++]);
    }
    final keywords = <String, String>{};
    if (index < parts.length && parts[index] == 'u') {
      index++;
      String? key;
      final values = <String>[];
      void flush() {
        final current = key;
        if (current != null) keywords[current] = values.join('-');
        values.clear();
      }

      while (index < parts.length && parts[index].length > 1) {
        final part = parts[index++];
        if (part.length == 2) {
          flush();
          key = part;
        } else {
          values.add(part);
        }
      }
      flush();
    }
    return _Tag(parts.first, script, region, variants, keywords);
  }

  String get base => [
    language,
    if (script.isNotEmpty) script,
    if (region.isNotEmpty) region,
    ...variants,
  ].join('-');

  String build() {
    if (keywords.isEmpty) return base;
    final keys = keywords.keys.toList()..sort();
    final extension = [
      for (final key in keys) ...[
        key,
        if ((keywords[key] ?? '').isNotEmpty && keywords[key] != 'true')
          keywords[key] ?? '',
      ],
    ].join('-');
    return '$base-u-$extension';
  }
}

void installLocale(IntlSupport support) {
  final vm = support.vm;
  final proto = support.newProto();
  support.constructor('Locale', proto, (args, target) {
    final first = argAt(args, 0);
    final tagText = switch (first) {
      final String text => text,
      final JsLocale locale => locale.tag,
      final JsObject object => vm.toStringValue(object),
      _ => vm.throwError(
        'TypeError',
        'First argument to Intl.Locale constructor can\'t be empty or missing',
      ),
    };
    final canonical = Locales.canonical(tagText);
    if (canonical == null) {
      vm.throwError('RangeError', 'Incorrect locale information provided');
    }
    var tag = _Tag.parse(canonical);
    final options = support.options(argAt(args, 1));
    String? text(String name) =>
        support.string(options, name, const [], 'Locale');
    var language = text('language') ?? tag.language;
    var script = text('script') ?? tag.script;
    var region = text('region') ?? tag.region;
    language = language.toLowerCase();
    if (script.isNotEmpty) {
      script = '${script[0].toUpperCase()}${script.substring(1).toLowerCase()}';
    }
    region = region.toUpperCase();
    final keywords = Map<String, String>.of(tag.keywords);
    void keyword(String option, String key, [List<String> allowed = const []]) {
      final value = support.string(options, option, allowed, 'Locale');
      if (value != null) keywords[key] = value;
    }

    keyword('calendar', 'ca');
    keyword('collation', 'co');
    keyword('hourCycle', 'hc', const ['h11', 'h12', 'h23', 'h24']);
    keyword('caseFirst', 'kf', const ['upper', 'lower', 'false']);
    keyword('numberingSystem', 'nu');
    final numeric = support.boolean(options, 'numeric');
    if (numeric != null) {
      keywords['kn'] = switch (numeric) {
        true => 'true',
        false => 'false',
      };
    }
    tag = _Tag(language, script, region, tag.variants, keywords);
    return JsLocale(vm.prototypeFor(target, proto), tag.build());
  }, callable: false);

  _Tag read(Object? value) =>
      _Tag.parse(_self<JsLocale>(vm, value, 'accessor').tag);
  void getter(String name, Object? Function(_Tag tag) pick) {
    vm.accessor(proto, name, (thisValue, _) => pick(read(thisValue)));
  }

  getter('language', (tag) => tag.language);
  getter(
    'script',
    (tag) => switch (tag.script.isEmpty) {
      true => undefined,
      false => tag.script,
    },
  );
  getter(
    'region',
    (tag) => switch (tag.region.isEmpty) {
      true => undefined,
      false => tag.region,
    },
  );
  getter('baseName', (tag) => tag.base);
  Object? keywordValue(_Tag tag, String key) => switch (tag.keywords[key]) {
    null => undefined,
    final value => value,
  };
  getter('calendar', (tag) => keywordValue(tag, 'ca'));
  getter('collation', (tag) => keywordValue(tag, 'co'));
  getter('hourCycle', (tag) => keywordValue(tag, 'hc'));
  getter('caseFirst', (tag) => keywordValue(tag, 'kf'));
  getter('numberingSystem', (tag) => keywordValue(tag, 'nu'));
  getter(
    'numeric',
    (tag) => tag.keywords['kn'] == 'true' || tag.keywords['kn'] == '',
  );
  vm.method(
    proto,
    'toString',
    (thisValue, _) => _self<JsLocale>(vm, thisValue, 'toString').tag,
  );
  vm.method(proto, 'maximize', (thisValue, _) {
    final locale = _self<JsLocale>(vm, thisValue, 'maximize');
    final tag = _Tag.parse(locale.tag);
    final likely = DisplayNameData.likely[tag.language];
    if (likely == null) return locale;
    final filled = _Tag(
      tag.language,
      switch (tag.script.isEmpty) {
        true => likely.$1,
        false => tag.script,
      },
      switch (tag.region.isEmpty) {
        true => likely.$2,
        false => tag.region,
      },
      tag.variants,
      tag.keywords,
    );
    return JsLocale(locale.proto, filled.build());
  });
  vm.method(proto, 'minimize', (thisValue, _) {
    final locale = _self<JsLocale>(vm, thisValue, 'minimize');
    final tag = _Tag.parse(locale.tag);
    final likely = DisplayNameData.likely[tag.language];
    var script = tag.script;
    var region = tag.region;
    if (likely != null) {
      if (script == likely.$1) script = '';
      if (region == likely.$2) region = '';
    }
    return JsLocale(
      locale.proto,
      _Tag(tag.language, script, region, tag.variants, tag.keywords).build(),
    );
  });
}

/// `Intl.getCanonicalLocales` and `Intl.supportedValuesOf`.
void installIntlFunctions(IntlSupport support) {
  final vm = support.vm;
  final intl = support.intl;
  vm.method(
    intl,
    'getCanonicalLocales',
    (_, args) => vm.newArray(support.requested(argAt(args, 0))),
    arity: 1,
  );
  vm.method(intl, 'supportedValuesOf', (_, args) {
    final key = vm.toStringValue(argAt(args, 0));
    final values = switch (key) {
      'calendar' => DisplayNameData.calendars.keys.toList(),
      'collation' => const ['default'],
      'currency' => DisplayNameData.currencies.keys.toList(),
      'numberingSystem' => const ['latn'],
      'timeZone' => Zones.names,
      'unit' => const [
        'byte',
        'celsius',
        'centimeter',
        'day',
        'degree',
        'fahrenheit',
        'foot',
        'gram',
        'hour',
        'inch',
        'kilobyte',
        'kilogram',
        'kilometer',
        'liter',
        'megabyte',
        'meter',
        'mile',
        'milliliter',
        'millimeter',
        'minute',
        'month',
        'ounce',
        'percent',
        'pound',
        'second',
        'week',
        'yard',
        'year',
      ],
      _ => vm.throwError('RangeError', 'Invalid key : $key'),
    };
    return vm.newArray([...values]..sort());
  }, arity: 1);
  intl.nonEnumerable = {
    ...?intl.nonEnumerable,
    'getCanonicalLocales',
    'supportedValuesOf',
  };
}
