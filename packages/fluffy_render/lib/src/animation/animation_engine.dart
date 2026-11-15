import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/animation/interpolate.dart';
import 'package:fluffy_render/src/animation/position_blend.dart';
import 'package:fluffy_render/src/animation/scroll_timelines.dart';
import 'package:fluffy_render/src/animation/timeline_spec.dart';
import 'package:fluffy_render/src/document/fluffy_document.dart';
import 'package:fluffy_render/src/layout/layout.dart';

final class _Change {
  const _Change(this.node, this.oldId, this.newId, this.isFirst);

  final int node;
  final int oldId;
  final int newId;
  final bool isFirst;
}

/// What script does to a running animation or transition.
enum TimedAction { pause, play, cancel, finish, seek }

/// A transition or animation on the clock as script sees it.
typedef TimedAnimationState = ({
  int id,
  String key,
  bool isTransition,
  String name,
  int index,
  double currentTime,
  String playState,
  double delay,
  double duration,
  double iterations,
  String direction,
  String fill,
  String easing,
});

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
    required this.easingText,
    this.axis = '',
  }) : key = switch (axis) {
         '' => 'transition:$prop',
         _ => 'transition:$prop:$axis',
       },
       name = switch (axis) {
         '' => PropertyTable.infos[prop].name,
         _ => Interpolate.axisName(prop, axis),
       },
       index = 0,
       isTransition = true,
       paintOnly = _isPaintOnly(prop),
       tracks = {
         prop: [(0.0, from), (1.0, to)],
       },
       count = 1,
       direction = 'normal',
       fill = 'none',
       driven = null;

  _Item.animation({
    required this.key,
    required this.name,
    required this.index,
    required this.tracks,
    required this.start,
    required this.duration,
    required this.delay,
    required this.easing,
    required this.easingText,
    required this.count,
    required this.direction,
    required this.fill,
    this.driven,
  }) : isTransition = false,
       paintOnly = tracks.keys.every(_isPaintOnly),
       axis = '',
       prop = -1;

  final String key;
  final bool isTransition;
  final int prop;

  /// The axis (`x` or `y`) of a position that a transition moves, which
  /// Chrome runs apart from the other; empty for any other transition.
  final String axis;

  /// Tells this run of an animation from an earlier one of the same key.
  final int id = ++_ids;
  static var _ids = 0;

  /// The `@keyframes` an animation runs, or the property a transition
  /// moves.
  final String name;

  /// An animation's place in the `animation-name` list.
  final int index;

  /// The timing function as written, for script.
  final String easingText;

  /// Whether every property it animates is one only painting shows.
  final bool paintOnly;

  static bool _isPaintOnly(int prop) =>
      prop == Prop.transform || prop == Prop.opacity;

  /// Per property: the values at offsets 0..1, in order.
  final Map<int, List<(double, CssValue)>> tracks;
  double start;
  final double duration;
  final double delay;
  final double Function(double) easing;
  final double count;
  final String direction;
  final String fill;

  /// What drives an animation that follows a scroll or view timeline
  /// rather than the clock; `null` for one on the clock.
  final ScrollDriven? driven;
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

/// The timeline a scroll-driven animation follows and the part of it the
/// animation runs over.
final class ScrollDriven {
  ScrollDriven(
    this.node,
    this.name,
    this.index,
    this.spec,
    this.start,
    this.end,
  );

  /// The element the animation runs on.
  final int node;

  /// The `@keyframes` it runs.
  final String name;

  /// Its place in the element's `animation-name` list.
  final int index;
  final TimelineSpec spec;
  final RangeEdge start;
  final RangeEdge end;

  /// The timeline [spec] names, found again when styles changed.
  ResolvedTimeline? resolved;
  var resolvedAt = -1;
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
  AnimatedPaint get _paint => document.layout.animated;

  /// Nodes whose animated paint moved since their computed style was last
  /// written.
  final Set<int> _uncommitted = {};

  /// Transform lists by the atom of their text, read once.
  final Map<int, TransformList?> _lists = {};
  var _repaint = false;

  double _now = 0;
  final List<_Change> _changes = [];
  final Map<int, List<_Item>> _items = {};
  final Map<int, Map<int, CssValue>> _applied = {};
  final Map<int, int> _baseOf = {};

  /// The animations script cancelled, by node and key, with the settings
  /// they ran by: they stay cancelled until their settings change.
  final Map<int, Map<String, String>> _cancelled = {};

  /// The keyframe animations that ran to their end, by node and key, with
  /// the settings they ran by: another style change of the element does not
  /// start them again, as a browser restarts one only for a new name.
  final Map<int, Map<String, String>> _finished = {};

  /// How the animations that are gone ended, by run: `finished` when they
  /// ran to their end, `idle` when script cancelled them or their style
  /// stopped asking for them. Only the latest are kept.
  final Map<int, String> _ended = {};

  void _end(_Item item, String how) {
    if (_ended.length > 512) _ended.remove(_ended.keys.first);
    _ended[item.id] = how;
  }

  /// How the run [id] of an animation ended, or `null` while it runs or
  /// when it is not remembered.
  String? endedAs(int id) => _ended[id];

  /// Called after a pass started something, so a host that stopped ticking
  /// can start again.
  void Function()? onActive;

  /// Whether a frame, or a read that script forced, styled the page. Until
  /// then no element has a style it showed to start a transition from, so
  /// a style change before it takes effect at once, as in a browser, which
  /// computes no style before its first frame unless script asks.
  bool styledAFrame = false;

  /// Nodes whose animations all hold their last keyframe and have written
  /// it into the style, so a tick has nothing to move.
  final Set<int> _settled = {};

  /// Whether no element has an animation or a transition, ended or
  /// running, that this engine keeps anything of.
  bool get isEmpty =>
      _items.isEmpty &&
      _applied.isEmpty &&
      _baseOf.isEmpty &&
      _cancelled.isEmpty &&
      _finished.isEmpty &&
      _ended.isEmpty &&
      _drivenNodes.isEmpty;

  /// Whether anything is running, so the host should keep ticking: an
  /// animation that ended holding its last keyframe asks for no frames.
  bool get active {
    for (final MapEntry(key: node, value: items) in _items.entries) {
      for (final item in items) {
        // A scroll moves an animation on a scroll timeline, not a tick.
        if (item.driven != null) continue;
        if (!_settled.contains(node) || !_holdsEnd(item)) return true;
      }
    }
    return false;
  }

  /// Finds scroll and view timelines and reads their progress.
  late final ScrollTimelines timelines = ScrollTimelines(
    document.arena,
    document.layout,
  );

  /// Nodes with an animation on a scroll or view timeline.
  final Set<int> _drivenNodes = {};

  /// Bumped when a style changed while scroll-driven animations run, so
  /// the timelines they name are found again.
  var _styleEpoch = 0;

  /// Whether any animation follows a scroll or view timeline.
  bool get hasScrollDriven => _drivenNodes.isNotEmpty;

  /// The elements with animations on scroll or view timelines.
  Iterable<int> get scrollDrivenNodes => _drivenNodes;

  void dispose() {
    _styles.onStyleChanged = null;
    _styles.animationOverrides.clear();
    _paint.clear();
    _uncommitted.clear();
    _items.clear();
    _settled.clear();
    _applied.clear();
    _baseOf.clear();
    _cancelled.clear();
    _finished.clear();
    _ended.clear();
    _drivenNodes.clear();
  }

  // ───────────── noticing style changes ─────────────

  void _record(int node, int oldId, int newId, bool isFirst) {
    if (_drivenNodes.isNotEmpty && _movesTimelines(oldId, newId, isFirst)) {
      _styleEpoch++;
    }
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

  /// The properties that decide which timeline an animation names finds.
  static const List<int> _timelineProps = [
    Prop.scrollTimelineName,
    Prop.scrollTimelineAxis,
    Prop.viewTimelineName,
    Prop.viewTimelineAxis,
    Prop.viewTimelineInset,
    Prop.timelineScope,
    Prop.overflowX,
    Prop.overflowY,
    Prop.display,
  ];

  /// Whether a style change from [oldId] to [newId] can change the
  /// timelines animations find: an element added, or one that names a
  /// timeline, scrolls or shows differently.
  bool _movesTimelines(int oldId, int newId, bool isFirst) {
    if (isFirst) return true;
    final next = _styles.pool[newId];
    final old = _styles.pool[oldId];
    for (final prop in _timelineProps) {
      if (next.kindOf(prop) != old.kindOf(prop) ||
          next.numberOf(prop) != old.numberOf(prop)) {
        return true;
      }
    }
    return false;
  }

  /// Moves the animations on scroll and view timelines to where their
  /// scroll containers are scrolled now: those of transform and opacity
  /// only repaint, the rest are handed to the style engine. Returns whether
  /// it marked nodes for restyling.
  bool scrolled() {
    if (_drivenNodes.isEmpty) return false;
    var marked = false;
    for (final node in _drivenNodes.toList()) {
      if (!document.arena.isElement(node)) continue;
      if (_paintsOnly(node) && _paint.of(node) != null) {
        _applyPaint(node);
        continue;
      }
      if (_apply(node)) marked = true;
    }
    return marked;
  }

  /// The animations of [node] that follow scroll or view timelines, in
  /// order: the keyframes each runs, the timeline it follows (`null` while
  /// none is found), the timeline's progress, and where the animation's
  /// range starts and ends, all as shares of the timeline's whole range
  /// (`null` while it is inactive).
  List<
    ({
      String name,
      int index,
      ResolvedTimeline? timeline,
      double? progress,
      double? rangeStart,
      double? rangeEnd,
    })
  >
  scrollDrivenOf(int node) => [
    for (final item in _items[node] ?? const <_Item>[])
      if (item.driven case final driven?) _stateOf(driven),
  ];

  ({
    String name,
    int index,
    ResolvedTimeline? timeline,
    double? progress,
    double? rangeStart,
    double? rangeEnd,
  })
  _stateOf(ScrollDriven driven) {
    final timeline = _resolved(driven);
    final geometry = switch (timeline) {
      final found? => timelines.geometry(found),
      null => null,
    };
    if (timeline == null || geometry == null) {
      return (
        name: driven.name,
        index: driven.index,
        timeline: timeline,
        progress: null,
        rangeStart: null,
        rangeEnd: null,
      );
    }
    final (start, end) = timelines.range(
      timeline,
      geometry,
      driven.start,
      driven.end,
    );
    double? share(double offset) =>
        ScrollTimelines.fraction(timeline, geometry, offset);
    return (
      name: driven.name,
      index: driven.index,
      timeline: timeline,
      progress: share(timelines.offset(timeline)),
      rangeStart: share(start),
      rangeEnd: share(end),
    );
  }

  // ───────────── animations for script ─────────────

  /// The elements with transitions and animations on the clock, in
  /// document order.
  List<int> get timedNodes => [
    for (final MapEntry(key: node, value: items) in _items.entries)
      if (items.any((item) => item.driven == null)) node,
  ]..sort();

  /// The transitions and animations on the clock of [node], transitions
  /// first, each group in the order Chrome keeps them: what each is, how it
  /// is timed and where it stands, in milliseconds.
  List<TimedAnimationState> timedOf(int node) {
    final items = [
      for (final item in _items[node] ?? const <_Item>[])
        if (item.driven == null) item,
    ];
    final transitions = [
      for (final item in items)
        if (item.isTransition) item,
    ]..sort((a, b) => a.name.compareTo(b.name));
    return [
      for (final item in [
        ...transitions,
        for (final item in items)
          if (!item.isTransition) item,
      ])
        _timedState(item),
    ];
  }

  TimedAnimationState _timedState(_Item item) {
    final time = switch (item.paused) {
      true => item._pausedAt,
      false => _now,
    };
    final currentTime = time - item.start;
    final total = item.duration * item.count;
    final finished = total.isFinite && currentTime - item.delay >= total;
    return (
      id: item.id,
      key: item.key,
      isTransition: item.isTransition,
      name: item.name,
      index: item.index,
      currentTime: currentTime,
      playState: switch ((item.paused, finished)) {
        (true, _) => 'paused',
        (_, true) => 'finished',
        _ => 'running',
      },
      delay: item.delay,
      duration: item.duration,
      iterations: item.count,
      direction: item.direction,
      fill: item.fill,
      easing: item.easingText,
    );
  }

  /// What script does to the animation [key] of [node]: pauses, plays,
  /// cancels or finishes it, or moves it to [time] milliseconds.
  void control(int node, String key, TimedAction action, {double time = 0}) {
    final items = _items[node];
    final item = items?.where((entry) => entry.key == key).firstOrNull;
    if (items == null || item == null) return;
    final reference = switch (item.paused) {
      true => item._pausedAt,
      false => _now,
    };
    switch (action) {
      case TimedAction.pause:
        item.setPaused(true, _now);
      case TimedAction.play:
        final elapsed = reference - item.start - item.delay;
        final total = item.duration * item.count;
        if (total.isFinite && elapsed >= total) item.start = reference;
        item.setPaused(false, _now);
      case TimedAction.cancel:
        items.remove(item);
        _end(item, 'idle');
        if (!item.isTransition) {
          _cancelled.putIfAbsent(node, () => {})[key] = item.signature;
        }
      case TimedAction.finish:
        item.setPaused(false, _now);
        item.start = _now - item.delay - item.duration * item.count;
      case TimedAction.seek:
        item.start = reference - time;
    }
    _settled.remove(node);
    _noteDriven(node);
    _apply(node);
    if (active) onActive?.call();
  }

  /// After a layout pass, which may have moved the boxes scroll and view
  /// timelines measure: brings their animations up to date. Returns
  /// whether it marked nodes for restyling.
  bool afterLayout() => scrolled();

  /// Starts what the last style pass asked for. Returns whether nodes were
  /// marked for another pass.
  bool afterStyle() {
    if (_changes.isEmpty) return false;
    final changes = List<_Change>.of(_changes);
    _changes.clear();
    var marked = false;
    for (final change in changes) {
      if (!document.arena.isElement(change.node)) continue;
      // A transition reversed in flight starts from what is shown now.
      if (_uncommitted.contains(change.node) && _apply(change.node)) {
        marked = true;
      }
      final next = _styles.pool[change.newId];
      final old = _styles.pool[change.oldId];
      _syncAnimations(change.node, next);
      final hadStyle = !change.isFirst && styledAFrame;
      if (hadStyle) _startTransitions(change.node, old, next);
      if (_apply(change.node)) marked = true;
    }
    if (active) onActive?.call();
    return marked;
  }

  List<String> _list(ComputedStyle style, int prop) {
    final atom = style.rawAtom(prop);
    if (atom < 0) return const [];
    return _splitList(_atoms.resolve(atom));
  }

  /// The comma separated entries of a list value, whose own commas inside
  /// parentheses (`cubic-bezier(0.1, 0.2, 0.3, 0.4)`) stay in the entry.
  static List<String> _splitList(String text) {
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
    return [
      for (final part in parts)
        if (part.trim().isNotEmpty) part.trim(),
    ];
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

  /// Drops what [node] keeps of its finished animations that its style no
  /// longer names, and all of it while the element is not displayed: an
  /// element shown again runs its animations again, as in Chrome.
  void _forgetFinished(
    int node,
    Set<String> wanted, {
    required bool hidden,
  }) {
    final finished = _finished[node];
    if (finished == null) return;
    if (!hidden) finished.removeWhere((key, _) => !wanted.contains(key));
    if (hidden || finished.isEmpty) _finished.remove(node);
  }

  void _syncAnimations(int node, ComputedStyle next) {
    final names = _list(next, Prop.animationName);
    final durations = _list(next, Prop.animationDuration);
    final timings = _list(next, Prop.animationTimingFunction);
    final delays = _list(next, Prop.animationDelay);
    final counts = _list(next, Prop.animationIterationCount);
    final directions = _list(next, Prop.animationDirection);
    final fills = _list(next, Prop.animationFillMode);
    final states = _list(next, Prop.animationPlayState);
    final timelineTexts = _list(next, Prop.animationTimeline);
    final rangeStarts = _list(next, Prop.animationRangeStart);
    final rangeEnds = _list(next, Prop.animationRangeEnd);
    final items = _items.putIfAbsent(node, () => []);
    final wanted = <String>{};
    for (var index = 0; index < names.length; index++) {
      final name = names[index];
      if (name == 'none') continue;
      final frames = _styles.keyframes[name];
      if (frames == null) continue;
      final key = 'animation:$name:$index';
      final timelineText = _at(timelineTexts, index, 'auto');
      final spec = TimelineSpec.parse(timelineText);
      // An animation on no timeline has no effect.
      if (spec is NoTimeline) continue;
      final rangeStart = _at(rangeStarts, index, 'normal');
      final rangeEnd = _at(rangeEnds, index, 'normal');
      final driven = switch (spec) {
        DocumentTimelineSpec() => null,
        _ => ScrollDriven(
          node,
          name,
          index,
          spec,
          RangeEdge.parse(rangeStart),
          RangeEdge.parse(rangeEnd),
        ),
      };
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
        timelineText,
        rangeStart,
        rangeEnd,
      ].join('|');
      final paused = _at(states, index, 'running') == 'paused';
      if (_cancelled[node]?[key] == signature) continue;
      _cancelled[node]?.remove(key);
      if (_finished[node]?[key] == signature) continue;
      _finished[node]?.remove(key);
      final existing = items.where((item) => item.key == key).firstOrNull;
      if (existing != null && existing.signature == signature) {
        existing.setPaused(paused, _now);
        continue;
      }
      for (final replaced in items.where((item) => item.key == key)) {
        _end(replaced, 'idle');
      }
      items.removeWhere((item) => item.key == key);
      final noTime = duration <= 0 && delay <= 0;
      if (driven == null && noTime && _at(fills, index, 'none') == 'none') {
        continue;
      }
      final tracks = _tracks(node, frames, next);
      if (tracks.isEmpty) continue;
      final created = _Item.animation(
        key: key,
        name: name,
        index: index,
        tracks: tracks,
        start: _now,
        duration: math.max(duration, 0.001),
        delay: delay,
        easing: Easing.parse(_at(timings, index, 'ease')),
        easingText: _at(timings, index, 'ease'),
        count: switch (countText) {
          'infinite' => double.infinity,
          _ => double.tryParse(countText) ?? 1,
        },
        direction: _at(directions, index, 'normal'),
        fill: _at(fills, index, 'none'),
        driven: driven,
      )..signature = signature;
      created.setPaused(paused, _now);
      items.add(created);
    }
    items.removeWhere((item) {
      final dropped = !item.isTransition && !wanted.contains(item.key);
      if (dropped) _end(item, 'idle');
      return dropped;
    });
    _cancelled[node]?.removeWhere((key, _) => !wanted.contains(key));
    _forgetFinished(node, wanted, hidden: next.isDisplayNone);
    _noteDriven(node);
    if (items.isEmpty) {
      _items.remove(node);
      _clear(node);
    }
  }

  void _noteDriven(int node) {
    final items = _items[node];
    final drives = items != null && items.any((item) => item.driven != null);
    switch (drives) {
      case true:
        _drivenNodes.add(node);
      case false:
        _drivenNodes.remove(node);
    }
  }

  Map<int, List<(double, CssValue)>> _tracks(
    int node,
    List<Keyframe> frames,
    ComputedStyle base,
  ) {
    final tracks = <int, List<(double, CssValue)>>{};
    void add(double offset, int prop, CssValue value) =>
        tracks.putIfAbsent(prop, () => []).add((offset, value));
    for (final frame in frames) {
      for (final declaration in frame.declarations) {
        switch (declaration.kind) {
          case DeclarationKind.longhand:
            if (declaration.value case final value?) {
              add(frame.offset, declaration.prop, value);
            }
          case DeclarationKind.deferred:
            for (final (prop, value) in _deferredFrame(node, declaration)) {
              add(frame.offset, prop, value);
            }
          case DeclarationKind.custom:
            break;
        }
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

  /// The longhands a keyframe [declaration] that holds `var()` sets on
  /// [node], with the node's variables put in. One whose variable is
  /// missing is `unset`, as in a rule: its initial value for a property that
  /// is not inherited, which Chrome animates from (csstricks' bytes start
  /// with no margin below them).
  List<(int, CssValue)> _deferredFrame(int node, Declaration declaration) {
    if (_styles.resolveDeferred(node, declaration) case final longhands?) {
      return [
        for (final longhand in longhands) (longhand.prop, longhand.value),
      ];
    }
    final unset = _styles.resolveDeferredAs(declaration, 'initial') ?? const [];
    return [
      for (final longhand in unset)
        if (!PropertyTable.infos[longhand.prop].inherited)
          (longhand.prop, PropertyTable.infos[longhand.prop].initial),
    ];
  }

  // ───────────── transitions ─────────────

  void _startTransitions(int node, ComputedStyle old, ComputedStyle next) {
    final properties = _list(next, Prop.transitionProperty);
    if (properties.isEmpty) return;
    final durations = _list(next, Prop.transitionDuration);
    final delays = _list(next, Prop.transitionDelay);
    final timings = _list(next, Prop.transitionTimingFunction);
    final items = _items.putIfAbsent(node, () => []);
    // A shorthand transitions as its longhands, and where several entries
    // name one property the last decides.
    // A position moves as its two axes, each by an entry of its own, whose
    // keys carry the axis in their low bits: 1 for x and 2 for y.
    final decidedBy = <int, int>{};
    for (var index = 0; index < properties.length; index++) {
      final name = properties[index].toLowerCase();
      if (name == 'none') continue;
      if (Interpolate.axisOf(name) case (final prop, final axis)?) {
        decidedBy[prop * 4 + _axisBit(axis)] = index;
        continue;
      }
      final targets = switch (name == 'all') {
        true => Interpolate.animatable,
        false => switch (PropertyTable.idOf(name)) {
          final id when id >= 0 => [id],
          _ => [
            for (final id in DeclarationParser.longhandsOf(name))
              if (id >= 0) id,
          ],
        },
      };
      for (final prop in targets) {
        if (Interpolate.positions.contains(prop)) {
          decidedBy[prop * 4 + 1] = index;
          decidedBy[prop * 4 + 2] = index;
          continue;
        }
        decidedBy[prop * 4] = index;
      }
    }
    for (final MapEntry(key: place, value: index) in decidedBy.entries) {
      final prop = place ~/ 4;
      final axis = const ['', 'x', 'y'][place % 4];
      final duration = _seconds(_at(durations, index, '0s'));
      final delay = _seconds(_at(delays, index, '0s'));
      if (duration <= 0 && delay <= 0) continue;
      final easing = Easing.parse(_at(timings, index, 'ease'));
      final to = Interpolate.of(next, prop);
      var from = _applied[node]?[prop] ?? Interpolate.of(old, prop);
      if (to == null || from == null) continue;
      bool unchanged(CssValue before) => switch (axis) {
        '' => Interpolate.same(before, to),
        _ => !PositionBlend.differing(
          _positionText(before),
          _positionText(to),
        ).contains(axis),
      };
      bool runs(_Item item) =>
          item.isTransition && item.prop == prop && item.axis == axis;
      final running = items.where(runs).firstOrNull;
      if (running != null) {
        // Reversing a transition in flight starts where it is now.
        from = _applied[node]?[prop] ?? from;
        if (unchanged(from)) {
          items.remove(running);
          continue;
        }
      }
      if (unchanged(from)) continue;
      items.removeWhere(runs);
      items.add(
        _Item.transition(
          prop: prop,
          axis: axis,
          from: from,
          to: to,
          start: _now,
          duration: math.max(duration, 0.001),
          delay: delay,
          easing: easing,
          easingText: _at(timings, index, 'ease'),
        ),
      );
    }
    if (items.isEmpty) _items.remove(node);
  }

  int _axisBit(String axis) => switch (axis) {
    'x' => 1,
    _ => 2,
  };

  /// The position [value] is written as, `null` while none is.
  String? _positionText(CssValue value) => switch (value.kind) {
    ValueKind.atom => _atoms.resolve(value.number.toInt()),
    _ => null,
  };

  // ───────────── running ─────────────

  /// Advances every item to [nowMs]. Returns whether anything is still
  /// running.
  bool tick(double nowMs) {
    _now = nowMs;
    for (final node in _items.keys.toList()) {
      if (_isSettled(node)) continue;
      switch (_paintsOnly(node)) {
        case true:
          _applyPaint(node);
        case false:
          _apply(node);
      }
    }
    return active;
  }

  /// Whether a tick changed what animations paint without changing a
  /// style, so the host repaints without restyling or laying out. Reading
  /// it resets it.
  bool takeRepaint() {
    final repaint = _repaint;
    _repaint = false;
    return repaint;
  }

  /// Writes the values painting shows into the computed styles of the
  /// nodes whose animations moved only their paint, for a reader of
  /// computed values such as script. Returns whether it marked nodes for
  /// restyling.
  bool commit() {
    if (_uncommitted.isEmpty) return false;
    var marked = false;
    for (final node in _uncommitted.toList()) {
      if (_apply(node)) marked = true;
    }
    _uncommitted.clear();
    return marked;
  }

  bool _paintsOnly(int node) {
    final items = _items[node];
    if (items == null || items.isEmpty) return false;
    for (final item in items) {
      if (!item.paintOnly) return false;
    }
    return true;
  }

  /// One tick of a node whose animations change only its transform and
  /// opacity: the values go to [AnimatedPaint], and the style is left as it
  /// is. Starting, ending and anything numbers cannot blend take the style
  /// path of [_apply].
  void _applyPaint(int node) {
    final items = _items[node];
    final values = _paint.of(node);
    // Once every animation holds its end, the style takes the values for
    // good, for script and for whatever paints from styles.
    if (items == null || values == null || items.every(_holdsEnd)) {
      _apply(node);
      return;
    }
    TransformList? transform;
    double? opacity;
    for (final item in items) {
      final (keep, progress) = _progressOf(item);
      if (!keep || progress == null) {
        _apply(node);
        return;
      }
      for (final MapEntry(key: prop, value: points) in item.tracks.entries) {
        final (from, to, t) = _segment(item, points, progress);
        if (prop == Prop.opacity) {
          final blends =
              from.kind == ValueKind.number && to.kind == ValueKind.number;
          opacity = switch (blends) {
            true => from.number + (to.number - from.number) * t,
            false => switch (t < 0.5) {
              true => from.number,
              false => to.number,
            },
          };
          continue;
        }
        final start = _listOf(from);
        final end = _listOf(to);
        if (start == null || end == null) {
          _apply(node);
          return;
        }
        transform = TransformList.lerp(start, end, t);
      }
    }
    final moved =
        opacity != values.opacity || !_sameList(transform, values.transform);
    if (!moved) return;
    values
      ..transform = transform
      ..opacity = opacity;
    _uncommitted.add(node);
    _repaint = true;
  }

  TransformList? _listOf(CssValue value) {
    if (value.kind == ValueKind.none) return TransformList.none;
    if (value.kind != ValueKind.atom) return null;
    final atom = value.number.toInt();
    if (_lists.containsKey(atom)) return _lists[atom];
    return _lists[atom] = TransformList.parse(_atoms.resolve(atom));
  }

  static bool _sameList(TransformList? a, TransformList? b) {
    if (a == null) return b == null;
    return a.sameAs(b);
  }

  /// Keeps [AnimatedPaint] in step with the values [_apply] wrote into the
  /// style of [node].
  void _syncPaint(int node, Map<int, CssValue> values) {
    _uncommitted.remove(node);
    if (!_paintsOnly(node)) {
      _paint.remove(node);
      return;
    }
    final transform = values[Prop.transform];
    final opacity = values[Prop.opacity];
    _paint.valuesOf(node)
      ..transform = switch (transform) {
        final value? => _listOf(value),
        null => null,
      }
      ..opacity = opacity?.number;
    _repaint = true;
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
      if (keep) {
        survivors.add(item);
      } else {
        _end(item, 'finished');
        if (!item.isTransition) {
          _finished.putIfAbsent(node, () => {})[item.key] = item.signature;
        }
      }
    }
    switch (survivors.isEmpty) {
      case true:
        _items.remove(node);
      case false:
        _items[node] = survivors;
    }
    switch (survivors.isNotEmpty && _timedHoldEnd(survivors)) {
      case true:
        _settled.add(node);
      case false:
        _settled.remove(node);
    }
    if (survivors.isEmpty) _drivenNodes.remove(node);
    if (values.isEmpty) return _clear(node);
    _syncPaint(node, values);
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
    _settled.remove(node);
    _uncommitted.remove(node);
    _paint.remove(node);
    if (_styles.animationOverrides.remove(node) == null) return false;
    _applied.remove(node);
    document.arena.markDirty(node, DirtyFlags.style);
    return true;
  }

  /// Adds [item]'s current values to [out]; false once it is finished and
  /// leaves no effect behind.
  bool _evaluate(_Item item, Map<int, CssValue> out) {
    final (keep, progress) = _progressOf(item);
    if (progress != null) _sample(item, progress, out);
    return keep;
  }

  /// Whether [node]'s animations all held their last keyframe when the
  /// style last took their values, and hold it still.
  bool _isSettled(int node) {
    if (!_settled.contains(node)) return false;
    final items = _items[node];
    return items != null && _timedHoldEnd(items);
  }

  /// Whether every animation of [items] on the clock holds its end, so a
  /// tick changes nothing: one on a scroll timeline moves with scrolling.
  bool _timedHoldEnd(List<_Item> items) {
    for (final item in items) {
      if (item.driven != null) continue;
      if (!_holdsEnd(item)) return false;
    }
    return true;
  }

  /// Whether [item] is an animation past its end that holds its last
  /// keyframe, which no later tick changes.
  bool _holdsEnd(_Item item) {
    if (item.isTransition || item.paused || item.driven != null) return false;
    if (item.fill != 'forwards' && item.fill != 'both') return false;
    final total = item.duration * item.count;
    return total.isFinite && _now - item.start - item.delay >= total;
  }

  /// Whether [item] still has an effect, and its progress through its
  /// keyframes now, `null` while it shows nothing.
  (bool, double?) _progressOf(_Item item) {
    if (item.driven case final driven?) {
      return (true, _drivenProgress(item, driven));
    }
    final time = switch (item.paused) {
      true => item._pausedAt,
      false => _now,
    };
    final elapsed = time - item.start - item.delay;
    if (elapsed < 0) {
      final holdsFirst =
          item.isTransition || item.fill == 'backwards' || item.fill == 'both';
      return (
        true,
        switch (holdsFirst) {
          true => 0.0,
          false => null,
        },
      );
    }
    final total = item.duration * item.count;
    if (elapsed >= total && total.isFinite) {
      if (item.isTransition) return (false, null);
      final holdsLast = item.fill == 'forwards' || item.fill == 'both';
      if (!holdsLast) return (false, null);
      final lastIteration = math.max(0, item.count.ceil() - 1);
      final fraction = item.count - item.count.floor();
      final endProgress = switch (fraction == 0) {
        true => 1.0,
        false => fraction,
      };
      return (true, _directed(item, lastIteration, endProgress));
    }
    final iteration = (elapsed / item.duration).floor();
    final local = (elapsed - iteration * item.duration) / item.duration;
    return (true, _directed(item, iteration, local));
  }

  /// The progress through its keyframes of [item], which follows a scroll
  /// or view timeline, from where that timeline's source is scrolled;
  /// `null` while the timeline is inactive or the animation is outside its
  /// range and does not fill there.
  double? _drivenProgress(_Item item, ScrollDriven driven) {
    final timeline = _resolved(driven);
    if (timeline == null) return null;
    final geometry = timelines.geometry(timeline);
    if (geometry == null) return null;
    final position = timelines.offset(timeline);
    final whole = ScrollTimelines.fraction(timeline, geometry, position);
    if (whole == null) return null;
    final (rangeStart, rangeEnd) = timelines.range(
      timeline,
      geometry,
      driven.start,
      driven.end,
    );
    final span = rangeEnd - rangeStart;
    final along = switch (span > 0) {
      true => (position - rangeStart) / span,
      false => switch (position < rangeStart) {
        true => double.negativeInfinity,
        false => double.infinity,
      },
    };
    // Times written for the clock become shares of the range.
    final count = switch (item.count.isFinite && item.count > 0) {
      true => item.count,
      false => 1.0,
    };
    final timed = item.duration > 0.001 && item.duration.isFinite;
    final total = item.delay + item.duration * count;
    final (delayShare, iterationShare) = switch (timed && total > 0) {
      true => (item.delay / total, item.duration / total),
      false => (0.0, 1 / count),
    };
    final activeEnd = delayShare + iterationShare * count;
    if (along < delayShare) {
      final fillsBack = item.fill == 'backwards' || item.fill == 'both';
      if (!fillsBack) return null;
      return _directed(item, 0, 0);
    }
    // The end of the range is in it when the timeline is at its own end.
    final atTimelineEnd = whole >= 1 - 1e-9;
    final past =
        along > activeEnd + 1e-9 ||
        (along >= activeEnd - 1e-9 && !atTimelineEnd);
    if (past) {
      final fillsForward = item.fill == 'forwards' || item.fill == 'both';
      if (!fillsForward) return null;
      final fraction = count - count.floor();
      final endProgress = switch (fraction == 0) {
        true => 1.0,
        false => fraction,
      };
      return _directed(item, math.max(0, count.ceil() - 1), endProgress);
    }
    final local = ((along - delayShare) / iterationShare).clamp(0.0, count);
    final iteration = math.min(local.floor(), math.max(0, count.ceil() - 1));
    final progress = (local - iteration).clamp(0.0, 1.0);
    return _directed(item, iteration, progress);
  }

  ResolvedTimeline? _resolved(ScrollDriven driven) {
    if (driven.resolvedAt == _styleEpoch) return driven.resolved;
    driven
      ..resolvedAt = _styleEpoch
      ..resolved = timelines.resolve(driven.node, driven.spec);
    return driven.resolved;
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
    for (final MapEntry(key: prop, value: points) in item.tracks.entries) {
      final (from, to, t) = _segment(item, points, progress);
      if (item.axis.isEmpty) {
        out[prop] = Interpolate.lerp(prop, from, to, t, _atoms);
        continue;
      }
      // The other axis is whatever the transition of that axis shows, else
      // where this one's end puts it.
      final blended = PositionBlend.blendAxis(
        _positionText(from),
        _positionText(to),
        t,
        item.axis,
        _positionText(out[prop] ?? to),
      );
      out[prop] = switch (blended) {
        final text? => CssValue(
          ValueKind.atom,
          number: _atoms.intern(text) * 1.0,
        ),
        null => switch (t < 0.5) {
          true => from,
          false => to,
        },
      };
    }
  }

  /// The keyframes around [progress] in [points] and the eased fraction of
  /// the way between them.
  (CssValue, CssValue, double) _segment(
    _Item item,
    List<(double, CssValue)> points,
    double progress,
  ) {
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
    return (from, to, item.easing(local));
  }
}
