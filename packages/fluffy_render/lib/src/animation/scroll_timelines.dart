import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/animation/timeline_spec.dart';
import 'package:fluffy_render/src/layout/layout.dart';

/// A scroll or view timeline found in the page: the scroll container it
/// follows ([ScrollTimelines.viewport] for the page's own scroll), the
/// subject of a view timeline (`noNode` for a scroll timeline), the axis
/// and the inset of the view.
typedef ResolvedTimeline = ({
  int source,
  int subject,
  bool vertical,
  TimelineInset inset,
});

/// Where a timeline's boxes stand, worked out from layout once for each
/// pass and kept while the page only scrolls: how far the source scrolls,
/// the length of its view, and for a view timeline the scroll offsets at
/// which the subject starts and stops covering that view, and its length.
typedef TimelineGeometry = ({
  double max,
  double view,
  double coverStart,
  double coverEnd,
  double size,
});

/// Finds the scroll and view timelines CSS animations name, and reads
/// their progress from the scroll positions alone, from geometry kept since
/// the last layout pass.
final class ScrollTimelines {
  ScrollTimelines(this.arena, this.layout);

  final DocumentArena arena;
  final LayoutEngine layout;

  /// The source of a timeline that follows the page's own scroll.
  static const int viewport = -2;

  final Map<ResolvedTimeline, TimelineGeometry?> _geometry = {};
  var _geometryPass = -1;

  // ───────────── finding timelines ─────────────

  /// The timeline [spec] names for an animation of [element], or `null`
  /// when it names none that is there, which leaves the animation without
  /// effect.
  ResolvedTimeline? resolve(int element, TimelineSpec spec) => switch (spec) {
    DocumentTimelineSpec() || NoTimeline() => null,
    AnonymousScroll(:final scroller, :final axis) => _scrollAlong(
      switch (scroller) {
        TimelineScroller.root => viewport,
        TimelineScroller.self => switch (_scrolls(element)) {
          true => element,
          false => _sourceOfSelf(element),
        },
        TimelineScroller.nearest => nearestScroller(element),
      },
      axis,
    ),
    AnonymousView(:final axis, :final inset) => _viewAlong(
      element,
      axis,
      inset,
    ),
    NamedTimeline(:final name) => switch (scripted[name]) {
      final made? => _scripted(made),
      null => _named(element, name),
    },
  };

  /// The scroll timeline of [source] along [axis].
  ResolvedTimeline _scrollAlong(int source, TimelineAxis axis) => (
    source: source,
    subject: DocumentArena.noNode,
    vertical: _runsDown(axis, source),
    inset: TimelineInset.auto,
  );

  /// The view timeline of [subject] along [axis] of its scroller.
  ResolvedTimeline _viewAlong(
    int subject,
    TimelineAxis axis,
    TimelineInset inset,
  ) {
    final source = nearestScroller(subject);
    return (
      source: source,
      subject: subject,
      vertical: _runsDown(axis, source),
      inset: inset,
    );
  }

  /// Whether [axis] runs down the scroll container [source]: `block` and
  /// `inline` are its own block and inline axes, which a box writing down
  /// turns, as the root's are for the page.
  bool _runsDown(TimelineAxis axis, int source) {
    final box = switch (source) {
      viewport => layout.rootElement(),
      _ => source,
    };
    final writesDown =
        box >= 0 &&
        box < arena.length &&
        arena.isElement(box) &&
        layout.writing.modeOf(box) != Kw.horizontalTb;
    return switch (axis) {
      TimelineAxis.x => false,
      TimelineAxis.y => true,
      TimelineAxis.block => !writesDown,
      TimelineAxis.inline => writesDown,
    };
  }

  /// Timelines script made (`new ScrollTimeline()`), by the name the
  /// animations it drives give them: the element a scroll timeline
  /// follows ([viewport] for the page), or the subject of a view timeline.
  /// The scroll container is found when an animation looks, once the
  /// elements are styled.
  final Map<
    String,
    ({int source, int subject, bool vertical, TimelineInset inset})
  >
  scripted = {};

  ResolvedTimeline _scripted(
    ({int source, int subject, bool vertical, TimelineInset inset}) made,
  ) => switch (made.subject >= 0) {
    true => viewTimelineOf(
      made.subject,
      vertical: made.vertical,
      inset: made.inset,
    ),
    false => scrollTimelineOf(made.source, vertical: made.vertical),
  };

  /// `scroll(self)` on an element that does not scroll follows nothing,
  /// unless it is the root, whose scroll is the page's.
  int _sourceOfSelf(int element) => switch (_isRootBox(element)) {
    true => viewport,
    false => DocumentArena.noNode,
  };

  bool _isRootBox(int element) {
    final tag = arena.tagAtom[element];
    return tag == Atoms.html || tag == Atoms.body;
  }

  /// The scroll timeline of [source] (an element, or [viewport]) along a
  /// vertical or horizontal axis, as script makes one; an element that
  /// does not scroll follows nothing.
  ResolvedTimeline scrollTimelineOf(int source, {required bool vertical}) => (
    source: switch (source) {
      viewport => viewport,
      < 0 => DocumentArena.noNode,
      _ when _isRootBox(source) => viewport,
      _ when _scrolls(source) => source,
      _ => DocumentArena.noNode,
    },
    subject: DocumentArena.noNode,
    vertical: vertical,
    inset: TimelineInset.auto,
  );

  /// The view timeline of [subject], as script makes one.
  ResolvedTimeline viewTimelineOf(
    int subject, {
    required bool vertical,
    required TimelineInset inset,
  }) => (
    source: nearestScroller(subject),
    subject: subject,
    vertical: vertical,
    inset: inset,
  );

  /// The nearest scroll container above [element], or [viewport].
  int nearestScroller(int element) {
    var cursor = arena.flatParent(element);
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (_isRootBox(cursor)) return viewport;
      if (_scrolls(cursor)) return cursor;
      cursor = arena.flatParent(cursor);
    }
    return viewport;
  }

  /// Whether [node] is a box that scrolls what it holds. The root and the
  /// body hand their overflow to the page.
  bool _scrolls(int node) {
    if (!arena.isElement(node) || _isRootBox(node)) return false;
    final style = layout.style(node);
    if (style.isDisplayNone) return false;
    bool scrollsAxis(int overflow) =>
        overflow == Kw.auto || overflow == Kw.scroll || overflow == Kw.hidden;
    return scrollsAxis(style.overflowX) || scrollsAxis(style.overflowY);
  }

  List<String> _listOf(ComputedStyle style, int prop) {
    if (style.kindOf(prop) != ValueKind.atom) return const [];
    return [
      for (final part
          in arena.atoms.resolve(style.numberOf(prop).toInt()).split(','))
        part.trim(),
    ];
  }

  /// The timeline called [name] that [element] sees: one an element up its
  /// ancestors declares, or one below an ancestor that makes the name
  /// visible to its subtree with `timeline-scope`.
  ResolvedTimeline? _named(int element, String name) {
    var cursor = element;
    while (cursor != DocumentArena.noNode && arena.isElement(cursor)) {
      if (_declared(cursor, name) case final timeline?) return timeline;
      final scope = _listOf(layout.style(cursor), Prop.timelineScope);
      if (scope.contains(name)) return _below(cursor, name);
      cursor = arena.flatParent(cursor);
    }
    return null;
  }

  /// The one timeline called [name] declared below [scope]; none when
  /// several are.
  ResolvedTimeline? _below(int scope, String name) {
    ResolvedTimeline? found;
    var count = 0;
    void visit(int node) {
      var child = arena.flatFirstChild(node);
      while (child != DocumentArena.noNode && count < 2) {
        if (arena.isElement(child)) {
          if (_declared(child, name) case final timeline?) {
            found = timeline;
            count++;
          }
          visit(child);
        }
        child = arena.flatNextSibling(child);
      }
    }

    visit(scope);
    return switch (count) {
      1 => found,
      _ => null,
    };
  }

  /// The scroll or view timeline [node] itself declares as [name].
  ResolvedTimeline? _declared(int node, String name) {
    final style = layout.style(node);
    if (style.isDisplayNone) return null;
    final scrollNames = _listOf(style, Prop.scrollTimelineName);
    final scrollAt = scrollNames.indexOf(name);
    if (scrollAt >= 0) {
      final axes = _listOf(style, Prop.scrollTimelineAxis);
      return _scrollAlong(switch (_scrolls(node)) {
        true => node,
        false => _sourceOfSelf(node),
      }, _axisAt(axes, scrollAt));
    }
    final viewNames = _listOf(style, Prop.viewTimelineName);
    final viewAt = viewNames.indexOf(name);
    if (viewAt < 0) return null;
    final axes = _listOf(style, Prop.viewTimelineAxis);
    final insets = _listOf(style, Prop.viewTimelineInset);
    final inset = switch (insets.isEmpty) {
      true => TimelineInset.auto,
      false => TimelineInset.parse(
        insets[viewAt % insets.length].split(RegExp(r'\s+')),
      ),
    };
    return _viewAlong(node, _axisAt(axes, viewAt), inset);
  }

  static TimelineAxis _axisAt(List<String> axes, int index) {
    if (axes.isEmpty) return TimelineAxis.block;
    return TimelineAxis.parse(axes[index % axes.length]) ?? TimelineAxis.block;
  }

  // ───────────── geometry ─────────────

  /// Forgets the geometry of every timeline, as after layout.
  void forget() => _geometry.clear();

  /// Where [timeline]'s boxes stand, from the last layout pass, or `null`
  /// when it is inactive: its source or subject has no box.
  TimelineGeometry? geometry(ResolvedTimeline timeline) {
    if (layout.pass != _geometryPass) {
      _geometry.clear();
      _geometryPass = layout.pass;
    }
    if (_geometry.containsKey(timeline)) return _geometry[timeline];
    return _geometry[timeline] = _measure(timeline);
  }

  TimelineGeometry? _measure(ResolvedTimeline timeline) {
    final source = timeline.source;
    if (source == DocumentArena.noNode) return null;
    final vertical = timeline.vertical;
    final double max;
    final double view;
    final double contentStart;
    if (source == viewport) {
      view = switch (vertical) {
        true => layout.viewportHeight,
        false => layout.viewportWidth,
      };
      max = switch (vertical) {
        true => math.max(0.0, layout.documentHeight - layout.viewportHeight),
        false => math.max(0.0, layout.documentWidth - layout.viewportWidth),
      };
      contentStart = 0;
    } else {
      if (!arena.isConnected(source)) return null;
      final style = layout.style(source);
      if (style.isDisplayNone) return null;
      final metrics = BoxMetrics(style, layout.width(source), layout.units);
      final box = layout.borderBoxInDocument(source);
      final scroll = layout.scrollOf(source);
      // A box reading from the right, or whose lines run up, scrolls the
      // other way from 0: its timeline is as long as its whole range.
      final range = layout.scrollRange(source);
      switch (vertical) {
        case true:
          view =
              layout.height(source) - metrics.borderTop - metrics.borderBottom;
          max = range.height;
          contentStart = box.top + metrics.borderTop - scroll.dy;
        case false:
          view =
              layout.width(source) - metrics.borderLeft - metrics.borderRight;
          max = range.width;
          contentStart = box.left + metrics.borderLeft - scroll.dx;
      }
    }
    final subject = timeline.subject;
    if (subject == DocumentArena.noNode) {
      return (max: max, view: view, coverStart: 0, coverEnd: max, size: 0);
    }
    if (!arena.isConnected(subject)) return null;
    if (layout.style(subject).isDisplayNone) return null;
    final box = layout.borderBoxInDocument(subject);
    final start = switch (vertical) {
      true => box.top,
      false => box.left,
    };
    final size = switch (vertical) {
      true => box.height,
      false => box.width,
    };
    final position = start - contentStart;
    final insetStart = TimelineInset.px(timeline.inset.start, view);
    final insetEnd = TimelineInset.px(timeline.inset.end, view);
    return (
      max: max,
      view: math.max(0.0, view - insetStart - insetEnd),
      coverStart: position - (view - insetEnd),
      coverEnd: position + size - insetStart,
      size: size,
    );
  }

  /// How far [timeline]'s source is scrolled along its axis now; for a
  /// scroll timeline, how far from where its scroll starts, which is 0 and
  /// the one end of its range, as Chrome measures it.
  double offset(ResolvedTimeline timeline) {
    final source = timeline.source;
    if (source == viewport) {
      return switch (timeline.vertical) {
        true => layout.pageScrollY,
        false => layout.scrolledAcross,
      };
    }
    final scroll = layout.scrollOf(source);
    final along = switch (timeline.vertical) {
      true => scroll.dy,
      false => scroll.dx,
    };
    return switch (timeline.subject == DocumentArena.noNode) {
      true => along.abs(),
      false => along,
    };
  }

  /// The scroll offsets an animation on [timeline] from [start] to [end]
  /// runs between.
  (double, double) range(
    ResolvedTimeline timeline,
    TimelineGeometry geometry,
    RangeEdge start,
    RangeEdge end,
  ) => (
    _edge(timeline, geometry, start, atStart: true),
    _edge(timeline, geometry, end, atStart: false),
  );

  double _edge(
    ResolvedTimeline timeline,
    TimelineGeometry geometry,
    RangeEdge edge, {
    required bool atStart,
  }) {
    final isView = timeline.subject != DocumentArena.noNode;
    final (from, to) = switch (isView) {
      true => named(geometry, edge.name ?? 'cover'),
      false => (0.0, geometry.max),
    };
    final offset = edge.offset;
    if (offset == null) {
      return switch (atStart) {
        true => from,
        false => to,
      };
    }
    return from +
        offset.percent * (to - from) / 100 +
        offset.px +
        (offset.em + offset.ch * defaultChEms) * 16;
  }

  /// The scroll offsets the named range [name] of a view timeline spans.
  static (double, double) named(TimelineGeometry geometry, String name) {
    final coverStart = geometry.coverStart;
    final coverEnd = geometry.coverEnd;
    final shorter = math.min(geometry.size, geometry.view);
    return switch (name) {
      'contain' => (coverStart + shorter, coverEnd - shorter),
      'entry' => (coverStart, coverStart + shorter),
      'exit' => (coverEnd - shorter, coverEnd),
      'entry-crossing' => (coverStart, coverStart + geometry.size),
      'exit-crossing' => (coverEnd - geometry.size, coverEnd),
      _ => (coverStart, coverEnd),
    };
  }

  /// The progress of [timeline] itself, 0 to 1 over its whole range, or
  /// `null` while it is inactive.
  double? progress(ResolvedTimeline timeline) {
    final measured = geometry(timeline);
    if (measured == null) return null;
    return fraction(timeline, measured, offset(timeline));
  }

  /// [position] as a fraction of [timeline]'s whole range, or `null` while
  /// it is inactive: a scroll timeline whose source cannot scroll.
  static double? fraction(
    ResolvedTimeline timeline,
    TimelineGeometry geometry,
    double position,
  ) {
    final span = geometry.coverEnd - geometry.coverStart;
    if (span <= 0) return null;
    return (position - geometry.coverStart) / span;
  }
}
