import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/src/parsing/container_query.dart';
import 'package:fluffy_css/src/parsing/font_display.dart';
import 'package:fluffy_css/src/parsing/media.dart';
import 'package:fluffy_css/src/selectors/selectors.dart';
import 'package:fluffy_css/src/values/values.dart';

/// How a [Declaration] holds its value.
enum DeclarationKind {
  /// A property with its value already parsed.
  longhand,

  /// A value that uses `var()`, parsed per element once it resolves.
  deferred,

  /// A `--name` custom property.
  custom,
}

/// One `property: value` of a rule or of a `style` attribute.
final class Declaration {
  const Declaration.longhand(
    this.prop,
    CssValue this.value, {
    this.important = false,
    this.logical = false,
  }) : kind = DeclarationKind.longhand,
       name = '',
       raw = '';

  const Declaration.deferred(
    this.name,
    this.raw, {
    this.important = false,
    this.logical = false,
  }) : kind = DeclarationKind.deferred,
       prop = -1,
       value = null;

  const Declaration.custom(this.name, this.raw, {this.important = false})
    : kind = DeclarationKind.custom,
      prop = -1,
      value = null,
      logical = false;

  /// Whether the property was written flow-relative, as `margin-inline-start`
  /// is: [prop], or what a deferred value expands to, is what it stands for
  /// in horizontal lines from the left, and the cascade turns it to the
  /// side the element's writing mode and direction make it.
  final bool logical;

  /// How the value is held.
  final DeclarationKind kind;

  /// The property atom of a longhand, or `-1`.
  final int prop;

  /// The parsed value of a longhand, or null.
  final CssValue? value;

  /// Property name, or the `--custom` name.
  final String name;

  /// The value as written, for a deferred or custom property.
  final String raw;

  /// Whether the declaration was written `!important`.
  final bool important;
}

/// The declarations of one rule, in source order.
final class DeclarationBlock {
  DeclarationBlock(this.declarations)
    : id = _nextId++,
      hasCustom = declarations.any(
        (declaration) => declaration.kind == DeclarationKind.custom,
      ),
      setsCounters = declarations.any(
        (declaration) =>
            declaration.prop == Prop.counterReset ||
            declaration.prop == Prop.counterIncrement ||
            declaration.prop == Prop.counterSet ||
            (declaration.kind == DeclarationKind.deferred &&
                declaration.name.startsWith('counter-')),
      ),
      setsContent = declarations.any(
        (declaration) =>
            declaration.prop == Prop.content ||
            (declaration.kind == DeclarationKind.deferred &&
                declaration.name == 'content'),
      );

  static var _nextId = 0;

  /// Takes [count] ids for blocks another isolate makes, such as a sheet
  /// parsed off this one, and returns the first, so no block made here
  /// gets one of them.
  static int reserveIds(int count) {
    final first = _nextId;
    _nextId += count;
    return first;
  }

  /// Numbers the blocks made from now on from [first], on an isolate that
  /// makes them for another with ids that isolate reserved.
  static void startIdsAt(int first) => _nextId = first;

  /// Unique per block, so a set of matched blocks has a cheap identity.
  final int id;

  /// The declarations, in source order.
  final List<Declaration> declarations;

  /// Whether the block defines `--custom` properties, which scope to its
  /// element's subtree.
  final bool hasCustom;

  /// Whether the block sets `content`, which a generated box needs.
  final bool setsContent;

  /// Whether the block resets, sets or increments a counter.
  final bool setsCounters;
}

/// The `@scope (root) to (limit)` a rule sits in. A rule applies to an
/// element below a scoping root, `:scope` means that root, and nothing at or
/// below a limit that lies under the root is reached.
final class ScopeRule {
  const ScopeRule({required this.roots, required this.limits});

  /// What a scoping root must match.
  final List<ComplexSelector> roots;

  /// Selectors written relative to the root, such as `:scope .b`.
  final List<ComplexSelector> limits;
}

/// One selector bound to its block. A comma list makes one rule per selector.
final class StyleRule {
  const StyleRule({
    required this.selector,
    required this.block,
    required this.order,
    required this.media,
    this.layer = 0,
    this.scope,
    this.container = const [],
  });

  /// The `@container` queries that must all hold for the rule's element,
  /// outermost first, or empty.
  final List<ContainerQuery> container;

  /// The `@scope` the rule is in, with its selector already written relative
  /// to the scoping root.
  final ScopeRule? scope;

  /// The cascade layer, in the order layers first appeared; `0` for a rule
  /// outside any layer, which beats every layered rule.
  final int layer;

  /// The selector of the rule.
  final ComplexSelector selector;

  /// The declarations of the rule.
  final DeclarationBlock block;

  /// Position in the sheet, the final tie-break of the cascade.
  final int order;

  /// Conditions that must all hold, or empty.
  final List<MediaCondition> media;
}

/// One stop of an `@keyframes` rule: how far along it is, from 0 to 1, and
/// the declarations it sets.
final class Keyframe {
  const Keyframe(this.offset, this.declarations);

  /// The position in the animation, from 0 to 1.
  final double offset;

  /// The declarations applied at [offset].
  final List<Declaration> declarations;
}

/// One `src` entry of an `@font-face`: where the font is and what format it
/// says it is in.
final class FontSource {
  const FontSource(this.url, this.format);

  /// The address of the font file.
  final String url;

  /// The lower-case `format()` hint, or an empty string.
  final String format;

  static final RegExp _entry = RegExp(
    r'''url\(\s*["']?([^"')]+)["']?\s*\)(?:\s*format\(\s*["']?([^"')]+)["']?\s*\))?''',
    caseSensitive: false,
  );

  /// The `url()` entries of a `src` descriptor, in order.
  static List<FontSource> parseList(String value) => [
    for (final match in _entry.allMatches(value))
      FontSource(
        (match.group(1) ?? '').trim(),
        (match.group(2) ?? '').trim().toLowerCase(),
      ),
  ];
}

/// An `@font-face` rule: a family name a page defines from font files.
final class FontFaceRule {
  const FontFaceRule({
    required this.family,
    required this.sources,
    this.weight = 400,
    double? weightMax,
    this.italic = false,
    this.unicodeRange = '',
    this.display = FontDisplay.auto,
    this.sizeAdjust = 1,
  }) : _weightMax = weightMax;

  /// The family name the rule defines.
  final String family;

  /// The files the font can be loaded from, in order of preference.
  final List<FontSource> sources;

  /// The weight of the face, the lightest of a range such as `200 700`.
  final double weight;

  /// The heaviest weight of the face: [weight] unless it names a range.
  double get weightMax => _weightMax ?? weight;
  final double? _weightMax;

  /// Whether the face is italic.
  final bool italic;

  /// What tells one rule from the page's others.
  String get key =>
      '${family.toLowerCase()}|$italic|$weight|$unicodeRange|'
      '${sources.first.url}';

  /// The raw `unicode-range` descriptor, empty when the face covers everything.
  final String unicodeRange;

  /// The `font-display` descriptor.
  final FontDisplay display;

  /// The `size-adjust` descriptor as a factor: the face's glyphs and
  /// metrics are scaled by it, 1 when it is not given.
  final double sizeAdjust;

  /// Whether the face holds the basic Latin letters, so it can stand as the
  /// main face of a family that is split into subsets.
  bool get coversBasicLatin {
    final text = unicodeRange.trim();
    if (text.isEmpty) return true;
    const probe = 0x61;
    for (final part in text.split(',')) {
      final range = part.trim().toLowerCase();
      if (!range.startsWith('u+')) continue;
      final body = range.substring(2);
      if (body.contains('?')) {
        final low = int.tryParse(body.replaceAll('?', '0'), radix: 16);
        final high = int.tryParse(body.replaceAll('?', 'f'), radix: 16);
        if (low != null && high != null && probe >= low && probe <= high) {
          return true;
        }
        continue;
      }
      final dash = body.indexOf('-');
      if (dash < 0) {
        if (int.tryParse(body, radix: 16) == probe) return true;
        continue;
      }
      final low = int.tryParse(body.substring(0, dash), radix: 16);
      final high = int.tryParse(body.substring(dash + 1), radix: 16);
      if (low != null && high != null && probe >= low && probe <= high) {
        return true;
      }
    }
    return false;
  }
}

/// An `@property` rule: a registered custom property with its initial value.
final class PropertyRule {
  const PropertyRule({
    required this.name,
    required this.initialValue,
    required this.inherits,
    this.syntax = '*',
  });

  /// The name with its leading dashes, as `--gap`.
  final String name;

  /// The initial value, as written.
  final String initialValue;

  /// Whether elements inherit the property.
  final bool inherits;

  /// The value grammar, unquoted: `*` or a syntax such as `<length>`.
  final String syntax;
}

/// A parsed stylesheet.
final class StyleSheet {
  const StyleSheet({
    required this.rules,
    required this.imports,
    this.importMedia = const [],
    required this.hasSiblingCombinators,
    this.hasRelational = false,
    this.contexts = const [],
    this.hasBases = const [],
    this.siblingBases = const [],
    this.relationalLooksAtSiblings = false,
    this.stateMask = 0,
    this.fontFaces = const [],
    this.propertyRules = const [],
    this.keyframes = const {},
    this.positionTry = const {},
    this.fontFeatureValues = const {},
    this.stopped,
  });

  /// What cut the sheet short, when a budget did: its rules past that point
  /// were not read.
  final BudgetExceeded? stopped;

  /// The `@keyframes` rules by name; a later rule replaces an earlier one.
  final Map<String, List<Keyframe>> keyframes;

  /// The `@position-try` rules by name: the insets, sizes, margins and
  /// position area a positioned box tries when it overflows. A later rule
  /// replaces an earlier one.
  final Map<String, List<Declaration>> positionTry;

  /// What the `@font-feature-values` rules name, by lowercase family: the
  /// feature numbers of each name, under `type:name` (such as
  /// `styleset:disambiguation`).
  final Map<String, Map<String, List<int>>> fontFeatureValues;

  /// The `@font-face` rules, in source order.
  final List<FontFaceRule> fontFaces;

  /// The `@property` rules that give a custom property an initial value.
  final List<PropertyRule> propertyRules;

  /// The style rules, in source order.
  final List<StyleRule> rules;

  /// Interaction states the rules read: 1 hover, 2 active, 4 focus.
  final int stateMask;

  /// `@import` URLs, for a host that resolves linked sheets.
  final List<String> imports;

  /// The media query that follows each of [imports], or an empty string.
  final List<String> importMedia;

  /// Whether any selector looks at siblings, so restyles must reach them.
  final bool hasSiblingCombinators;

  /// Whether any selector uses `:has()`, which depends on descendants and
  /// following siblings, so a restyle must look at the whole document.
  final bool hasRelational;

  /// Selector prefixes whose answer for an element decides the style of
  /// elements below it, such as `.card:has(.on)` in `.card:has(.on) a`.
  final List<ComplexSelector> contexts;

  /// Bases of the compounds that read `:has()`, and of those that read
  /// siblings, to tell which elements a nearby change can concern.
  final List<CompoundSelector> hasBases;
  final List<CompoundSelector> siblingBases;

  /// Whether `:has()` arguments read following siblings.
  final bool relationalLooksAtSiblings;
}
