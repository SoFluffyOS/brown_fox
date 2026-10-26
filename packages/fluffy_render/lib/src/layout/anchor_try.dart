import 'package:fluffy_css/fluffy_css.dart';

/// A way `position-try-fallbacks` makes a new position out of a box's own:
/// mirrored across the anchor in the block axis, the inline axis, or across
/// the diagonal from its start corner.
enum TryTactic { flipBlock, flipInline, flipStart }

/// One position an anchored box tries: the declarations of an
/// `@position-try` rule, its tactics in order, or another position area.
final class TryOption {
  const TryOption({
    this.declarations = const {},
    this.tactics = const [],
    this.area,
  });

  /// The box's own position.
  static const TryOption own = TryOption();

  final Map<int, CssValue> declarations;
  final List<TryTactic> tactics;
  final String? area;

  /// The options of a `position-try-fallbacks` value [text], against the
  /// `@position-try` [rules]; options naming a rule that does not exist are
  /// left out. [resolve] gives what a declaration holding `var()` sets for
  /// the box.
  static List<TryOption> parseAll(
    String text,
    Map<String, List<Declaration>> rules,
    List<LonghandValue>? Function(Declaration declaration) resolve,
  ) {
    final options = <TryOption>[];
    for (final part in _splitTopLevel(text)) {
      final words = part.trim().split(RegExp(r'\s+'));
      if (words.isEmpty || words.first.isEmpty) continue;
      Map<int, CssValue>? declarations;
      final tactics = <TryTactic>[];
      var known = true;
      var area = false;
      for (final word in words) {
        if (word.startsWith('--')) {
          final rule = rules[word];
          if (rule == null) {
            known = false;
            continue;
          }
          declarations = {
            for (final declaration in rule)
              for (final (:prop, :value) in switch (declaration.kind) {
                DeclarationKind.deferred =>
                  resolve(declaration) ?? const <LonghandValue>[],
                _ => <LonghandValue>[
                  if (declaration.value case final value?)
                    (prop: declaration.prop, value: value),
                ],
              })
                if (_allowed.contains(prop)) prop: value,
          };
          continue;
        }
        switch (word.toLowerCase()) {
          case 'flip-block':
            tactics.add(TryTactic.flipBlock);
          case 'flip-inline':
            tactics.add(TryTactic.flipInline);
          case 'flip-start':
            tactics.add(TryTactic.flipStart);
          default:
            area = true;
        }
      }
      if (!known) continue;
      options.add(
        TryOption(
          declarations: declarations ?? const {},
          tactics: tactics,
          area: switch (area) {
            true => part.trim(),
            false => null,
          },
        ),
      );
    }
    return options;
  }

  static List<String> _splitTopLevel(String text) {
    final parts = <String>[];
    var depth = 0;
    var start = 0;
    for (var index = 0; index < text.length; index++) {
      switch (text[index]) {
        case '(':
          depth++;
        case ')':
          depth--;
        case ',' when depth == 0:
          parts.add(text.substring(start, index));
          start = index + 1;
      }
    }
    parts.add(text.substring(start));
    return parts;
  }

  /// What an `@position-try` rule may set: insets, margins, sizes,
  /// self-alignment, the default anchor and the position area.
  static const Set<int> _allowed = {
    Prop.top,
    Prop.right,
    Prop.bottom,
    Prop.left,
    Prop.marginTop,
    Prop.marginRight,
    Prop.marginBottom,
    Prop.marginLeft,
    Prop.width,
    Prop.height,
    Prop.minWidth,
    Prop.minHeight,
    Prop.maxWidth,
    Prop.maxHeight,
    Prop.justifySelf,
    Prop.alignSelf,
    Prop.positionAnchor,
    Prop.positionArea,
  };
}

/// What a list of tactics does to a box's properties: which property each
/// takes its value from, and for each axis the axis its values end up in
/// and whether they are mirrored on the way.
final class TryTransform {
  TryTransform._(this.from, this._axisOf, this._mirrored);

  /// The transform of the box's own position, which changes nothing.
  static final TryTransform identity = TryTransform.of(const []);

  static final Map<String, TryTransform> _known = {};

  /// The transform of [tactics] applied in order.
  factory TryTransform.of(List<TryTactic> tactics) {
    final key = tactics.map((tactic) => tactic.index).join();
    if (_known[key] case final known?) return known;
    // Sides as 0 top, 1 right, 2 bottom, 3 left.
    final destination = [0, 1, 2, 3];
    var swapsAxes = false;
    // For values first in the vertical (block) and horizontal (inline)
    // axis: the axis they are in now and whether they are mirrored.
    final axisVertical = [true, false];
    final mirrored = [false, false];
    for (final tactic in tactics) {
      for (var side = 0; side < 4; side++) {
        destination[side] = _move(tactic, destination[side]);
      }
      for (var axis = 0; axis < 2; axis++) {
        switch (tactic) {
          case TryTactic.flipBlock when axisVertical[axis]:
            mirrored[axis] = !mirrored[axis];
          case TryTactic.flipInline when !axisVertical[axis]:
            mirrored[axis] = !mirrored[axis];
          case TryTactic.flipStart:
            axisVertical[axis] = !axisVertical[axis];
          default:
        }
      }
      if (tactic == TryTactic.flipStart) swapsAxes = !swapsAxes;
    }
    final from = [for (var prop = 0; prop < Prop.count; prop++) prop];
    const insets = [Prop.top, Prop.right, Prop.bottom, Prop.left];
    const margins = [
      Prop.marginTop,
      Prop.marginRight,
      Prop.marginBottom,
      Prop.marginLeft,
    ];
    for (var side = 0; side < 4; side++) {
      from[insets[destination[side]]] = insets[side];
      from[margins[destination[side]]] = margins[side];
    }
    if (swapsAxes) {
      void swap(int a, int b) {
        from[a] = b;
        from[b] = a;
      }

      swap(Prop.width, Prop.height);
      swap(Prop.minWidth, Prop.minHeight);
      swap(Prop.maxWidth, Prop.maxHeight);
      swap(Prop.justifySelf, Prop.alignSelf);
    }
    return _known[key] = TryTransform._(
      from,
      [axisVertical[0], axisVertical[1]],
      [mirrored[0], mirrored[1]],
    );
  }

  static int _move(TryTactic tactic, int side) => switch (tactic) {
    TryTactic.flipBlock => switch (side) {
      0 => 2,
      2 => 0,
      _ => side,
    },
    TryTactic.flipInline => switch (side) {
      1 => 3,
      3 => 1,
      _ => side,
    },
    TryTactic.flipStart => 3 - side,
  };

  /// Lane `prop` of the transformed style is lane `from[prop]` of the
  /// style the tactics apply to.
  final List<int> from;

  final List<bool> _axisOf;
  final List<bool> _mirrored;

  /// Whether this is the box's own position.
  bool get isIdentity => identical(this, identity);

  /// Whether rows and columns, widths and heights trade places.
  bool get swapsAxes => _axisOf[0] == false;

  /// Whether values written for the vertical axis when [vertical], else the
  /// horizontal one, end up in the vertical axis.
  bool endsVertical({required bool vertical}) =>
      _axisOf[switch (vertical) {
        true => 0,
        false => 1,
      }];

  /// Whether values written for that axis are mirrored: start for end, a
  /// fraction `f` along the anchor for `1 - f`.
  bool mirrors({required bool vertical}) =>
      _mirrored[switch (vertical) {
        true => 0,
        false => 1,
      }];

  /// Whether the vertical axis of the result is mirrored, as rows of a
  /// position area count from the other end.
  bool get mirrorsRows => mirrors(vertical: !swapsAxes);

  /// Whether the horizontal axis of the result is mirrored.
  bool get mirrorsColumns => mirrors(vertical: swapsAxes);
}
