import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_js/src/builtins/helpers.dart';
import 'package:fluffy_js/src/dom/animation_keyframes.dart';
import 'package:fluffy_js/src/dom/animation_timing.dart';
import 'package:fluffy_js/src/dom/cssom_api.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/dom/typed_om.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The timing options of an animation.
final class AnimationTiming {
  AnimationTiming({
    this.duration = 0,
    this.delay = 0,
    this.endDelay = 0,
    this.iterations = 1,
    this.direction = 'normal',
    this.fill = 'none',
    this.easing = 'linear',
    this.autoDuration = false,
  });

  double duration;
  double delay;
  double endDelay;
  double iterations;
  String direction;
  String fill;
  String easing;

  /// Whether no duration was given: an animation on a scroll timeline then
  /// fills its range.
  bool autoDuration;

  /// Milliseconds from start to the end of the active phase and end delay,
  /// or infinity.
  double get total => switch (iterations.isInfinite) {
    true => double.infinity,
    false => delay + duration * iterations + endDelay,
  };
}

/// What a timeline follows: the clock, a scroll container's scroll, or a
/// subject's progress through its scroll container's view.
enum TimelineKind { document, scroll, view }

/// A `DocumentTimeline`, `ScrollTimeline` or `ViewTimeline`.
final class JsTimeline extends JsObject {
  JsTimeline(
    super.proto,
    this.kind, {
    this.source = DocumentArena.noNode,
    this.subject = DocumentArena.noNode,
    this.axis = 'block',
    this.inset = 'auto',
  });

  final TimelineKind kind;

  /// The scroll container of a scroll timeline, `-1` for none.
  final int source;

  /// The subject of a view timeline, `-1` for none.
  final int subject;
  final String axis;

  /// The view timeline's inset as `view-timeline-inset` writes it.
  final String inset;

  /// The name animations on it give it in `animation-timeline`, once one
  /// does.
  String? name;

  bool get vertical => axis == 'block' || axis == 'y';

  @override
  String get className => switch (kind) {
    TimelineKind.document => 'DocumentTimeline',
    TimelineKind.scroll => 'ScrollTimeline',
    TimelineKind.view => 'ViewTimeline',
  };
}

/// An `Animation` made by `element.animate`, or a `CSSAnimation` a style
/// sheet runs.
final class JsAnimation extends JsEventTarget {
  JsAnimation(super.proto, this.node, this.keyframeName, this.timing);

  final int node;
  final String keyframeName;
  final AnimationTiming timing;

  /// The scroll or view timeline it follows; `null` for the document's.
  JsTimeline? timeline;

  /// Where on its timeline it starts and ends, as `animation-range-start`
  /// and `-end` write it.
  String rangeStart = 'normal';
  String rangeEnd = 'normal';

  /// For a `CSSAnimation`: its place in the `animation-name` list; `-1`
  /// for an animation script made.
  int cssIndex = -1;

  bool get isCss => cssIndex >= 0;

  /// For a transition or an animation on the clock that a style sheet runs:
  /// the key and run the page's animations know it by.
  String? timedKey;
  int serial = 0;
  bool isTransition = false;

  /// Where a timed animation stands once the page's animations no longer
  /// run it: it finished, or script cancelled it.
  String endedAs = 'finished';

  bool get isTimed => timedKey != null;

  bool get followsScroll => timeline != null;
  final List<Map<String, String>> frames = [];
  String id = '';
  var state = 'idle';
  double rate = 1;
  double baseTime = 0;
  double startedAt = 0;
  var generation = 0;
  JsPromise? finished;
  void Function(Object? value)? resolveFinished;
  void Function(Object? reason)? rejectFinished;

  @override
  String get className => 'Animation';
}

/// `Element.animate` and the `Animation` it returns.
///
/// Playback runs through the engine's CSS animations: the keyframes become
/// an `@keyframes` rule and the element gets `animation-*` properties, so
/// the same renderer draws both.
final class AnimationApi {
  AnimationApi(
    this.ctx,
    this.targets,
    this.exceptions,
    this.cssom,
    this.typedOm,
  );

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;
  final CssomApi cssom;
  final TypedOm typedOm;

  late final JsObject animationProto;
  late final JsObject cssAnimationProto;
  late final JsObject cssTransitionProto;
  late final JsObject effectProto;
  late final JsObject timelineProto;
  late final JsObject documentTimelineProto;
  late final JsObject scrollTimelineProto;
  late final JsObject viewTimelineProto;
  late final JsTimeline documentTimeline;

  /// The `CSSAnimation` of each scroll-driven CSS animation, by element,
  /// keyframes and place, so every read gives the same object.
  final Map<(int, String, int), JsAnimation> _cssAnimations = {};

  /// The `CSSAnimation` and `CSSTransition` of each animation on the clock
  /// a style sheet runs, by element and key.
  final Map<(int, String), JsAnimation> _timedAnimations = {};
  var _timelineCounter = 0;
  final Map<int, List<JsAnimation>> _byNode = {};
  var _counter = 0;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  double get _now => ctx.now?.call() ?? 0;

  static const _animationProperties = {
    'animation-name',
    'animation-duration',
    'animation-delay',
    'animation-iteration-count',
    'animation-direction',
    'animation-fill-mode',
    'animation-timing-function',
    'animation-play-state',
    'animation-timeline',
    'animation-range-start',
    'animation-range-end',
    'animation',
  };

  JsAnimation _self(Object? value) {
    if (value is JsAnimation) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  // ───────────── building ─────────────

  AnimationTiming _timing(Object? options, JsAnimation Function() owner) {
    final timing = AnimationTiming();
    switch (options) {
      case final num duration:
        timing.duration = duration.toDouble();
      case final JsObject object:
        _readTiming(timing, object);
    }
    return timing;
  }

  void _readTiming(AnimationTiming timing, JsObject object) {
    double number(String name, double fallback) {
      final value = vm.getProp(object, name);
      if (identical(value, undefined)) return fallback;
      if (value == 'Infinity') return double.infinity;
      final parsed = vm.toNumber(value).toDouble();
      return switch (parsed.isNaN) {
        true => fallback,
        false => parsed,
      };
    }

    String text(String name, String fallback) {
      final value = vm.getProp(object, name);
      if (identical(value, undefined)) return fallback;
      return vm.toStringValue(value);
    }

    final duration = vm.getProp(object, 'duration');
    timing
      ..duration = switch (duration) {
        final num value => value.toDouble(),
        _ => timing.duration,
      }
      ..delay = number('delay', timing.delay)
      ..endDelay = number('endDelay', timing.endDelay)
      ..iterations = number('iterations', timing.iterations)
      ..direction = text('direction', timing.direction)
      ..easing = text('easing', timing.easing);
    final fill = text('fill', timing.fill);
    timing.fill = switch (fill) {
      'auto' => 'none',
      _ => fill,
    };
  }

  /// The keyframes as `{property: value, offset: ...}` maps.
  List<Map<String, String>> _frames(Object? input) {
    final frames = <Map<String, String>>[];
    if (input is JsArray) {
      for (final item in input.list) {
        if (item is! JsObject) continue;
        final frame = <String, String>{};
        for (final key in item.ownKeys()) {
          frame[key] = vm.toStringValue(vm.getProp(item, key));
        }
        frames.add(frame);
      }
    } else if (input is JsObject) {
      var count = 0;
      final lists = <String, List<Object?>>{};
      for (final key in input.ownKeys()) {
        final value = vm.getProp(input, key);
        final list = switch (value) {
          final JsArray array => array.list,
          _ => [value],
        };
        lists[key] = list;
        if (list.length > count) count = list.length;
      }
      for (var index = 0; index < count; index++) {
        final frame = <String, String>{};
        lists.forEach((key, values) {
          if (index < values.length) {
            frame[key] = vm.toStringValue(values[index]);
          }
        });
        if (count > 1) {
          frame.putIfAbsent('offset', () => '${index / (count - 1)}');
        }
        frames.add(frame);
      }
    }
    return frames;
  }

  String _keyframesCss(String name, List<Map<String, String>> frames) {
    final offsets = <double?>[
      for (final frame in frames) double.tryParse(frame['offset'] ?? ''),
    ];
    if (offsets.isNotEmpty) {
      offsets[0] ??= 0;
      offsets[offsets.length - 1] ??= 1;
      var index = 0;
      while (index < offsets.length) {
        if (offsets[index] != null) {
          index++;
          continue;
        }
        final before = offsets[index - 1] ?? 0;
        var after = index;
        while (offsets[after] == null) {
          after++;
        }
        final end = offsets[after] ?? 1;
        final span = after - (index - 1);
        for (var step = index; step < after; step++) {
          offsets[step] = before + (end - before) * (step - index + 1) / span;
        }
        index = after;
      }
    }
    final buffer = StringBuffer('@keyframes $name {');
    for (var index = 0; index < frames.length; index++) {
      final percent = ((offsets[index] ?? 0) * 100);
      buffer.write(' ${_trim(percent)}% {');
      frames[index].forEach((key, value) {
        if (key == 'offset' || key == 'composite') return;
        if (key == 'easing') {
          buffer.write(' animation-timing-function: $value;');
          return;
        }
        buffer.write(' ${kebabCase(key)}: $value;');
      });
      buffer.write(' }');
    }
    buffer.write(' }');
    return buffer.toString();
  }

  String _trim(double value) => switch (value == value.roundToDouble()) {
    true => '${value.round()}',
    false => value.toStringAsFixed(3),
  };

  JsAnimation animate(int node, Object? keyframes, Object? options) {
    final frames = _frames(keyframes);
    final name = 'fluffy-anim-${++_counter}';
    final timing = _timing(options, () => throw StateError('unused'));
    final animation = JsAnimation(animationProto, node, name, timing);
    animation.frames.addAll(frames);
    if (options is JsObject) {
      final id = vm.getProp(options, 'id');
      if (!identical(id, undefined)) animation.id = vm.toStringValue(id);
      final timeline = vm.getProp(options, 'timeline');
      if (timeline is JsTimeline && timeline.kind != TimelineKind.document) {
        animation.timeline = timeline;
      }
      animation
        ..rangeStart = _range(vm.getProp(options, 'rangeStart'), start: true)
        ..rangeEnd = _range(vm.getProp(options, 'rangeEnd'), start: false);
    }
    timing.autoDuration = switch (options) {
      final num _ => false,
      final JsObject object => !_hasNumber(object, 'duration'),
      _ => true,
    };
    final keyframesCss = _keyframesCss(name, frames);
    cssom.internalRules.add(keyframesCss);
    // The keyframes take effect at once, without the page's sheets being
    // read again; the rule keeps them across later reads.
    if (ctx.styles case final styles?) {
      styles.keyframes.addAll(styles.parseSheet(keyframesCss).keyframes);
    }
    _newFinished(animation);
    _byNode.putIfAbsent(node, () => []).add(animation);
    _play(animation);
    return animation;
  }

  bool _hasNumber(JsObject object, String key) =>
      vm.getProp(object, key) is num;

  /// A `rangeStart` or `rangeEnd` option as `animation-range-start` or
  /// `-end` writes it: a string, or `{rangeName, offset}`.
  String _range(Object? value, {required bool start}) {
    final text = switch (value) {
      final JsObject object when value is! JsUnitValue => [
        if (vm.getProp(object, 'rangeName') case final String name) name,
        switch (vm.getProp(object, 'offset')) {
          final JsUnitValue offset => offset.css,
          _ => '',
        },
      ].where((part) => part.isNotEmpty).join(' '),
      final JsUnitValue unit => unit.css,
      null => 'normal',
      _ when identical(value, undefined) => 'normal',
      _ => vm.toStringValue(value),
    };
    return TimelineValues.rangeEdges(text, start: start) ?? 'normal';
  }

  void _newFinished(JsAnimation animation) {
    final promise = vm.newPromise();
    animation
      ..finished = promise
      ..resolveFinished = ((value) => vm.resolvePromise(promise, value))
      ..rejectFinished = ((reason) => vm.rejectPromise(promise, reason));
  }

  // ───────────── playback ─────────────

  double _currentTime(JsAnimation animation) {
    switch (animation.state) {
      case 'running':
        final elapsed = (_now - animation.startedAt) * animation.rate;
        return animation.baseTime + elapsed;
      case 'finished':
        return switch (animation.rate < 0) {
          true => 0,
          false => animation.timing.total,
        };
      default:
        return animation.baseTime;
    }
  }

  void _play(JsAnimation animation) {
    if (animation.state == 'finished' ||
        (animation.state == 'idle' && animation.baseTime == 0)) {
      animation.baseTime = switch (animation.rate < 0) {
        true => animation.timing.total.isFinite ? animation.timing.total : 0,
        false => 0,
      };
      if (animation.state == 'finished' && animation.finished == null) {
        _newFinished(animation);
      }
    }
    animation
      ..state = 'running'
      ..startedAt = _now;
    if (animation.finished == null) _newFinished(animation);
    _schedule(animation);
    _refresh(animation.node);
  }

  void _schedule(JsAnimation animation) {
    final generation = ++animation.generation;
    final total = animation.timing.total;
    // An animation on a scroll timeline moves with scrolling, not time.
    if (animation.followsScroll) return;
    if (total.isInfinite || animation.state != 'running') return;
    final remaining =
        switch (animation.rate >= 0) {
          true => total - animation.baseTime,
          false => animation.baseTime,
        } /
        animation.rate.abs();
    ctx.schedule?.call(() {
      if (animation.generation != generation) return;
      _finish(animation);
    }, remaining.ceil().clamp(0, 1 << 30));
  }

  void _finish(JsAnimation animation) {
    animation
      ..baseTime = switch (animation.rate < 0) {
        true => 0,
        false => animation.timing.total.isFinite ? animation.timing.total : 0,
      }
      ..state = 'finished';
    animation.generation++;
    animation.resolveFinished?.call(animation);
    animation.finished = null;
    _refresh(animation.node);
    targets.fire(
      animation,
      'finish',
      eventClass: 'AnimationPlaybackEvent',
      properties: {'currentTime': animation.baseTime, 'timelineTime': _now},
    );
  }

  void _cancel(JsAnimation animation) {
    final wasActive = animation.state != 'idle';
    animation
      ..state = 'idle'
      ..baseTime = 0;
    animation.generation++;
    _byNode[animation.node]?.remove(animation);
    _refresh(animation.node);
    if (wasActive) {
      animation.rejectFinished?.call(
        exceptions.make('AbortError', 'The animation was aborted.'),
      );
      animation.finished = null;
      _newFinished(animation);
      animation.finished?.put('\u0000handled', true);
      targets.fire(
        animation,
        'cancel',
        eventClass: 'AnimationPlaybackEvent',
        properties: {'currentTime': null, 'timelineTime': _now},
      );
    }
  }

  /// Writes the `animation-*` properties of the active animations on [node].
  void _refresh(int node) {
    final active = [
      for (final item in _byNode[node] ?? const <JsAnimation>[])
        if (!item.isCss)
          if (item.state == 'running' ||
              item.state == 'paused' ||
              (item.state == 'finished' &&
                  (item.timing.fill == 'forwards' ||
                      item.timing.fill == 'both')))
            item,
    ];
    final kept = readInlineStyle(ctx, node)
        .where(
          (entry) => !_animationProperties.contains(entry.$1.toLowerCase()),
        )
        .toList();
    if (active.isNotEmpty) {
      String list(String Function(JsAnimation) pick) =>
          active.map(pick).join(', ');
      String ms(double value) => '${_trim(value.isFinite ? value : 0)}ms';
      kept.addAll([
        ('animation-name', list((item) => item.keyframeName)),
        ('animation-duration', list((item) => ms(item.timing.duration))),
        ('animation-delay', list((item) => ms(item.timing.delay))),
        (
          'animation-iteration-count',
          list(
            (item) => switch (item.timing.iterations.isInfinite) {
              true => 'infinite',
              false => _trim(item.timing.iterations),
            },
          ),
        ),
        ('animation-direction', list((item) => item.timing.direction)),
        ('animation-fill-mode', list((item) => item.timing.fill)),
        ('animation-timing-function', list((item) => item.timing.easing)),
        (
          'animation-play-state',
          list(
            (item) => switch (item.state) {
              'paused' => 'paused',
              _ => 'running',
            },
          ),
        ),
        if (active.any((item) => item.followsScroll)) ...[
          (
            'animation-timeline',
            list(
              (item) => switch (item.timeline) {
                final timeline? => _timelineName(timeline),
                null => 'auto',
              },
            ),
          ),
          ('animation-range-start', list((item) => item.rangeStart)),
          ('animation-range-end', list((item) => item.rangeEnd)),
        ],
      ]);
    }
    writeInlineStyle(ctx, node, kept);
  }

  /// The name [timeline] goes by in `animation-timeline`, made known to the
  /// page's animations the first time.
  String _timelineName(JsTimeline timeline) {
    if (timeline.name case final name?) return name;
    final name = '--fluffy-timeline-${++_timelineCounter}';
    timeline.name = name;
    ctx.environment.defineTimeline(
      name,
      source: timeline.source,
      subject: timeline.subject,
      vertical: timeline.vertical,
      inset: timeline.inset,
    );
    return name;
  }

  /// Where [animation], on a scroll or view timeline, stands now: the
  /// timeline's progress and where the animation's range starts, as shares
  /// of the timeline; `null` while the timeline is inactive.
  ({double progress, double rangeStart, double rangeEnd})? _scrollState(
    JsAnimation animation,
  ) {
    for (final state in ctx.environment.scrollAnimations(animation.node)) {
      if (state.name != animation.keyframeName) continue;
      if (animation.isCss && state.index != animation.cssIndex) continue;
      final progress = state.progress;
      if (progress == null) return null;
      return (
        progress: progress,
        rangeStart: state.rangeStart ?? 0,
        rangeEnd: state.rangeEnd ?? 1,
      );
    }
    return null;
  }

  Object? _scrollCurrentTime(JsAnimation animation) {
    if (animation.state == 'idle') return null;
    final state = _scrollState(animation);
    if (state == null) return null;
    // Past its end the animation is finished and holds its time there.
    final progress = math.min(state.progress, state.rangeEnd);
    return typedOm.percent((progress - state.rangeStart) * 100);
  }

  Object? _scrollStartTime(JsAnimation animation) {
    final state = _scrollState(animation);
    if (state == null) return null;
    return typedOm.percent(state.rangeStart * 100);
  }

  // ───────────── CSS animations on scroll timelines ─────────────

  /// The `CSSAnimation`s of [node] that follow scroll or view timelines.
  List<JsAnimation> _cssOf(int node) {
    final states = ctx.environment.scrollAnimations(node);
    if (states.isEmpty) return const [];
    return [
      for (final state in states)
        if (state.timeline case final boxes?)
          _cssAnimations.putIfAbsent(
            (node, state.name, state.index),
            () => _cssAnimation(node, state.name, state.index, boxes),
          ),
    ];
  }

  JsAnimation _cssAnimation(
    int node,
    String name,
    int index,
    DomTimelineBoxes boxes,
  ) {
    final style = ctx.styles?.styleOf(node);
    String at(int prop, String fallback) {
      if (style == null || style.kindOf(prop) != ValueKind.atom) {
        return fallback;
      }
      final parts = arena.atoms
          .resolve(style.numberOf(prop).toInt())
          .split(',')
          .map((part) => part.trim())
          .toList();
      return parts[index % parts.length];
    }

    double ms(String text) {
      final lower = text.toLowerCase();
      if (lower.endsWith('ms')) {
        return double.tryParse(lower.substring(0, lower.length - 2)) ?? 0;
      }
      if (lower.endsWith('s')) {
        return (double.tryParse(lower.substring(0, lower.length - 1)) ?? 0) *
            1000;
      }
      return 0;
    }

    final duration = ms(at(Prop.animationDuration, '0s'));
    final count = at(Prop.animationIterationCount, '1');
    final timing = AnimationTiming(
      duration: duration,
      delay: ms(at(Prop.animationDelay, '0s')),
      iterations: switch (count) {
        'infinite' => double.infinity,
        _ => double.tryParse(count) ?? 1,
      },
      direction: at(Prop.animationDirection, 'normal'),
      fill: at(Prop.animationFillMode, 'none'),
      easing: at(Prop.animationTimingFunction, 'ease'),
      autoDuration: duration == 0,
    );
    final kind = switch (boxes.subject >= 0) {
      true => TimelineKind.view,
      false => TimelineKind.scroll,
    };
    final axis = switch (boxes.vertical) {
      true => 'block',
      false => 'inline',
    };
    final animation = JsAnimation(cssAnimationProto, node, name, timing)
      ..cssIndex = index
      ..state = 'running'
      ..timeline = JsTimeline(
        switch (kind) {
          TimelineKind.view => viewTimelineProto,
          _ => scrollTimelineProto,
        },
        kind,
        source: _sourceNode(boxes.source),
        subject: boxes.subject,
        axis: axis,
      )
      ..rangeStart = at(Prop.animationRangeStart, 'normal')
      ..rangeEnd = at(Prop.animationRangeEnd, 'normal');
    return animation;
  }

  /// The element a timeline source stands for: the root element for the
  /// page's own scroll.
  int _sourceNode(int source) => switch (source) {
    DomTimelineSource.page => ctx.documentElement(),
    _ => source,
  };

  // ───────────── CSS animations and transitions on the clock ─────────────

  /// What the page's animations run of [node] on the clock, without the
  /// animations script made, which they run through inline styles.
  List<DomTimedAnimation> _timedStates(int node) => [
    for (final state in ctx.environment.timedAnimations(node))
      if (!state.name.startsWith('fluffy-anim-')) state,
  ];

  /// The `CSSTransition`s and `CSSAnimation`s of [node] on the clock, a
  /// transition first.
  List<JsAnimation> _timedOf(int node) => [
    for (final state in _timedStates(node)) _timedObject(node, state),
  ];

  JsAnimation _timedObject(int node, DomTimedAnimation state) {
    final known = _timedAnimations[(node, state.key)];
    if (known != null && known.serial == state.id) return known;
    final timing = AnimationTiming(
      duration: state.duration,
      delay: state.delay,
      iterations: state.iterations,
      direction: state.direction,
      fill: switch (state.isTransition) {
        true => 'backwards',
        false => state.fill,
      },
      // The timing function of an animation belongs to its keyframes.
      easing: switch (state.isTransition) {
        true => state.easing,
        false => 'linear',
      },
    );
    final animation =
        JsAnimation(
            switch (state.isTransition) {
              true => cssTransitionProto,
              false => cssAnimationProto,
            },
            node,
            state.name,
            timing,
          )
          ..cssIndex = state.index
          ..timedKey = state.key
          ..serial = state.id
          ..isTransition = state.isTransition
          ..state = state.playState;
    _newFinished(animation);
    return _timedAnimations[(node, state.key)] = animation;
  }

  /// Where the page's animations have [animation], or `null` once they no
  /// longer run it.
  DomTimedAnimation? _liveState(JsAnimation animation) {
    for (final state in _timedStates(animation.node)) {
      if (state.key == animation.timedKey && state.id == animation.serial) {
        return state;
      }
    }
    return null;
  }

  /// The play state script reads of [animation].
  String _timedPlayState(JsAnimation animation) =>
      _liveState(animation)?.playState ?? _endedAs(animation);

  /// How [animation], which the page's animations no longer run, ended:
  /// as script left it, or as they ended it.
  String _endedAs(JsAnimation animation) =>
      ctx.environment.timedEnded(animation.serial) ?? animation.endedAs;

  Object? _timedCurrentTime(JsAnimation animation) {
    if (_liveState(animation) case final state?) return state.currentTime;
    return switch (_endedAs(animation)) {
      'idle' => null,
      _ => animation.timing.total,
    };
  }

  /// Pauses, plays, cancels or finishes [animation]: what script asked,
  /// done to the animation the page's animations run.
  void _timedControl(JsAnimation animation, String action, {double time = 0}) {
    final key = animation.timedKey;
    if (key == null) return;
    final live = _liveState(animation) != null;
    if (!live && action != 'cancel') return;
    ctx.environment.controlTimedAnimation(
      animation.node,
      key,
      action,
      time: time,
    );
    if (_liveState(animation) != null) return;
    animation.endedAs = switch (action) {
      'cancel' => 'idle',
      _ => 'finished',
    };
    if (action != 'cancel') animation.resolveFinished?.call(animation);
  }

  /// Applies the final keyframe of [animation] to the element's inline style.
  void _commit(JsAnimation animation) {
    if (animation.frames.isEmpty) return;
    final last = animation.frames.last;
    final declarations = readInlineStyle(ctx, animation.node);
    last.forEach((key, value) {
      if (key == 'offset' || key == 'easing' || key == 'composite') return;
      final name = kebabCase(key);
      declarations.removeWhere((entry) => entry.$1.toLowerCase() == name);
      declarations.add((name, value));
    });
    writeInlineStyle(ctx, animation.node, declarations);
  }

  // ───────────── installation ─────────────

  void install() {
    animationProto = JsObject(targets.proto)..hidesFromEnumeration = true;
    effectProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Animation',
      animationProto,
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Animation': Illegal constructor",
      ),
      (_, _) => vm.throwError(
        'TypeError',
        "Failed to construct 'Animation': Illegal constructor",
      ),
    );
    _installTimelines();
    cssAnimationProto = JsObject(animationProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'CSSAnimation',
      cssAnimationProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([cssAnimationProto], () {
      vm.accessor(
        cssAnimationProto,
        'animationName',
        (thisValue, _) => _self(thisValue).keyframeName,
      );
      cssAnimationProto.put('@@toStringTag', 'CSSAnimation');
    });
    cssTransitionProto = JsObject(animationProto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'CSSTransition',
      cssTransitionProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.fillOnFirstUse([cssTransitionProto], () {
      vm.accessor(
        cssTransitionProto,
        'transitionProperty',
        (thisValue, _) => _self(thisValue).keyframeName,
      );
      cssTransitionProto.put('@@toStringTag', 'CSSTransition');
    });
    vm.accessor(ctx.documentProto, 'timeline', (_, _) => documentTimeline);
    vm.method(ctx.elementProto, 'animate', (thisValue, args) {
      final node = ctx.unwrap(thisValue);
      if (node == DocumentArena.noNode) {
        vm.throwError('TypeError', 'Illegal invocation');
      }
      return animate(node, argAt(args, 0), argAt(args, 1));
    }, arity: 2);
    List<Object?> active(Iterable<JsAnimation> source) => [
      for (final item in source)
        if (item.state == 'running' || item.state == 'paused') item,
    ];
    // Transitions come first, then animations of style sheets, then the
    // ones script made, each in document order, as Chrome orders them.
    List<JsAnimation> cssOf(int node) => [
      ..._timedOf(node).where((item) => !item.isTransition),
      ..._cssOf(node),
    ]..sort((a, b) => a.cssIndex.compareTo(b.cssIndex));

    List<JsAnimation> everything() {
      final root = ctx.documentElement();
      final nodes = <int>{
        ...ctx.environment.timedAnimatedNodes(),
        ...ctx.environment.scrollAnimatedNodes(),
      }.where((node) => arena.isInside(node, root)).toList()..sort();
      return [
        for (final node in nodes)
          ..._timedOf(node).where((item) => item.isTransition),
        for (final node in nodes) ...cssOf(node),
        ...active(
          _byNode.values.expand((list) => list),
        ).cast<JsAnimation>().where((item) => arena.isInside(item.node, root)),
      ];
    }

    vm.method(ctx.elementProto, 'getAnimations', (thisValue, args) {
      final node = ctx.unwrap(thisValue);
      final options = argAt(args, 0);
      final subtree = switch (options) {
        final JsObject object => vm.toBoolean(vm.getProp(object, 'subtree')),
        _ => false,
      };
      if (subtree) {
        return vm.newArray([
          for (final item in everything())
            if (arena.isInside(item.node, node)) item,
        ]);
      }
      return vm.newArray([
        ..._timedOf(node).where((item) => item.isTransition),
        ...cssOf(node),
        ...active(_byNode[node] ?? const <JsAnimation>[]),
      ]);
    });
    vm.method(ctx.documentProto, 'getAnimations', (_, _) {
      return vm.newArray(everything());
    });
    vm.fillOnFirstUse([animationProto], () {
      vm.accessor(animationProto, 'id', (thisValue, _) => _self(thisValue).id, (
        thisValue,
        args,
      ) {
        _self(thisValue).id = vm.toStringValue(argAt(args, 0));
        return undefined;
      });
      vm.accessor(animationProto, 'playState', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.isTimed) return _timedPlayState(animation);
        return animation.state;
      });
      vm.accessor(animationProto, 'replaceState', (_, _) => 'active');
      vm.accessor(animationProto, 'pending', (_, _) => false);
      vm.accessor(
        animationProto,
        'timeline',
        (thisValue, _) => _self(thisValue).timeline ?? documentTimeline,
        (thisValue, args) {
          final animation = _self(thisValue);
          if (animation.isCss) return undefined;
          final value = argAt(args, 0);
          animation.timeline = switch (value) {
            final JsTimeline timeline
                when timeline.kind != TimelineKind.document =>
              timeline,
            _ => null,
          };
          _schedule(animation);
          _refresh(animation.node);
          return undefined;
        },
      );
      vm.accessor(animationProto, 'rangeStart', (thisValue, _) {
        return _rangeObject(_self(thisValue).rangeStart, start: true);
      });
      vm.accessor(animationProto, 'rangeEnd', (thisValue, _) {
        return _rangeObject(_self(thisValue).rangeEnd, start: false);
      });
      vm.accessor(animationProto, 'startTime', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.followsScroll) return _scrollStartTime(animation);
        return switch (animation.state) {
          'running' =>
            animation.startedAt - animation.baseTime / animation.rate,
          _ => null,
        };
      });
      vm.accessor(animationProto, 'finished', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.state == 'finished' && animation.finished == null) {
          return vm.promiseResolveValue(animation);
        }
        return animation.finished ?? vm.promiseResolveValue(animation);
      });
      vm.accessor(
        animationProto,
        'ready',
        (thisValue, _) => vm.promiseResolveValue(thisValue),
      );
      vm.accessor(
        animationProto,
        'currentTime',
        (thisValue, _) {
          final animation = _self(thisValue);
          if (animation.isTimed) return _timedCurrentTime(animation);
          if (animation.followsScroll) return _scrollCurrentTime(animation);
          if (animation.state == 'idle') return null;
          return _currentTime(animation);
        },
        (thisValue, args) {
          final animation = _self(thisValue);
          if (animation.isTimed) {
            _timedControl(
              animation,
              'seek',
              time: vm.toNumber(argAt(args, 0)).toDouble(),
            );
            return undefined;
          }
          if (animation.isCss || animation.followsScroll) return undefined;
          animation.baseTime = vm.toNumber(argAt(args, 0)).toDouble();
          animation.startedAt = _now;
          _schedule(animation);
          return undefined;
        },
      );
      vm.accessor(
        animationProto,
        'playbackRate',
        (thisValue, _) => _self(thisValue).rate,
        (thisValue, args) {
          final animation = _self(thisValue);
          animation.baseTime = _currentTime(animation);
          animation.startedAt = _now;
          animation.rate = vm.toNumber(argAt(args, 0)).toDouble();
          _schedule(animation);
          return undefined;
        },
      );
      vm.accessor(animationProto, 'effect', (thisValue, _) {
        final animation = _self(thisValue);
        return _effect(animation);
      });
      vm.method(animationProto, 'play', (thisValue, _) {
        if (_self(thisValue).isTimed) {
          _timedControl(_self(thisValue), 'play');
          return undefined;
        }
        if (_self(thisValue).isCss) return undefined;
        final animation = _self(thisValue);
        if (animation.state == 'paused') {
          animation
            ..state = 'running'
            ..startedAt = _now;
          _schedule(animation);
          _refresh(animation.node);
        } else if (animation.state != 'running') {
          _byNode.putIfAbsent(animation.node, () => []).add(animation);
          _play(animation);
        }
        return undefined;
      });
      vm.method(animationProto, 'pause', (thisValue, _) {
        if (_self(thisValue).isTimed) {
          _timedControl(_self(thisValue), 'pause');
          return undefined;
        }
        if (_self(thisValue).isCss) return undefined;
        final animation = _self(thisValue);
        if (animation.state != 'running') return undefined;
        animation
          ..baseTime = _currentTime(animation)
          ..state = 'paused';
        animation.generation++;
        _refresh(animation.node);
        return undefined;
      });
      vm.method(animationProto, 'finish', (thisValue, _) {
        final animation = _self(thisValue);
        if (animation.isTimed) {
          if (animation.timing.total.isInfinite) {
            vm.throwError(
              'InvalidStateError',
              "Failed to execute 'finish' on 'Animation': Cannot finish an animation with an infinite target effect end.",
            );
          }
          _timedControl(animation, 'finish');
          return undefined;
        }
        if (animation.isCss) return undefined;
        if (animation.timing.total.isInfinite) {
          vm.throwError(
            'InvalidStateError',
            "Failed to execute 'finish' on 'Animation': Cannot finish an animation with an infinite target effect end.",
          );
        }
        if (animation.state != 'finished') _finish(animation);
        return undefined;
      });
      vm.method(animationProto, 'cancel', (thisValue, _) {
        if (_self(thisValue).isTimed) {
          _timedControl(_self(thisValue), 'cancel');
          return undefined;
        }
        if (_self(thisValue).isCss) return undefined;
        _cancel(_self(thisValue));
        return undefined;
      });
      vm.method(animationProto, 'reverse', (thisValue, _) {
        if (_self(thisValue).isCss) return undefined;
        final animation = _self(thisValue);
        animation
          ..baseTime = _currentTime(animation)
          ..startedAt = _now
          ..rate = -animation.rate;
        if (animation.state == 'finished' || animation.state == 'idle') {
          _byNode.putIfAbsent(animation.node, () => []);
          if (!_byNode[animation.node]!.contains(animation)) {
            _byNode[animation.node]!.add(animation);
          }
          _play(animation);
        } else {
          _schedule(animation);
        }
        return undefined;
      });
      vm.method(animationProto, 'updatePlaybackRate', (thisValue, args) {
        final animation = _self(thisValue);
        animation
          ..baseTime = _currentTime(animation)
          ..startedAt = _now
          ..rate = vm.toNumber(argAt(args, 0)).toDouble();
        _schedule(animation);
        return undefined;
      }, arity: 1);
      vm.method(animationProto, 'persist', (_, _) => undefined);
      vm.method(animationProto, 'commitStyles', (thisValue, _) {
        if (_self(thisValue).isCss) return undefined;
        _commit(_self(thisValue));
        return undefined;
      });
      animationProto.put('@@toStringTag', 'Animation');
    });
  }

  /// `rangeStart` or `rangeEnd`: `normal`, an offset, or the range name
  /// with its offset.
  Object? _rangeObject(String text, {required bool start}) {
    final words = text.split(' ');
    if (text == 'normal') return 'normal';
    final named = TimelineValues.rangeNames.contains(words.first);
    final offsetText = switch ((named, words.length)) {
      (true, 1) => switch (start) {
        true => '0%',
        false => '100%',
      },
      (true, _) => words.sublist(1).join(' '),
      (false, _) => text,
    };
    final offset = _unitOf(offsetText);
    if (!named) return offset ?? text;
    return vm.newObject()
      ..put('offset', offset ?? offsetText)
      ..put('rangeName', words.first);
  }

  JsUnitValue? _unitOf(String text) {
    final match = RegExp(
      r'^([+-]?(?:\d+\.?\d*|\.\d+))(%|[a-z]+)$',
    ).firstMatch(text);
    if (match == null) return null;
    final value = double.tryParse(match.group(1) ?? '') ?? 0;
    return typedOm.make(value, switch (match.group(2)) {
      '%' => 'percent',
      final unit => unit ?? 'number',
    });
  }

  // ───────────── timelines ─────────────

  JsTimeline _timelineSelf(Object? value) {
    if (value is JsTimeline) return value;
    vm.throwError('TypeError', 'Illegal invocation');
  }

  void _installTimelines() {
    timelineProto = JsObject(vm.objectProto)..hidesFromEnumeration = true;
    documentTimelineProto = JsObject(timelineProto)
      ..hidesFromEnumeration = true;
    scrollTimelineProto = JsObject(timelineProto)..hidesFromEnumeration = true;
    viewTimelineProto = JsObject(scrollTimelineProto)
      ..hidesFromEnumeration = true;
    documentTimeline = JsTimeline(documentTimelineProto, TimelineKind.document);
    Never notNew(String name) => vm.throwError(
      'TypeError',
      "Failed to construct '$name': Please use the 'new' operator, this DOM "
          'object constructor cannot be called as a function.',
    );
    vm.defineConstructor(
      'AnimationTimeline',
      timelineProto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    vm.defineConstructor(
      'DocumentTimeline',
      documentTimelineProto,
      (_, _) => notNew('DocumentTimeline'),
      (_, target) => JsTimeline(
        vm.prototypeFor(target, documentTimelineProto),
        TimelineKind.document,
      ),
    );
    vm.defineConstructor(
      'ScrollTimeline',
      scrollTimelineProto,
      (_, _) => notNew('ScrollTimeline'),
      (args, target) => _scrollTimeline(argAt(args, 0), target),
    );
    vm.defineConstructor(
      'ViewTimeline',
      viewTimelineProto,
      (_, _) => notNew('ViewTimeline'),
      (args, target) => _viewTimeline(argAt(args, 0), target),
    );
    vm.fillOnFirstUse(
      [
        timelineProto,
        documentTimelineProto,
        scrollTimelineProto,
        viewTimelineProto,
      ],
      () {
        vm.accessor(
          timelineProto,
          'currentTime',
          (thisValue, _) => _timelineTime(_timelineSelf(thisValue)),
        );
        vm.accessor(
          timelineProto,
          'duration',
          (thisValue, _) => switch (_timelineSelf(thisValue).kind) {
            TimelineKind.document => null,
            _ => typedOm.percent(100),
          },
        );
        vm.accessor(scrollTimelineProto, 'source', (thisValue, _) {
          final timeline = _timelineSelf(thisValue);
          final source = switch (timeline.kind) {
            TimelineKind.view when timeline.subject >= 0 => _sourceNode(
              ctx.environment.timelineSource(timeline.subject),
            ),
            _ => timeline.source,
          };
          if (source < 0) return null;
          return ctx.wrap(source);
        });
        vm.accessor(
          scrollTimelineProto,
          'axis',
          (thisValue, _) => _timelineSelf(thisValue).axis,
        );
        vm.accessor(viewTimelineProto, 'subject', (thisValue, _) {
          final subject = _timelineSelf(thisValue).subject;
          if (subject < 0) return null;
          return ctx.wrap(subject);
        });
        for (final (name, start) in const [
          ('startOffset', true),
          ('endOffset', false),
        ]) {
          vm.accessor(viewTimelineProto, name, (thisValue, _) {
            final state = _timelineState(_timelineSelf(thisValue));
            final offset = switch (state) {
              final found? when start => found.start,
              final found? => found.end,
              null => 0.0,
            };
            return typedOm.make(offset, 'px');
          });
        }
        timelineProto.put('@@toStringTag', 'AnimationTimeline');
        documentTimelineProto.put('@@toStringTag', 'DocumentTimeline');
        scrollTimelineProto.put('@@toStringTag', 'ScrollTimeline');
        viewTimelineProto.put('@@toStringTag', 'ViewTimeline');
      },
    );
  }

  String _axisOption(JsObject? options, String constructor) {
    if (options == null) return 'block';
    final value = vm.getProp(options, 'axis');
    if (identical(value, undefined)) return 'block';
    final axis = vm.toStringValue(value);
    if (const {'block', 'inline', 'x', 'y'}.contains(axis)) return axis;
    vm.throwError(
      'TypeError',
      "Failed to construct '$constructor': Failed to read the 'axis' "
          "property from '${constructor}Options': The provided value '$axis' "
          'is not a valid enum value of type ScrollAxis.',
    );
  }

  JsTimeline _scrollTimeline(Object? options, JsObject target) {
    final object = switch (options) {
      final JsObject value => value,
      _ => null,
    };
    final axis = _axisOption(object, 'ScrollTimeline');
    final sourceValue = switch (object) {
      final value? => vm.getProp(value, 'source'),
      null => undefined,
    };
    final source = switch (sourceValue) {
      _ when identical(sourceValue, undefined) => ctx.documentElement(),
      null => DocumentArena.noNode,
      _ => ctx.unwrap(sourceValue),
    };
    return JsTimeline(
      vm.prototypeFor(target, scrollTimelineProto),
      TimelineKind.scroll,
      source: source,
      axis: axis,
    );
  }

  JsTimeline _viewTimeline(Object? options, JsObject target) {
    final object = switch (options) {
      final JsObject value => value,
      _ => null,
    };
    final axis = _axisOption(object, 'ViewTimeline');
    final subjectValue = switch (object) {
      final value? => vm.getProp(value, 'subject'),
      null => undefined,
    };
    final subject = switch (subjectValue) {
      final JsObject element => ctx.unwrap(element),
      _ => DocumentArena.noNode,
    };
    final insetValue = switch (object) {
      final value? => vm.getProp(value, 'inset'),
      null => undefined,
    };
    final insetText = switch (insetValue) {
      final JsArray parts => [
        for (final part in parts.list)
          switch (part) {
            final JsUnitValue unit => unit.css,
            _ => vm.toStringValue(part),
          },
      ].join(' '),
      final JsUnitValue unit => unit.css,
      _ when identical(insetValue, undefined) => 'auto',
      _ => vm.toStringValue(insetValue),
    };
    final inset = TimelineValues.insets(insetText);
    if (inset == null) {
      vm.throwError(
        'TypeError',
        "Failed to construct 'ViewTimeline': Invalid inset",
      );
    }
    return JsTimeline(
      vm.prototypeFor(target, viewTimelineProto),
      TimelineKind.view,
      subject: subject,
      axis: axis,
      inset: inset,
    );
  }

  DomTimeline? _timelineState(JsTimeline timeline) {
    final hasBoxes = switch (timeline.kind) {
      TimelineKind.document => false,
      TimelineKind.scroll => timeline.source >= 0,
      TimelineKind.view => timeline.subject >= 0,
    };
    if (!hasBoxes) return null;
    return ctx.environment.timelineState(
      source: timeline.source,
      subject: switch (timeline.kind) {
        TimelineKind.view => timeline.subject,
        _ => DocumentArena.noNode,
      },
      vertical: timeline.vertical,
      inset: timeline.inset,
    );
  }

  Object? _timelineTime(JsTimeline timeline) {
    if (timeline.kind == TimelineKind.document) return _now;
    final progress = _timelineState(timeline)?.progress;
    if (progress == null) return null;
    return typedOm.percent(progress * 100);
  }

  /// `getComputedTiming()` of an animation on a scroll or view timeline,
  /// in percentages of the timeline as Chrome reports them: times written
  /// for the clock become shares of the animation's range, and an animation
  /// with no duration fills the range.
  JsObject _scrollComputedTiming(JsAnimation animation, JsObject timing) {
    final state = _scrollState(animation);
    final source = animation.timing;
    final span = switch (state) {
      final found? => math.max(found.rangeEnd - found.rangeStart, 0.0),
      null => 1.0,
    };
    final iterations = switch (source.iterations.isFinite) {
      true => math.max(source.iterations, 1.0),
      false => 1.0,
    };
    final total = source.delay + source.duration * iterations;
    final timed = !source.autoDuration && source.duration > 0 && total > 0;
    final delayShare = switch (timed) {
      true => source.delay / total * span,
      false => 0.0,
    };
    final durationShare = switch (timed) {
      true => source.duration / total * span,
      false => span / iterations,
    };
    final progress = state?.progress;
    final local = switch ((state, animation.state)) {
      (_, 'idle') => null,
      (final found?, _) when progress != null =>
        (math.min(progress, found.rangeEnd) - found.rangeStart) * 100,
      _ => null,
    };
    final atTimelineEnd = progress != null && progress >= 1 - 1e-9;
    final computed = AnimationTimingMath.compute(
      delay: delayShare * 100,
      duration: durationShare * 100,
      iterations: source.iterations,
      endDelay: 0,
      direction: source.direction,
      fill: switch ((animation.isCss, source.fill)) {
        (false, 'auto') => 'none',
        (_, final value) => value,
      },
      easing: source.easing,
      localTime: local,
      endInclusive: atTimelineEnd,
    );
    return timing
      ..put('duration', typedOm.percent(durationShare * 100))
      ..put('activeDuration', typedOm.percent(computed.activeDuration))
      ..put('currentIteration', computed.currentIteration)
      ..put('endTime', typedOm.percent(computed.endTime))
      ..put('localTime', switch (local) {
        final time? => typedOm.percent(time),
        null => null,
      })
      ..put('progress', computed.progress);
  }

  JsObject _effect(JsAnimation animation) {
    final effect = JsObject(effectProto);
    vm.method(effect, 'getTiming', (_, _) => _timingObject(animation));
    vm.method(effect, 'getComputedTiming', (_, _) {
      final timing = _timingObject(animation);
      if (animation.isTimed) {
        final local = switch (_timedCurrentTime(animation)) {
          final num time => time.toDouble(),
          _ => null,
        };
        final computed = AnimationTimingMath.compute(
          delay: animation.timing.delay,
          duration: animation.timing.duration,
          iterations: animation.timing.iterations,
          endDelay: animation.timing.endDelay,
          direction: animation.timing.direction,
          fill: animation.timing.fill,
          easing: animation.timing.easing,
          localTime: local,
        );
        return timing
          ..put('activeDuration', computed.activeDuration)
          ..put('currentIteration', computed.currentIteration)
          ..put('endTime', computed.endTime)
          ..put('localTime', local)
          ..put('progress', computed.progress);
      }
      if (animation.followsScroll) {
        return _scrollComputedTiming(animation, timing);
      }
      timing
        ..put('endTime', animation.timing.total)
        ..put(
          'activeDuration',
          animation.timing.duration * animation.timing.iterations,
        )
        ..put('currentIteration', 0)
        ..put('progress', null);
      return timing;
    });
    vm.method(effect, 'updateTiming', (_, args) {
      final options = argAt(args, 0);
      if (options is JsObject) _readTiming(animation.timing, options);
      _schedule(animation);
      _refresh(animation.node);
      return undefined;
    });
    vm.method(effect, 'getKeyframes', (_, _) {
      if (animation.isTimed && !animation.isTransition) {
        if (_cssKeyframes(animation) case final frames?) return frames;
      }
      return vm.newArray([
        for (final frame in animation.frames)
          vm.newObject()..let((object) => frame.forEach(object.put)),
      ]);
    });
    vm.accessor(effect, 'target', (_, _) => ctx.wrap(animation.node));
    return effect;
  }

  /// The frames of the `@keyframes` rule a CSS animation runs, as Chrome's
  /// `getKeyframes()` writes them; `null` when the rule is gone.
  JsArray? _cssKeyframes(JsAnimation animation) {
    final state = _liveState(animation);
    final frames = KeyframeReader(ctx).read(
      animation.node,
      animation.keyframeName,
      state?.easing ?? 'ease',
    );
    if (frames == null) return null;
    return vm.newArray([
      for (final frame in frames)
        vm.newObject()
          ..put('offset', frame.offset)
          ..put('easing', frame.easing)
          ..put('composite', frame.composite)
          ..let((object) {
            for (final (name, value) in frame.values) {
              object.put(name, value);
            }
          })
          ..put('computedOffset', frame.offset),
    ]);
  }

  JsObject _timingObject(JsAnimation animation) {
    final timing = animation.timing;
    final timeline = animation.timeline;
    if (timeline == null && !animation.isTimed) {
      return vm.newObject()
        ..put('delay', timing.delay)
        ..put('endDelay', timing.endDelay)
        ..put('fill', switch (timing.fill) {
          'none' => 'none',
          final value => value,
        })
        ..put('iterationStart', 0)
        ..put('iterations', timing.iterations)
        ..put('duration', timing.duration)
        ..put('direction', timing.direction)
        ..put('easing', timing.easing);
    }
    // On a scroll timeline the members are written in Chrome's order, and
    // a duration not given is `auto`.
    return vm.newObject()
      ..put('delay', timing.delay)
      ..put('direction', timing.direction)
      ..put('duration', switch (timing.autoDuration) {
        true => 'auto',
        false => timing.duration,
      })
      ..put('easing', timing.easing)
      ..put('endDelay', timing.endDelay)
      ..put('fill', switch ((animation.isCss, timing.fill)) {
        (false, 'none') => 'auto',
        (_, final value) => value,
      })
      ..put('iterationStart', 0)
      ..put('iterations', timing.iterations);
  }
}

extension on JsObject {
  void let(void Function(JsObject object) action) => action(this);
}
