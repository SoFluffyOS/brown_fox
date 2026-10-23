import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/animation/easing.dart';
import 'package:fluffy_render/src/animation/interpolate.dart';
import 'package:fluffy_render/src/document/fluffy_document.dart';

final class _Change {
  const _Change(this.node, this.oldId, this.newId, this.isFirst);

  final int node;
  final int oldId;
  final int newId;
  final bool isFirst;
}

/// One running transition or keyframe animation on a node.
final class _Item {
  _Item.transition({
    required this.prop,
    required CssValue from,
    required CssValue to,
    required this.start,
    required this.duration,
    required this.delay,
    required this.easing,
  }) : key = 'transition:$prop',
       isTransition = true,
       tracks = {
         prop: [(0.0, from), (1.0, to)],
       },
       count = 1,
       direction = 'normal',
       fill = 'none';

  _Item.animation({
    required this.key,
    required this.tracks,
    required this.start,
    required this.duration,
    required this.delay,
    required this.easing,
    required this.count,
    required this.direction,
    required this.fill,
  }) : isTransition = false,
       prop = -1;

  final String key;
  final bool isTransition;
  final int prop;

  /// Per property: the values at offsets 0..1, in order.
  final Map<int, List<(double, CssValue)>> tracks;
  double start;
  final double duration;
  final double delay;
  final double Function(double) easing;
  final double count;
  final String direction;
  final String fill;
  bool paused = false;
  double _pausedAt = 0;

  /// A signature of the settings, to tell a changed animation from the same
  /// one seen again.
  String signature = '';

  void setPaused(bool value, double now) {
    if (value == paused) return;
    switch (value) {
      case true:
        _pausedAt = now;
      case false:
        start += now - _pausedAt;
    }
    paused = value;
  }
}

/// CSS transitions and keyframe animations. They run as overrides the style
/// engine applies after every other declaration, so layout, paint and
/// scripts all see the animated value like any other style.
final class AnimationEngine {
  AnimationEngine(this.document) {
    document.styles.onStyleChanged = _record;
  }

  final FluffyDocument document;

  StyleEngine get _styles => document.styles;
  AtomTable get _atoms => document.arena.atoms;

  double _now = 0;
  final List<_Change> _changes = [];
  final Map<int, List<_Item>> _items = {};
  final Map<int, Map<int, CssValue>> _applied = {};
  final Map<int, int> _baseOf = {};

  /// Called after a pass started something, so a host that stopped ticking
  /// can start again.
  void Function()? onActive;

  /// Whether anything is running, so the host should keep ticking.
  bool get active => _items.isNotEmpty;

  void dispose() {
    _styles.onStyleChanged = null;
    _styles.animationOverrides.clear();
    _items.clear();
    _applied.clear();
    _baseOf.clear();
  }

  // ───────────── noticing style changes ─────────────

  void _record(int node, int oldId, int newId, bool isFirst) {
    final newBase = _styles.baseStyleId[node] ?? newId;
    final oldBase = _baseOf[node] ?? oldId;
    switch (_styles.baseStyleId.containsKey(node)) {
      case true:
        _baseOf[node] = newBase;
      case false:
        _baseOf.remove(node);
    }
    if (!isFirst && newBase == oldBase) return;
    final next = _styles.pool[newBase];
    final old = _styles.pool[oldBase];
    final interesting =
        next.rawAtom(Prop.animationName) >= 0 ||
        old.rawAtom(Prop.animationName) >= 0 ||
        next.rawAtom(Prop.transitionProperty) >= 0 ||
        _items.containsKey(node);
    if (!interesting) return;
    _changes.add(_Change(node, oldBase, newBase, isFirst));
  }

  /// Starts what the last style pass asked for. Returns whether nodes were
  /// marked for another pass.
  bool afterStyle() {
    if (_changes.isEmpty) return false;
    final changes = List<_Change>.of(_changes);
    _changes.clear();
    var marked = false;
    for (final change in changes) {
      if (!document.arena.isElement(change.node)) continue;
      final next = _styles.pool[change.newId];
      final old = _styles.pool[change.oldId];
      _syncAnimations(change.node, next);
      if (!change.isFirst) _startTransitions(change.node, old, next);
      if (_apply(change.node)) marked = true;
    }
    if (active) onActive?.call();
    return marked;
  }

  List<String> _list(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return const [];
    return _atoms
        .resolve(atom)
        .split(',')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  double _seconds(String text) {
    final lower = text.trim().toLowerCase();
    if (lower.endsWith('ms')) {
      return (double.tryParse(lower.substring(0, lower.length - 2)) ?? 0);
    }
    if (lower.endsWith('s')) {
      return (double.tryParse(lower.substring(0, lower.length - 1)) ?? 0) *
          1000;
    }
    return 0;
  }

  String _at(List<String> list, int index, String fallback) =>
      switch (list.isEmpty) {
        true => fallback,
        false => list[index % list.length],
      };

  // ───────────── keyframe animations ─────────────

  void _syncAnimations(int node, ComputedStyle next) {
    final names = _list(next, Prop.animationName);
    final durations = _list(next, Prop.animationDuration);
    final timings = _list(next, Prop.animationTimingFunction);
    final delays = _list(next, Prop.animationDelay);
    final counts = _list(next, Prop.animationIterationCount);
    final directions = _list(next, Prop.animationDirection);
    final fills = _list(next, Prop.animationFillMode);
    final states = _list(next, Prop.animationPlayState);
    final items = _items.putIfAbsent(node, () => []);
    final wanted = <String>{};
    for (var index = 0; index < names.length; index++) {
      final name = names[index];
      if (name == 'none') continue;
      final frames = _styles.keyframes[name];
      if (frames == null) continue;
      final key = 'animation:$name:$index';
      wanted.add(key);
      final duration = _seconds(_at(durations, index, '0s'));
      final delay = _seconds(_at(delays, index, '0s'));
      final countText = _at(counts, index, '1');
      final signature = [
        name,
        duration,
        _at(timings, index, 'ease'),
        delay,
        countText,
        _at(directions, index, 'normal'),
        _at(fills, index, 'none'),
      ].join('|');
      final paused = _at(states, index, 'running') == 'paused';
      final existing = items.where((item) => item.key == key).firstOrNull;
      if (existing != null && existing.signature == signature) {
        existing.setPaused(paused, _now);
        continue;
      }
      items.removeWhere((item) => item.key == key);
      if (duration <= 0 && delay <= 0 && _at(fills, index, 'none') == 'none') {
        continue;
      }
      final tracks = _tracks(frames, next);
      if (tracks.isEmpty) continue;
      final created = _Item.animation(
        key: key,
        tracks: tracks,
        start: _now,
        duration: math.max(duration, 0.001),
        delay: delay,
        easing: Easing.parse(_at(timings, index, 'ease')),
        count: switch (countText) {
          'infinite' => double.infinity,
          _ => double.tryParse(countText) ?? 1,
        },
        direction: _at(directions, index, 'normal'),
        fill: _at(fills, index, 'none'),
      )..signature = signature;
      created.setPaused(paused, _now);
      items.add(created);
    }
    items.removeWhere(
      (item) => !item.isTransition && !wanted.contains(item.key),
    );
    if (items.isEmpty) {
      _items.remove(node);
      _clear(node);
    }
  }

  Map<int, List<(double, CssValue)>> _tracks(
    List<Keyframe> frames,
    ComputedStyle base,
  ) {
    final tracks = <int, List<(double, CssValue)>>{};
    for (final frame in frames) {
      for (final declaration in frame.declarations) {
        if (declaration.kind != DeclarationKind.longhand) continue;
        final value = declaration.value;
        if (value == null) continue;
        tracks.putIfAbsent(declaration.prop, () => []).add((
          frame.offset,
          value,
        ));
      }
    }
    final result = <int, List<(double, CssValue)>>{};
    for (final entry in tracks.entries) {
      final points = [...entry.value]..sort((a, b) => a.$1.compareTo(b.$1));
      final fallback = Interpolate.of(base, entry.key);
      if (points.first.$1 > 0) {
        final value = fallback ?? points.first.$2;
        points.insert(0, (0.0, value));
      }
      if (points.last.$1 < 1) {
        final value = fallback ?? points.last.$2;
        points.add((1.0, value));
      }
      result[entry.key] = points;
    }
    return result;
  }

  // ───────────── transitions ─────────────

  void _startTransitions(int node, ComputedStyle old, ComputedStyle next) {
    final properties = _list(next, Prop.transitionProperty);
    if (properties.isEmpty) return;
    final durations = _list(next, Prop.transitionDuration);
    final delays = _list(next, Prop.transitionDelay);
    final timings = _list(next, Prop.transitionTimingFunction);
    final items = _items.putIfAbsent(node, () => []);
    for (var index = 0; index < properties.length; index++) {
      final name = properties[index].toLowerCase();
      if (name == 'none') continue;
      final duration = _seconds(_at(durations, index, '0s'));
      final delay = _seconds(_at(delays, index, '0s'));
      if (duration <= 0 && delay <= 0) continue;
      final easing = Easing.parse(_at(timings, index, 'ease'));
      final targets = switch (name == 'all') {
        true => Interpolate.animatable,
        false => switch (PropertyTable.idOf(name)) {
          final id when id >= 0 => [id],
          _ => const <int>[],
        },
      };
      for (final prop in targets) {
        final to = Interpolate.of(next, prop);
        var from = _applied[node]?[prop] ?? Interpolate.of(old, prop);
        if (to == null || from == null) continue;
        final running = items
            .where((item) => item.isTransition && item.prop == prop)
            .firstOrNull;
        if (running != null) {
          // Reversing a transition in flight starts where it is now.
          from = _applied[node]?[prop] ?? from;
          if (Interpolate.same(from, to)) {
            items.remove(running);
            continue;
          }
        }
        if (Interpolate.same(from, to)) continue;
        items.removeWhere((item) => item.isTransition && item.prop == prop);
        items.add(
          _Item.transition(
            prop: prop,
            from: from,
            to: to,
            start: _now,
            duration: math.max(duration, 0.001),
            delay: delay,
            easing: easing,
          ),
        );
      }
    }
    if (items.isEmpty) _items.remove(node);
  }

  // ───────────── running ─────────────

  /// Advances every item to [nowMs]. Returns whether anything is still
  /// running.
  bool tick(double nowMs) {
    _now = nowMs;
    for (final node in _items.keys.toList()) {
      _apply(node);
    }
    return active;
  }

  /// Works out the animated values of [node] and hands them to the style
  /// engine; returns whether it marked the node for restyling.
  bool _apply(int node) {
    final items = _items[node];
    if (items == null) {
      return _clear(node);
    }
    final values = <int, CssValue>{};
    final survivors = <_Item>[];
    for (final item in items) {
      final keep = _evaluate(item, values);
      if (keep) survivors.add(item);
    }
    switch (survivors.isEmpty) {
      case true:
        _items.remove(node);
      case false:
        _items[node] = survivors;
    }
    if (values.isEmpty) return _clear(node);
    final previous = _applied[node];
    if (previous != null && _sameValues(previous, values)) return false;
    _applied[node] = values;
    _styles.animationOverrides[node] = DeclarationBlock([
      for (final entry in values.entries)
        Declaration.longhand(entry.key, entry.value),
    ]);
    document.arena.markDirty(node, DirtyFlags.style);
    return true;
  }

  bool _sameValues(Map<int, CssValue> a, Map<int, CssValue> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null || !Interpolate.same(entry.value, other)) return false;
    }
    return true;
  }

  bool _clear(int node) {
    if (_styles.animationOverrides.remove(node) == null) return false;
    _applied.remove(node);
    document.arena.markDirty(node, DirtyFlags.style);
    return true;
  }

  /// Adds [item]'s current values to [out]; false once it is finished and
  /// leaves no effect behind.
  bool _evaluate(_Item item, Map<int, CssValue> out) {
    final time = switch (item.paused) {
      true => item._pausedAt,
      false => _now,
    };
    final elapsed = time - item.start - item.delay;
    if (elapsed < 0) {
      final holdsFirst =
          item.isTransition || item.fill == 'backwards' || item.fill == 'both';
      if (holdsFirst) _sample(item, 0, out);
      return true;
    }
    final total = item.duration * item.count;
    if (elapsed >= total && total.isFinite) {
      if (item.isTransition) return false;
      final holdsLast = item.fill == 'forwards' || item.fill == 'both';
      if (!holdsLast) return false;
      final lastIteration = math.max(0, item.count.ceil() - 1);
      final fraction = item.count - item.count.floor();
      final endProgress = switch (fraction == 0) {
        true => 1.0,
        false => fraction,
      };
      _sample(item, _directed(item, lastIteration, endProgress), out);
      return true;
    }
    final iteration = (elapsed / item.duration).floor();
    final local = (elapsed - iteration * item.duration) / item.duration;
    _sample(item, _directed(item, iteration, local), out);
    return true;
  }

  double _directed(_Item item, int iteration, double progress) {
    final reversed = switch (item.direction) {
      'reverse' => true,
      'alternate' => iteration.isOdd,
      'alternate-reverse' => iteration.isEven,
      _ => false,
    };
    return switch (reversed) {
      true => 1 - progress,
      false => progress,
    };
  }

  void _sample(_Item item, double progress, Map<int, CssValue> out) {
    for (final entry in item.tracks.entries) {
      final points = entry.value;
      var index = 0;
      while (index < points.length - 2 && progress > points[index + 1].$1) {
        index++;
      }
      final (startOffset, from) = points[index];
      final (endOffset, to) = points[math.min(index + 1, points.length - 1)];
      final span = endOffset - startOffset;
      final local = switch (span <= 0) {
        true => 1.0,
        false => ((progress - startOffset) / span).clamp(0.0, 1.0),
      };
      out[entry.key] = Interpolate.lerp(
        entry.key,
        from,
        to,
        item.easing(local),
        _atoms,
      );
    }
  }
}
