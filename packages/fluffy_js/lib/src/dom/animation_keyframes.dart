import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/dom/computed_text.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';

/// One keyframe of a CSS animation as `getKeyframes()` reports it: where it
/// stands, how it eases, and the value of each property it sets, written as
/// a computed value.
typedef ReadKeyframe = ({
  double offset,
  String easing,
  String composite,
  List<(String, String)> values,
});

/// The keyframes of a CSS animation as Chrome reports them: the frames of
/// the `@keyframes` rule at each offset, and for every property the frames
/// at offset 0 and 1 it lacks, filled from the element's own value.
final class KeyframeReader {
  KeyframeReader(this.ctx);

  final DomContext ctx;

  /// The frames of [name] on [node], in offset order; `null` when no rule
  /// of that name exists. [animationEasing] is the animation's own timing
  /// function.
  List<ReadKeyframe>? read(int node, String name, String animationEasing) {
    final styles = ctx.styles;
    if (styles == null) return null;
    final rule = styles.keyframes[name];
    if (rule == null) return null;
    final atoms = ctx.arena.atoms;
    final base = switch (styles.baseStyleId[node]) {
      final id? => styles.pool[id],
      null => styles.styleOf(node),
    };
    final parentNode = ctx.arena.flatParent(node);
    final parent = switch (parentNode > 0 && ctx.arena.isElement(parentNode)) {
      true => styles.styleOf(parentNode),
      false => base,
    };
    final defaultEasing = _easing(animationEasing);
    // Frames at one offset are one frame, a later declaration replacing an
    // earlier one of its property.
    final groups = <double, Map<int, CssValue>>{};
    final easings = <double, String>{};
    for (final frame in rule) {
      final values = groups.putIfAbsent(frame.offset, () => {});
      for (final declaration in frame.declarations) {
        final value = declaration.value;
        if (declaration.kind != DeclarationKind.longhand || value == null) {
          continue;
        }
        if (declaration.prop == Prop.animationTimingFunction) {
          if (value.kind == ValueKind.atom) {
            easings[frame.offset] = _easing(
              atoms.resolve(value.number.toInt()),
            );
          }
          continue;
        }
        if (!_isKeyframeProperty(declaration.prop)) continue;
        values[declaration.prop] = value;
      }
    }
    final offsets = groups.keys.toList()..sort();
    final props = {
      for (final values in groups.values) ...values.keys,
    };
    // An edge with no frame gets one of its own once any property needs it.
    final edges = [
      if (props.isNotEmpty)
        for (final edge in const [0.0, 1.0])
          if (!groups.containsKey(edge)) edge,
    ];
    final frames = <ReadKeyframe>[];
    final allOffsets = {...offsets, ...edges}.toList()..sort();
    for (final offset in allOffsets) {
      final explicit = groups[offset];
      final isEdge = offset == 0 || offset == 1;
      // Longhands the engine keeps for itself, such as a corner's vertical
      // radius, are read with the property they belong to.
      final wanted =
          <int>{...?explicit?.keys, if (isEdge) ...props}
              .where((prop) => !PropertyTable.infos[prop].name.startsWith('-'))
              .toList()
            ..sort(_byName);
      final style = styles.styleWith(base, parent, [
        for (final entry in (explicit ?? const <int, CssValue>{}).entries)
          Declaration.longhand(entry.key, entry.value),
      ]);
      final values = <(String, String)>[];
      for (final prop in wanted) {
        final source = switch (explicit?.containsKey(prop)) {
          true => style,
          _ => base,
        };
        values.add((
          _camel(PropertyTable.infos[prop].name),
          _text(source, parent, prop),
        ));
      }
      frames.add((
        offset: offset,
        easing: easings[offset] ?? defaultEasing,
        composite: switch (explicit) {
          null => 'replace',
          _ => 'auto',
        },
        values: values,
      ));
    }
    return frames;
  }

  /// Properties by name. Chrome lists a keyframe's properties in the order
  /// of a hash set, which no sort of the names reproduces; the values are
  /// what script reads.
  int _byName(int a, int b) => PropertyTable.infos[a].name.compareTo(
    PropertyTable.infos[b].name,
  );

  bool _isKeyframeProperty(int prop) {
    final name = PropertyTable.infos[prop].name;
    if (name.startsWith('animation-') || name.startsWith('transition-')) {
      return false;
    }
    return name != 'direction' && name != 'unicode-bidi';
  }

  String _text(ComputedStyle style, ComputedStyle parent, int prop) {
    final atoms = ctx.arena.atoms;
    final name = PropertyTable.infos[prop].name;
    // A transform is written as it was, not as the matrix it comes to.
    if (prop == Prop.transform && style.kindOf(prop) == ValueKind.atom) {
      return atoms.resolve(style.numberOf(prop).toInt());
    }
    return ComputedText(
      atoms: atoms,
      style: style,
      parent: parent,
      baseUrl: Uri.tryParse(ctx.baseUrl),
    ).longhand(prop, name);
  }

  static String _easing(String text) =>
      text.trim().replaceAll(RegExp(r'\s*,\s*'), ', ');

  static String _camel(String name) {
    if (name == 'float') return 'cssFloat';
    final text = name.replaceAllMapped(
      RegExp('-([a-z])'),
      (match) => (match.group(1) ?? '').toUpperCase(),
    );
    if (text.startsWith('Webkit')) return 'webkit${text.substring(6)}';
    return text;
  }
}
