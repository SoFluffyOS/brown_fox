import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_render/src/layout/box_metrics.dart';
import 'package:fluffy_render/src/layout/layout_engine.dart';
import 'package:fluffy_render/src/layout/layout_store.dart';

enum _Size { length, fr, auto, minContent, maxContent }

/// One end of a track size: a length, a flexible `fr` share, or a keyword.
final class _Bound {
  const _Bound(this.kind, {this.value, this.number = 0});

  final _Size kind;
  final CssValue? value;
  final double number;

  bool get isIntrinsic =>
      kind == _Size.auto ||
      kind == _Size.minContent ||
      kind == _Size.maxContent;
}

/// A track size as `minmax(min, max)`; plain sizes repeat themselves.
final class _TrackDef {
  const _TrackDef(this.min, this.max, {this.fitContent = false});

  final _Bound min;
  final _Bound max;

  /// `fit-content(limit)`: as large as its content, but not past the limit.
  final bool fitContent;

  static const _TrackDef auto = _TrackDef(
    _Bound(_Size.auto),
    _Bound(_Size.auto),
  );
}

/// `repeat(auto-fill | auto-fit, ...)` in a template, expanded when the
/// container's size is known.
final class _AutoRepeat {
  _AutoRepeat(this.pattern, this.isFit, this.names);

  final List<_TrackDef> pattern;
  final bool isFit;

  /// Names of the line before each track of [pattern], with one more after
  /// the last.
  final List<List<String>> names;
}

/// A parsed `grid-template-columns` or `grid-template-rows`.
final class _Template {
  /// Each entry is a [_TrackDef] or the one [_AutoRepeat].
  final List<Object> entries = [];

  /// Names of the line before each entry, with one more at the end.
  final List<List<String>> names = [[]];

  /// Whether an entry is an `auto-fill` or `auto-fit` repeat.
  late final bool autoRepeats = entries.any((entry) => entry is _AutoRepeat);
}

/// A template expanded to concrete tracks.
final class _Expanded {
  final List<_TrackDef> defs = [];
  final List<List<String>> names = [[]];
  final List<bool> fits = [];
}

/// The tracks a grid gives a subgrid on one axis: the sizes of those its
/// area spans, the grid's gap between them and the space its content
/// distribution puts after each but the last.
final class _Inherited {
  const _Inherited(this.sizes, this.gap, this.afters);

  final List<double> sizes;
  final double gap;
  final List<double> afters;
}

/// What a grid tells a subgrid item while it lays it out: how many columns
/// and rows it spans, the grid's gaps, and the names of the lines it spans.
final class _SubgridParent {
  const _SubgridParent(
    this.columnSpan,
    this.rowSpan,
    this.columnGap,
    this.rowGap,
    this.columnNames,
    this.rowNames,
  );

  final int columnSpan;
  final int rowSpan;
  final double columnGap;
  final double rowGap;
  final List<List<String>> columnNames;
  final List<List<String>> rowNames;
}

/// The named areas of `grid-template-areas`, as grid lines starting at 1.
final class _Areas {
  final Map<String, (int, int, int, int)> rects = {};
  var rows = 0;
  var columns = 0;
}

/// `grid-row-start` and its siblings.
final class _Line {
  const _Line(this.kind, {this.number = 0, this.name = ''});

  /// 0 auto, 1 line number, 2 span (to the [number]th line called [name]
  /// when it has one), 3 name.
  final int kind;
  final int number;
  final String name;

  static const _Line auto = _Line(0);
}

final class _GridItem {
  _GridItem(this.node, this.style, this.metrics, this.order);

  final int node;
  final ComputedStyle style;

  /// Margins and padding against the container's content width while the
  /// columns are sized, then against the item's grid area.
  BoxMetrics metrics;
  final int order;

  /// Set for bare text, which a grid wraps in an anonymous item of its own.
  List<int> textItems = const [];

  /// Min and max content width of [textItems], worked out together once: both
  /// come from one shaped paragraph.
  (double, double)? textWidths;
  InlineRun? run;

  int? column;
  int? row;
  int columnSpan = 1;
  int rowSpan = 1;

  /// A subgrid on the columns, the rows: it lays its items on the tracks
  /// its area spans, and they size those tracks.
  bool subgridColumns = false;
  bool subgridRows = false;

  /// For a subgrid, the names its grid gives each line its area spans, on
  /// the columns and on the rows.
  List<List<String>> columnNames = const [];
  List<List<String>> rowNames = const [];

  double width = 0;
  double height = 0;
  double marginLeft = 0;
  double marginTop = 0;
  bool stretchesWidth = false;
  bool stretchesHeight = false;

  /// Whether its alignment down its area stretches it, as it would without
  /// an aspect ratio: such an item asks the columns for the width its rows
  /// give through its ratio, even when the ratio leaves it its own height.
  bool alignsStretch = false;

  /// Estimated rather than laid out: its row starts below what layout
  /// reaches.
  bool estimated = false;

  /// Where an anonymous item that shows no line stands, from the
  /// container's border box, and how tall its box is.
  double emptyTop = 0;
  double emptyHeight = 0;

  /// How far `baseline` alignment moves the item down from the start of
  /// its area, or `last baseline` alignment up from its end, to share the
  /// baseline of the others so aligned in its row.
  double baselineShift = 0;

  /// The height the item asks of its rows: its margin box, and the room
  /// its baseline alignment takes.
  double get rowContribution =>
      height + marginTop + metrics.marginBottom + baselineShift;
}

/// Grows the base sizes of the intrinsically sized tracks a [group] of
/// items of one span count crosses to hold their least contributions: the
/// space each needs is shared equally, a track stopping at its growth
/// limit until all have, and then shared among the tracks that also grow
/// with their content.
void _spanBases(List<_Track> tracks, List<_AxisItem> group, double gap) {
  final planned = <_Track, double>{};
  for (final item in group) {
    final span = tracks.sublist(item.start, item.start + item.span);
    final sum = span.fold(0.0, (total, track) => total + track.base);
    final least = item.heldMinimum(item.spanMinimum(span), span, gap);
    final space = least - sum - gap * (item.span - 1);
    if (space <= 0) continue;
    final targets = [
      for (final track in span)
        if (track.def.min.isIntrinsic && !track.collapsed) track,
    ];
    if (targets.isEmpty) continue;
    // A fit-content track grows with its content as an intrinsic one does.
    final overflow = [
      for (final track in targets)
        if (track.def.max.isIntrinsic || track.def.fitContent) track,
    ];
    final increase = _share(
      targets,
      space,
      size: (track) => track.base,
      // A fixed maximum is the track's growth limit from the start.
      limit: (track) => switch ((track.def.max.kind, track.grown)) {
        (_Size.length, _) when !track.def.fitContent => track.limit,
        (_, true) => math.max(track.growth, track.base),
        (_, false) => double.infinity,
      },
      overflow: switch (overflow.isEmpty) {
        true => targets,
        false => overflow,
      },
    );
    increase.forEach((track, value) {
      planned[track] = math.max(planned[track] ?? 0, value);
    });
  }
  planned.forEach((track, value) => track.base += value);
}

/// Grows the growth limits of the content-sized tracks a [group] of items
/// of one span count crosses: with [minimum], every track of an intrinsic
/// maximum to hold their min-content contributions, else those of a
/// max-content or `auto` maximum to hold their max-content ones
/// (css-grid-1, 11.5.3). A track with no limit of its own takes the space
/// first, as one whose limit was unbounded until then may grow without end.
void _spanGrowths(
  List<_Track> tracks,
  List<_AxisItem> group,
  double gap, {
  required bool minimum,
}) {
  final planned = <_Track, double>{};
  for (final item in group) {
    final span = tracks.sublist(item.start, item.start + item.span);
    double size(_Track track) => switch (track.grown) {
      true => math.max(track.growth, track.base),
      false => track.base,
    };
    final sum = span.fold(0.0, (total, track) => total + size(track));
    final contribution = switch (minimum) {
      true => item.minContribution,
      false => item.maxContribution,
    };
    final space = contribution - sum - gap * (item.span - 1);
    final targets = [
      for (final track in span)
        if (!track.collapsed &&
            switch (minimum) {
              true => track.def.max.isIntrinsic,
              false =>
                track.def.max.kind == _Size.maxContent ||
                    track.def.max.kind == _Size.auto,
            })
          track,
    ];
    // Every track crossed takes a growth limit, its base size where it had
    // none, whether the item needs more or not.
    for (final track in targets) {
      planned[track] ??= 0;
    }
    if (space <= 0 || targets.isEmpty) continue;
    final increase = _share(
      targets,
      space,
      size: size,
      limit: (track) => switch (track.grown && !track.growsFreely) {
        true => size(track),
        false => double.infinity,
      },
      overflow: targets,
    );
    increase.forEach((track, value) {
      planned[track] = math.max(planned[track] ?? 0, value);
    });
  }
  for (final track in planned.keys) {
    final value = planned[track] ?? 0;
    final grownBefore = track.grown;
    track.growth = math.max(track.growth, track.base) + value;
    track.grown = true;
    if (!grownBefore) track.growsFreely = true;
  }
}

/// Grows the base sizes of the flexible tracks with an intrinsic minimum that
/// the items of [group], all spanning a flexible track, cross, all together
/// (css-grid-1, 11.5, step 4): each needs its max-content contribution
/// under a [maxContent] constraint and otherwise its minimum contribution,
/// nothing unless it has a `min-width` set, as an item spanning flexible
/// tracks has no content-based minimum. The space is shared by flex
/// factor, the smallest tracks for their flex filled first.
void _flexBases(
  List<_Track> tracks,
  List<_AxisItem> group,
  double gap, {
  required bool maxContent,
}) {
  final planned = <_Track, double>{};
  for (final item in group) {
    final span = tracks.sublist(item.start, item.start + item.span);
    final active = [
      for (final track in span)
        if (!track.collapsed) track,
    ];
    final targets = [
      for (final track in active)
        if (track.fr > 0 && track.def.min.isIntrinsic) track,
    ];
    if (targets.isEmpty) continue;
    final contribution = switch (maxContent) {
      true => item.maxContribution,
      false => item.setMinimum,
    };
    final sum = active.fold(0.0, (total, track) => total + track.base);
    final space = contribution - sum - gap * (active.length - 1);
    if (space <= 0) continue;
    final room = targets.fold(space, (total, track) => total + track.base);
    final frSize = _frSize(targets, room, 0);
    for (final track in targets) {
      final increase = frSize * track.fr - track.base;
      if (increase > 0) {
        planned[track] = math.max(planned[track] ?? 0, increase);
      }
    }
  }
  planned.forEach((track, value) => track.base += value);
}

/// The size of an fr that fills [space] with the [tracks] crossed and the
/// [gap]s between them: what the tracks that are not flexible take, and
/// the flexible ones too big for their share, is left out (css-grid-1,
/// 11.7.1).
double _frSize(List<_Track> tracks, double space, double gap) {
  final active = [
    for (final track in tracks)
      if (!track.collapsed) track,
  ];
  var leftover = space - gap * math.max(0, active.length - 1);
  final flexible = <_Track>[];
  for (final track in active) {
    switch (track.fr > 0) {
      case true:
        flexible.add(track);
      case false:
        leftover -= track.base;
    }
  }
  var frSize = 0.0;
  while (flexible.isNotEmpty) {
    final sumFr = flexible.fold(0.0, (total, track) => total + track.fr);
    frSize = leftover / math.max(1.0, sumFr);
    final frozen = [
      for (final track in flexible)
        if (frSize * track.fr < track.base) track,
    ];
    if (frozen.isEmpty) break;
    for (final track in frozen) {
      flexible.remove(track);
      leftover -= track.base;
    }
  }
  return math.max(0.0, frSize);
}

/// [space] shared equally among [targets] from their [size]s, each stopping
/// at its [limit]; what is left once all have stopped is shared equally
/// among [overflow]. Returns each track's increase.
Map<_Track, double> _share(
  List<_Track> targets,
  double space, {
  required double Function(_Track) size,
  required double Function(_Track) limit,
  required List<_Track> overflow,
}) {
  final increase = {for (final track in targets) track: 0.0};
  var left = space;
  var open = [...targets];
  for (var round = 0; round < 16 && left > 1e-9 && open.isNotEmpty; round++) {
    final share = left / open.length;
    final still = <_Track>[];
    for (final track in open) {
      final room = limit(track) - size(track) - (increase[track] ?? 0);
      final taken = math.min(share, math.max(0.0, room));
      increase[track] = (increase[track] ?? 0) + taken;
      left -= taken;
      if (taken >= share) still.add(track);
    }
    open = still;
  }
  if (left > 1e-9) {
    for (final track in overflow) {
      increase[track] = (increase[track] ?? 0) + left / overflow.length;
    }
  }
  return increase;
}

final class _Track {
  _Track(this.def);

  final _TrackDef def;
  double base = 0;
  double limit = double.infinity;
  double growth = 0;

  /// Whether an item spanning this track alone set [growth]: until one
  /// does, its growth limit is unbounded, and space spanning items need
  /// goes there first.
  bool grown = false;

  /// Whether a spanning item first gave this track a growth limit, which
  /// may still grow without end for the items spanning more tracks.
  bool growsFreely = false;
  double fr = 0;
  double position = 0;

  /// The space `justify-content` or `align-content` puts between this
  /// track and the next, which an item spanning both covers.
  double after = 0;
  bool collapsed = false;
  bool fit = false;
  bool used = false;

  double get size => base;
}

final class _AxisItem {
  _AxisItem(
    this.start,
    this.span,
    double Function() minContribution,
    double Function() maxContribution, {
    double Function()? autoMinimum,
    bool Function()? contentMinimum,
  }) : _min = minContribution,
       _max = maxContribution,
       _autoMin = autoMinimum,
       _contentMin = contentMinimum,
       _ownMinimum = false;

  /// An item whose contributions are known; one that has no content-based
  /// minimum, as a scroll container in a row, gives its [autoMinimum].
  _AxisItem.known(
    this.start,
    this.span,
    double min,
    double max, {
    double? autoMinimum,
  }) : _min = (() => min),
       _max = (() => max),
       _autoMin = switch (autoMinimum) {
         final value? => () => value,
         null => null,
       },
       _contentMin = null,
       _ownMinimum = autoMinimum != null;

  final int start;
  final int span;
  final double Function() _min;
  final double Function() _max;
  final double Function()? _autoMin;
  final bool Function()? _contentMin;
  final bool _ownMinimum;

  /// What the item asks of a track at its narrowest and at its widest. Read
  /// only when an intrinsic track needs them, so items in fixed tracks are
  /// never measured.
  late final double minContribution = _min();
  late final double maxContribution = _max();

  /// What an `auto` track minimum takes from the item: a scroll container
  /// has no content-based minimum size.
  late final double autoMinimum = switch (_autoMin) {
    final read? => read(),
    null => minContribution,
  };

  /// Whether the item's least size comes from its content, no `min-width`
  /// set: in tracks of a fixed maximum it is held to that maximum
  /// (css-grid-1, 6.6).
  late final bool contentMinimum = switch (_contentMin) {
    final read? => read(),
    null => false,
  };

  /// The item's minimum contribution where it has no content-based one: its
  /// set `min-width`, or nothing.
  double get setMinimum => switch (_autoMin != null && !contentMinimum) {
    true => autoMinimum,
    false => 0,
  };

  /// What the item asks at least of the several [tracks] it spans: an item
  /// with no content-based minimum gives its [autoMinimum] when each track
  /// sized by its content has an `auto` minimum (css-grid-1, 11.5.3).
  double spanMinimum(List<_Track> tracks) {
    if (!_ownMinimum) return minContribution;
    for (final track in tracks) {
      final min = track.def.min;
      if (min.isIntrinsic && min.kind != _Size.auto) return minContribution;
    }
    return autoMinimum;
  }

  /// [minimum] held to the fixed maximum of the [tracks] the item spans,
  /// with the [gap]s between them, when its least size comes from its
  /// content, one of them has an `auto` minimum and every one a fixed
  /// maximum.
  double heldMinimum(double minimum, List<_Track> tracks, double gap) {
    if (!contentMinimum) return minimum;
    if (!tracks.any((track) => track.def.min.kind == _Size.auto)) {
      return minimum;
    }
    var most = gap * (tracks.length - 1);
    for (final track in tracks) {
      if (track.def.max.kind != _Size.length) return minimum;
      most += track.limit;
    }
    return math.min(minimum, most);
  }
}

/// CSS grid layout: template tracks with `fr`, `minmax()`, `repeat()` and
/// intrinsic sizes, named areas and lines, auto placement in either flow
/// direction, gaps, item and content alignment.
final class GridLayouter {
  GridLayouter(this.engine);

  final LayoutEngine engine;

  final Map<int, _Template?> _templates = {};
  final Map<int, _Areas?> _areaCache = {};
  final Map<int, _Line> _lineCache = {};
  final Map<int, List<_TrackDef>> _autoTracks = {};
  final Map<int, bool> _subgridAtoms = {};
  final Map<int, List<List<String>>> _ownNameCache = {};

  /// The tracks a grid gives its subgrid items while it lays them out, by
  /// node, on the columns and on the rows.
  final Map<int, _Inherited> _inheritedColumns = {};
  final Map<int, _Inherited> _inheritedRows = {};

  /// For each subgrid item of a grid being laid out: how many columns and
  /// rows it spans, the grid's column and row gaps and its lines' names.
  final Map<int, _SubgridParent> _subgridParents = {};

  /// What the items of a row subgrid laid out without its grid's rows ask
  /// of its rows: the row, the rows spanned and the outer height, its own
  /// edges at its first and last row counted in.
  final Map<int, List<(int, int, double)>> _subgridRowItems = {};

  // ───────────── parsing ─────────────

  String _text(int atom) => engine.arena.atoms.resolve(atom);

  List<String> _split(String text) {
    final tokens = <String>[];
    final current = StringBuffer();
    var depth = 0;
    var bracket = false;
    void flush() {
      if (current.isEmpty) return;
      tokens.add(current.toString());
      current.clear();
    }

    for (var index = 0; index < text.length; index++) {
      final char = text[index];
      switch (char) {
        case '(':
          depth++;
          current.write(char);
        case ')':
          depth--;
          current.write(char);
        case '[':
          bracket = true;
          current.write(char);
        case ']':
          bracket = false;
          current.write(char);
        case ' ' || '\t' || '\n' || '\r':
          if (depth > 0 || bracket) {
            current.write(' ');
            continue;
          }
          flush();
        default:
          current.write(char);
      }
    }
    flush();
    return tokens;
  }

  List<String> _splitCommas(String text) {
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
          parts.add(text.substring(start, index).trim());
          start = index + 1;
      }
    }
    parts.add(text.substring(start).trim());
    return parts;
  }

  _Bound? _bound(String token) {
    final lower = token.trim().toLowerCase();
    switch (lower) {
      case 'auto':
        return const _Bound(_Size.auto);
      case 'min-content':
        return const _Bound(_Size.minContent);
      case 'max-content':
        return const _Bound(_Size.maxContent);
    }
    if (lower.endsWith('fr')) {
      final number = double.tryParse(lower.substring(0, lower.length - 2));
      if (number == null || number < 0) return null;
      return _Bound(_Size.fr, number: number);
    }
    final value = ValueParser.length(lower);
    if (value == null) return null;
    return _Bound(_Size.length, value: value);
  }

  _TrackDef? _trackDef(String token) {
    final lower = token.trim().toLowerCase();
    if (lower.startsWith('minmax(') && lower.endsWith(')')) {
      final args = _splitCommas(lower.substring(7, lower.length - 1));
      if (args.length != 2) return null;
      final min = _bound(args[0]);
      final max = _bound(args[1]);
      if (min == null || max == null || min.kind == _Size.fr) return null;
      return _TrackDef(min, max);
    }
    if (lower.startsWith('fit-content(') && lower.endsWith(')')) {
      final limit = _bound(lower.substring(12, lower.length - 1));
      if (limit == null || limit.kind != _Size.length) return null;
      return _TrackDef(const _Bound(_Size.auto), limit, fitContent: true);
    }
    final bound = _bound(lower);
    if (bound == null) return null;
    if (bound.kind == _Size.fr) {
      return _TrackDef(const _Bound(_Size.auto), bound);
    }
    return _TrackDef(bound, bound);
  }

  List<String> _namesOf(String token) => token
      .substring(1, token.length - 1)
      .split(RegExp(r'\s+'))
      .where((name) => name.isNotEmpty)
      .toList();

  /// Parses a track list into [template]; `false` when it is invalid.
  bool _parseTracks(String text, _Template template) {
    var pending = <String>[];
    for (final token in _split(text)) {
      if (token.startsWith('[') && token.endsWith(']')) {
        pending.addAll(_namesOf(token));
        continue;
      }
      final lower = token.toLowerCase();
      if (lower.startsWith('repeat(') && lower.endsWith(')')) {
        final args = _splitCommas(lower.substring(7, lower.length - 1));
        if (args.length != 2) return false;
        final isAuto = args[0] == 'auto-fill' || args[0] == 'auto-fit';
        final inner = _Template();
        if (!_parseTracks(args[1], inner)) return false;
        if (isAuto) {
          final defs = [
            for (final entry in inner.entries)
              if (entry is _TrackDef) entry,
          ];
          if (defs.isEmpty) return false;
          template.names[template.names.length - 1].addAll(pending);
          pending = [];
          template.entries.add(
            _AutoRepeat(defs, args[0] == 'auto-fit', inner.names),
          );
          template.names.add([]);
          continue;
        }
        final count = int.tryParse(args[0]);
        if (count == null || count < 1 || count > 1000) return false;
        for (var time = 0; time < count; time++) {
          for (var index = 0; index < inner.entries.length; index++) {
            final names = <String>[
              ...pending,
              ...inner.names[index],
            ];
            pending = [];
            template.names[template.names.length - 1].addAll(names);
            template.entries.add(inner.entries[index]);
            template.names.add([]);
          }
          pending.addAll(inner.names.last);
        }
        continue;
      }
      final def = _trackDef(token);
      if (def == null) return false;
      template.names[template.names.length - 1].addAll(pending);
      pending = [];
      template.entries.add(def);
      template.names.add([]);
    }
    template.names[template.names.length - 1].addAll(pending);
    return true;
  }

  _Template? _templateOf(int atom) {
    if (atom < 0) return null;
    if (_templates.containsKey(atom)) return _templates[atom];
    final text = _text(atom).trim();
    _Template? result;
    if (text.isNotEmpty && text.toLowerCase() != 'none') {
      final template = _Template();
      if (_parseTracks(text, template)) result = template;
    }
    return _templates[atom] = result;
  }

  List<_TrackDef> _autoTrackDefs(int atom) {
    if (atom < 0) return const [_TrackDef.auto];
    final cached = _autoTracks[atom];
    if (cached != null) return cached;
    final template = _Template();
    final text = _text(atom);
    final ok = _parseTracks(text, template);
    final defs = [
      for (final entry in template.entries)
        if (entry is _TrackDef) entry,
    ];
    return _autoTracks[atom] = switch (ok && defs.isNotEmpty) {
      true => defs,
      false => const [_TrackDef.auto],
    };
  }

  // ───────────── subgrids ─────────────

  /// Whether the template [atom] is `subgrid`, with line names or not.
  bool _isSubgrid(int atom) {
    if (atom < 0) return false;
    return _subgridAtoms[atom] ??= _text(
      atom,
    ).trim().toLowerCase().startsWith('subgrid');
  }

  /// The line names a subgrid template [atom] gives its own lines: the
  /// lists after `subgrid`, the first naming its first line.
  List<List<String>> _ownNames(int atom) {
    if (atom < 0) return const [];
    return _ownNameCache[atom] ??= [
      for (final token in _split(_text(atom).trim().substring(7)))
        if (token.startsWith('[') && token.endsWith(']')) _namesOf(token),
    ];
  }

  /// Marks the items of [items] that are subgrids, on either axis, and
  /// gives each the names of the lines its area spans: those of the grid's
  /// [columns] and [rows], [columnShift] and [rowShift] implicit tracks
  /// ahead of them, and of its [areas]' edges.
  void _markSubgrids(
    List<_GridItem> items,
    _Expanded columns,
    _Expanded rows,
    int columnShift,
    int rowShift,
    _Areas? areas,
  ) {
    for (final item in items) {
      if (item.textItems.isNotEmpty) continue;
      final style = item.style;
      final display = style.display;
      if (display != Kw.grid && display != Kw.inlineGrid) continue;
      item
        ..subgridColumns = _isSubgrid(style.rawAtom(Prop.gridTemplateColumns))
        ..subgridRows = _isSubgrid(style.rawAtom(Prop.gridTemplateRows));
      if (item.subgridColumns) {
        item.columnNames = _spannedNames(
          columns,
          columnShift,
          areas,
          true,
          item.column ?? 0,
          item.columnSpan,
        );
      }
      if (item.subgridRows) {
        item.rowNames = _spannedNames(
          rows,
          rowShift,
          areas,
          false,
          item.row ?? 0,
          item.rowSpan,
        );
      }
    }
  }

  /// The names of the [span] + 1 lines of one axis from line [from], counted
  /// with [shift] implicit tracks ahead of [axis]: the template's and those
  /// the edges of named [areas] carry.
  static List<List<String>> _spannedNames(
    _Expanded axis,
    int shift,
    _Areas? areas,
    bool isColumn,
    int from,
    int span,
  ) {
    final result = <List<String>>[];
    for (var line = from; line <= from + span; line++) {
      final index = line - shift;
      final names = <String>[
        if (index >= 0 && index < axis.names.length) ...axis.names[index],
      ];
      if (areas != null) {
        for (final MapEntry(:key, :value) in areas.rects.entries) {
          final (r0, c0, r1, c1) = value;
          final (start, end) = switch (isColumn) {
            true => (c0 - 1, c1 - 1),
            false => (r0 - 1, r1 - 1),
          };
          if (start == index) names.add('$key-start');
          if (end == index) names.add('$key-end');
        }
      }
      result.add(names);
    }
    return result;
  }

  /// Clamps the items of a subgrid to the [count] tracks of an axis it
  /// subgrids, which has no implicit tracks: a line past them stands at the
  /// last, an item whose lines meet takes the track beside them, the last
  /// at the end, and a span is cut to fit.
  static void _clampTo(
    List<_GridItem> items,
    int count, {
    required bool isColumn,
  }) {
    if (count < 1) return;
    for (final item in items) {
      final (start, span) = switch (isColumn) {
        true => (item.column, item.columnSpan),
        false => (item.row, item.rowSpan),
      };
      var (from, extent) = (start, math.min(span, count));
      if (start != null) {
        var low = math.min(math.max(start, 0), count);
        var high = math.min(math.max(start + span, 0), count);
        if (high == low) {
          if (low == count) low = count - 1;
          high = low + 1;
        }
        (from, extent) = (low, high - low);
      }
      if (isColumn) {
        item
          ..column = from
          ..columnSpan = extent;
      } else {
        item
          ..row = from
          ..rowSpan = extent;
      }
    }
  }

  /// The gap [prop] of the grid of [style], [basis] its percentages' basis:
  /// the one its grid gives a subgridded axis, [inherited], unless it sets
  /// its own.
  static double _gapOf(
    ComputedStyle style,
    int prop,
    double basis,
    _Inherited? inherited,
  ) => switch ((inherited, style.kindOf(prop) == ValueKind.length)) {
    (final given?, false) => given.gap,
    _ => style.lengthOf(prop, basis),
  };

  /// The tracks of a subgridded axis: those its grid gives, [inherited],
  /// each with half the difference between that grid's gap and the
  /// subgrid's own [gap] on each side another track meets, the first less
  /// [start] and the last less [end], the subgrid's own edges; with none
  /// given, [span] `auto` tracks. Each line carries the name its grid gives
  /// it in [names] and the subgrid's [own].
  static _Expanded _subgridAxis(
    _Inherited? inherited,
    double gap,
    double start,
    double end,
    int span,
    List<List<String>> names,
    List<List<String>> own,
  ) {
    final result = _Expanded();
    void add(_TrackDef def) {
      result.defs.add(def);
      result.fits.add(false);
      result.names.add([]);
    }

    switch (inherited) {
      case null:
        for (var index = 0; index < span; index++) {
          add(_TrackDef.auto);
        }
      case final given:
        final sizes = given.sizes;
        final half = (given.gap - gap) / 2;
        for (var index = 0; index < sizes.length; index++) {
          var size = sizes[index];
          if (index > 0) size += half;
          if (index < sizes.length - 1) size += half;
          if (index == 0) size -= start;
          if (index == sizes.length - 1) size -= end;
          final bound = _Bound(
            _Size.length,
            value: CssValue.px(math.max(0.0, size)),
          );
          add(_TrackDef(bound, bound));
        }
    }
    for (var line = 0; line < result.names.length; line++) {
      if (line < names.length) result.names[line].addAll(names[line]);
      if (line < own.length) result.names[line].addAll(own[line]);
    }
    return result;
  }

  /// The sizes of the [span] tracks of [tracks] from [start].
  static List<double> _sizesOf(List<_Track> tracks, int start, int span) => [
    for (var index = start; index < start + span; index++)
      switch (tracks[index].collapsed) {
        true => 0.0,
        false => tracks[index].size,
      },
  ];

  /// The space content distribution puts after each of the [span] tracks
  /// of [tracks] from [start] but the last.
  static List<double> _aftersOf(List<_Track> tracks, int start, int span) => [
    for (var index = start; index < start + span - 1; index++)
      switch (tracks[index].collapsed) {
        true => 0.0,
        false => tracks[index].after,
      },
  ];

  /// What the items of the column subgrid [subgrid] ask of the columns it
  /// spans, numbered as its grid's, whose column gap is [gap]: their own
  /// contributions with their margins, the subgrid's margin, border and
  /// padding added at its first and last column, less half the difference
  /// between the gaps at each side another of its columns meets.
  List<_AxisItem> _subgridColumnItems(_GridItem subgrid, double gap) {
    final node = subgrid.node;
    final style = subgrid.style;
    final span = subgrid.columnSpan;
    final outerFont = _font;
    final outerGrid = _grid;
    _font = style;
    _grid = node;
    try {
      final columns = _subgridAxis(
        null,
        0,
        0,
        0,
        span,
        subgrid.columnNames,
        _ownNames(style.rawAtom(Prop.gridTemplateColumns)),
      );
      final rows = switch (subgrid.subgridRows) {
        true => _subgridAxis(
          null,
          0,
          0,
          0,
          subgrid.rowSpan,
          subgrid.rowNames,
          _ownNames(style.rawAtom(Prop.gridTemplateRows)),
        ),
        false => _expand(
          _templateOf(style.rawAtom(Prop.gridTemplateRows)),
          null,
          0,
          style.fontSize,
        ),
      };
      final areas = _areasOf(style.rawAtom(Prop.gridTemplateAreas));
      final explicitColumns = math.max(span, areas?.columns ?? 0);
      final explicitRows = math.max(rows.defs.length, areas?.rows ?? 0);
      final children = _collect(node, style, 0);
      _resolveLines(
        children,
        areas,
        columns,
        rows,
        explicitColumns,
        explicitRows,
      );
      _clampTo(children, span, isColumn: true);
      if (subgrid.subgridRows) {
        _clampTo(children, subgrid.rowSpan, isColumn: false);
      }
      final columnShift = _shiftOf(children, isColumn: true);
      final rowShift = _shiftOf(children, isColumn: false);
      _shift(children, columnShift, rowShift);
      final flowText = switch (style.rawAtom(Prop.gridAutoFlow)) {
        final atom when atom >= 0 => _text(atom).toLowerCase(),
        _ => 'row',
      };
      _place(
        children,
        columnShift + explicitColumns,
        rowShift + explicitRows,
        flowText.contains('column'),
        flowText.contains('dense'),
      );
      _clampTo(children, span, isColumn: true);
      if (subgrid.subgridRows) {
        _clampTo(children, subgrid.rowSpan, isColumn: false);
      }
      final metrics = subgrid.metrics;
      final start =
          metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft;
      final end =
          metrics.marginRight + metrics.borderRight + metrics.paddingRight;
      final half = switch (style.kindOf(Prop.columnGap) == ValueKind.length) {
        true => (gap - style.lengthOf(Prop.columnGap, 0)) / 2,
        false => 0.0,
      };
      final origin = subgrid.column ?? 0;
      // A column subgrid among its items reaches through to these columns
      // with its own items, its own gap between them.
      _markSubgrids(children, columns, rows, columnShift, rowShift, areas);
      final ownGap = switch (style.kindOf(Prop.columnGap) == ValueKind.length) {
        true => style.lengthOf(Prop.columnGap, 0),
        false => gap,
      };
      return [
        for (final child in children)
          for (final item in switch (child.subgridColumns) {
            true => _subgridColumnItems(child, ownGap),
            false => [_subgridLocalItem(child, span, columnShift)],
          })
            _edgedItem(item, origin, span, start, end, half),
      ];
    } finally {
      _font = outerFont;
      _grid = outerGrid;
    }
  }

  /// What [child], an item of a column subgrid of [span] columns, asks of
  /// them, numbered from the subgrid's first; see [_subgridColumnItems].
  _AxisItem _subgridLocalItem(_GridItem child, int span, int shift) {
    final local = math.min(math.max(0, (child.column ?? 0) - shift), span - 1);
    final count = math.max(1, math.min(child.columnSpan, span - local));
    return _AxisItem(
      local,
      count,
      () => _minContentOf(child) + child.metrics.marginWidth,
      () => _maxContentOf(child) + child.metrics.marginWidth,
      autoMinimum: () => _autoMinimumOf(child),
      contentMinimum: () => _setMinimumOf(child) == null,
    );
  }

  /// [item], numbered from the first of a subgrid's [span] columns, as its
  /// grid's columns from [origin] take it: the subgrid's [start] and [end]
  /// edges added at its first and last column, less [half] the difference
  /// between the gaps at each side another of its columns meets.
  static _AxisItem _edgedItem(
    _AxisItem item,
    int origin,
    int span,
    double start,
    double end,
    double half,
  ) {
    final local = math.min(math.max(0, item.start), span - 1);
    final count = math.max(1, math.min(item.span, span - local));
    var edges = 0.0;
    if (local == 0) edges += start;
    if (local + count == span) edges += end;
    if (local > 0) edges -= half;
    if (local + count < span) edges -= half;
    return _AxisItem(
      origin + local,
      count,
      () => math.max(0.0, item.minContribution + edges),
      () => math.max(0.0, item.maxContribution + edges),
      autoMinimum: () => math.max(0.0, item.autoMinimum + edges),
      contentMinimum: () => item.contentMinimum,
    );
  }

  /// What [items] ask of the columns: a column subgrid's items in its stead.
  /// [asked] holds the widths items sized through their ratio ask again,
  /// and [gap] is the column gap.
  List<_AxisItem> _columnAxisItems(
    List<_GridItem> items,
    double gap, [
    Map<_GridItem, double> asked = const {},
  ]) {
    double ask(_GridItem item, double contribution) =>
        math.max(contribution, asked[item] ?? 0);
    return [
      for (final item in items)
        if (item.subgridColumns)
          ..._subgridColumnItems(item, gap)
        else
          _AxisItem(
            item.column ?? 0,
            item.columnSpan,
            () => ask(item, _minContentOf(item)) + item.metrics.marginWidth,
            () => ask(item, _maxContentOf(item)) + item.metrics.marginWidth,
            // The width asked is the border box's; the minimum holds the
            // margins too.
            autoMinimum: () => math.max(
              _autoMinimumOf(item),
              ask(item, 0) + item.metrics.marginWidth,
            ),
            contentMinimum: () => _setMinimumOf(item) == null,
          ),
    ];
  }

  /// Records what the items of the row subgrid [node], laid out without its
  /// grid's rows, ask of the rows it spans there: each item's outer height,
  /// with the subgrid's margin, border and padding of [metrics] at its first
  /// and last row, less half the difference between its grid's row gap and
  /// its own [gap] at each side another of its rows meets.
  void _recordRowItems(
    int node,
    List<_GridItem> items,
    double gap,
    BoxMetrics metrics,
  ) {
    final parent = _subgridParents[node];
    if (parent == null) return;
    final span = parent.rowSpan;
    final half = switch (engine.style(node).kindOf(Prop.rowGap) ==
        ValueKind.length) {
      true => (parent.rowGap - gap) / 2,
      false => 0.0,
    };
    final start = metrics.marginTop + metrics.borderTop + metrics.paddingTop;
    final end =
        metrics.marginBottom + metrics.borderBottom + metrics.paddingBottom;
    final parts = <(int, int, double)>[];
    for (final item in items) {
      final local = math.min(math.max(0, item.row ?? 0), span - 1);
      final count = math.max(1, math.min(item.rowSpan, span - local));
      var height = item.rowContribution;
      if (local == 0) height += start;
      if (local + count == span) height += end;
      if (local > 0) height -= half;
      if (local + count < span) height -= half;
      parts.add((local, count, math.max(0.0, height)));
    }
    _subgridRowItems[node] = parts;
  }

  /// What the row subgrid [item] recorded its items ask of its rows, or
  /// `null` for any other item.
  List<(int, int, double)>? _rowPartsOf(_GridItem item) =>
      switch (item.subgridRows) {
        true => _subgridRowItems[item.node],
        false => null,
      };

  /// What [items] ask of the rows: a row subgrid's items, as it recorded
  /// them, in its stead.
  List<_AxisItem> _rowAxisItems(List<_GridItem> items) {
    final result = <_AxisItem>[];
    for (final item in items) {
      switch (_rowPartsOf(item)) {
        case null:
          result.add(_rowItem(item));
        case final recorded:
          result.addAll(_subgridRowParts(item, recorded));
      }
    }
    return result;
  }

  List<_AxisItem> _subgridRowParts(
    _GridItem subgrid,
    List<(int, int, double)> parts,
  ) {
    final span = subgrid.rowSpan;
    final origin = subgrid.row ?? 0;
    return [
      for (final (row, count, height) in parts)
        _AxisItem.known(
          origin + math.min(row, span - 1),
          math.max(1, math.min(count, span - math.min(row, span - 1))),
          height,
          height,
        ),
    ];
  }

  _Areas? _areasOf(int atom) {
    if (atom < 0) return null;
    if (_areaCache.containsKey(atom)) return _areaCache[atom];
    final text = _text(atom);
    final rows = RegExp(
      r'''["'][^"']*["']''',
    ).allMatches(text).map((m) => GridAreas.cellsOf(m.group(0) ?? '')).toList();
    _Areas? result;
    if (rows.isNotEmpty && rows.every((row) => row != null)) {
      final grid = [for (final row in rows) ?row];
      final width = grid.first.length;
      if (width > 0 && grid.every((row) => row.length == width)) {
        final areas = _Areas()
          ..rows = grid.length
          ..columns = width;
        final bounds = <String, List<int>>{};
        for (var r = 0; r < grid.length; r++) {
          for (var c = 0; c < width; c++) {
            final name = grid[r][c];
            if (name == '.') continue;
            final box = bounds[name];
            if (box == null) {
              bounds[name] = [r + 1, c + 1, r + 2, c + 2];
              continue;
            }
            box[0] = math.min(box[0], r + 1);
            box[1] = math.min(box[1], c + 1);
            box[2] = math.max(box[2], r + 2);
            box[3] = math.max(box[3], c + 2);
          }
        }
        for (final entry in bounds.entries) {
          final box = entry.value;
          areas.rects[entry.key] = (box[0], box[1], box[2], box[3]);
        }
        result = areas;
      }
    }
    return _areaCache[atom] = result;
  }

  _Line _lineOf(int atom) {
    if (atom < 0) return _Line.auto;
    final cached = _lineCache[atom];
    if (cached != null) return cached;
    final tokens = _text(atom).trim().split(RegExp(r'\s+'));
    var line = _Line.auto;
    final first = tokens.first.toLowerCase();
    if (tokens.isNotEmpty && first != 'auto') {
      final isSpan = first == 'span';
      // A count and a name may come in either order.
      int? count;
      var name = '';
      for (final token in tokens.skip(switch (isSpan) {
        true => 1,
        false => 0,
      })) {
        switch (int.tryParse(token)) {
          case final number?:
            count = number;
          case null:
            name = token;
        }
      }
      line = switch ((isSpan, count, name.isEmpty)) {
        (true, _, _) => _Line(2, number: math.max(1, count ?? 1), name: name),
        (false, final number?, true) => _Line(1, number: number),
        // A bare name keeps 0, which also matches its area's edge lines.
        (false, _, false) => _Line(3, name: name, number: count ?? 0),
        _ => _Line.auto,
      };
    }
    return _lineCache[atom] = line;
  }

  // ───────────── lengths ─────────────

  double _px(
    _Bound bound,
    double? basis,
    double fontSize,
  ) {
    final value = bound.value;
    if (value == null) return 0;
    final percentBasis = basis ?? 0;
    final chWidth = switch ((value.usesCh, _font)) {
      (true, final font?) => engine.text.zeroAdvance(font),
      _ => null,
    };
    final (
      containerWidth,
      containerHeight,
    ) = switch (value.usesContainerUnits && _grid != DocumentArena.noNode) {
      true => engine.styles.containerUnitBasis(_grid),
      false => (0.0, 0.0),
    };
    if (value.math case final math?) {
      return math
          .resolved(
            fontSize,
            engine.rootFontSize,
            engine.viewportWidth,
            engine.viewportHeight,
            containerWidth: containerWidth,
            containerHeight: containerHeight,
            chWidth: chWidth,
          )
          .evaluate(percentBasis);
    }
    return value.percent * percentBasis / 100 +
        value.resolvePx(
          fontSize: fontSize,
          rootFontSize: engine.rootFontSize,
          viewportWidth: engine.viewportWidth,
          viewportHeight: engine.viewportHeight,
          containerWidth: containerWidth,
          containerHeight: containerHeight,
          chWidth: chWidth,
        );
  }

  /// The tracks of [template] for an axis of [available] room: as many
  /// repetitions of an auto repeat as fit it, or with [fill], as few as
  /// reach it; one with no room.
  _Expanded _expand(
    _Template? template,
    double? available,
    double gap,
    double fontSize, {
    bool fill = false,
  }) {
    final result = _Expanded();
    if (template == null) return result;
    var autoCount = 1;
    for (final entry in template.entries) {
      if (entry is! _AutoRepeat) continue;
      var fixedTotal = 0.0;
      var fixedTracks = 0;
      for (final other in template.entries) {
        if (other is _TrackDef) {
          fixedTotal += _repeatBasis(other, available, fontSize);
          fixedTracks++;
        }
      }
      var perRepeat = 0.0;
      for (final def in entry.pattern) {
        perRepeat += _repeatBasis(def, available, fontSize);
      }
      final size = perRepeat + gap * entry.pattern.length;
      if (available != null && size > 0) {
        final room = available - fixedTotal - gap * fixedTracks + gap;
        autoCount = switch (fill) {
          true => math.max(1, (room / size - 1e-9).ceil()),
          false => math.max(1, (room / size).floor()),
        };
      }
    }
    for (var index = 0; index < template.entries.length; index++) {
      final entry = template.entries[index];
      result.names[result.names.length - 1].addAll(template.names[index]);
      switch (entry) {
        case _TrackDef():
          result.defs.add(entry);
          result.fits.add(false);
          result.names.add([]);
        case _AutoRepeat():
          // The names inside it repeat with its tracks.
          final names = switch (entry.names.length ==
              entry.pattern.length + 1) {
            true => entry.names,
            false => null,
          };
          for (var time = 0; time < autoCount; time++) {
            for (var local = 0; local < entry.pattern.length; local++) {
              if (names != null) {
                result.names[result.names.length - 1].addAll(names[local]);
              }
              result.defs.add(entry.pattern[local]);
              result.fits.add(entry.isFit);
              result.names.add([]);
            }
            if (names != null) {
              result.names[result.names.length - 1].addAll(names.last);
            }
          }
      }
    }
    result.names[result.names.length - 1].addAll(template.names.last);
    return result;
  }

  /// The room the rows of the grid of [style] count an auto repeat in, its
  /// height not known: the one its `height` gives, or else [_repeatRoom].
  (double, bool)? _rowRoom(ComputedStyle style) {
    final extra = BoxMetrics(style, 0, engine.units).extraHeight;
    return _repeatRoom(style, Prop.height, Prop.height, extra) ??
        _repeatRoom(style, Prop.maxHeight, Prop.minHeight, extra);
  }

  /// [_expand] in the [room] [_repeatRoom] gives, or none.
  _Expanded _expandIn(
    _Template? template,
    (double, bool)? room,
    double gap,
    double fontSize,
  ) => switch (room) {
    (final size, final fill)? => _expand(
      template,
      size,
      gap,
      fontSize,
      fill: fill,
    ),
    null => _expand(template, null, gap, fontSize),
  };

  /// The room an auto repeat counts its repetitions in on an axis the grid
  /// of [style] has no definite size on: the content box its max size
  /// [maxProp] gives, the most repetitions that fit it, or else the one its
  /// min size [minProp] gives, with `true`, the fewest that reach it;
  /// `null` for neither. [extra] is the grid's border and padding on the
  /// axis; percentages count as no size.
  (double, bool)? _repeatRoom(
    ComputedStyle style,
    int maxProp,
    int minProp,
    double extra,
  ) {
    double? room(int prop) {
      if (style.kindOf(prop) != ValueKind.length) return null;
      if (style.percentOf(prop) != 0) return null;
      final value = style.lengthOf(prop, 0);
      return switch (style.sizesBorderBox) {
        true => math.max(0.0, value - extra),
        false => value,
      };
    }

    if (room(maxProp) case final most?) return (most, false);
    if (room(minProp) case final least?) return (least, true);
    return null;
  }

  /// The size a track contributes to an `auto-fill` count: its fixed length,
  /// or the minimum of a `minmax()`.
  double _repeatBasis(_TrackDef def, double? available, double fontSize) {
    if (def.max.kind == _Size.length && def.min.kind == _Size.length) {
      return _px(def.max, available, fontSize);
    }
    if (def.min.kind == _Size.length) return _px(def.min, available, fontSize);
    if (def.max.kind == _Size.length) return _px(def.max, available, fontSize);
    return 0;
  }

  /// The lines an out-of-flow box of [style] whose containing block is the
  /// grid container [grid] stands between on one axis, as 0-based line
  /// indices: `null` for an auto line, or one past the grid, which stands
  /// at the padding edge; `null` altogether before the grid is laid out.
  (int?, int?)? outOfFlowLines(
    int grid,
    ComputedStyle style, {
    required bool isColumn,
  }) {
    final tracks = engine.store.gridTracks[grid];
    if (tracks == null) return null;
    final areas = _areasOf(
      engine.style(grid).rawAtom(Prop.gridTemplateAreas),
    );
    final (padded, explicit, count, shift) = switch (isColumn) {
      true => (
        tracks.columnNames,
        tracks.explicitColumns,
        tracks.columnPositions.length,
        tracks.columnShift,
      ),
      false => (
        tracks.rowNames,
        tracks.explicitRows,
        tracks.rowPositions.length,
        tracks.rowShift,
      ),
    };
    // The lines are named and numbered from the explicit grid, after the
    // implicit tracks before it.
    final names = padded.sublist(math.min(shift, padded.length));
    final (startProp, endProp) = switch (isColumn) {
      true => (Prop.gridColumnStart, Prop.gridColumnEnd),
      false => (Prop.gridRowStart, Prop.gridRowEnd),
    };
    final start = _lineOf(style.rawAtom(startProp));
    final end = _lineOf(style.rawAtom(endProp));
    var from = _lineIndex(start, true, isColumn, areas, names, explicit);
    var to = _lineIndex(end, false, isColumn, areas, names, explicit);
    // A span counts from the line across from it.
    if (from == null && to != null && start.kind == 2) {
      from = _spanBack(start, to, isColumn, areas, names, explicit);
    }
    if (to == null && from != null && end.kind == 2) {
      to = _spanOn(end, from, isColumn, areas, names, explicit);
    }
    if (from != null) from += shift;
    if (to != null) to += shift;
    if (from != null && to != null) {
      if (to < from) (from, to) = (to, from);
      if (to == from) to = from + 1;
    }
    bool outside(int? line) => line != null && (line < 0 || line > count);
    if (outside(from)) from = null;
    if (outside(to)) to = null;
    return (from, to);
  }

  /// The 0-based index of the grid line [line] names, counted from the
  /// first line of the explicit grid, or `null` for an auto line or a span.
  /// A line before the explicit grid has a negative index; a name with too
  /// few lines runs on into the implicit lines, which all carry every name
  /// (css-grid-1, 8.3).
  int? _lineIndex(
    _Line line,
    bool isStart,
    bool isColumn,
    _Areas? areas,
    List<List<String>> names,
    int explicitCount,
  ) {
    switch (line.kind) {
      case 1:
        final number = line.number;
        if (number > 0) return number - 1;
        if (number < 0) return explicitCount + number + 1;
        return null;
      case 3:
        final name = line.name;
        final lines = explicitCount + 1;
        // A bare name first matches the edge of the area it names: the
        // first line called `name-start`, or `name-end` for an end line.
        if (line.number == 0) {
          final edge = switch (isStart) {
            true => '$name-start',
            false => '$name-end',
          };
          for (var index = 0; index < lines; index++) {
            if (_named(index, edge, isColumn, areas, names)) return index;
          }
        }
        final wanted = switch (line.number) {
          0 => 1,
          final number => number,
        };
        var seen = 0;
        if (wanted > 0) {
          for (var index = 0; index < lines; index++) {
            if (!_named(index, name, isColumn, areas, names)) continue;
            seen++;
            if (seen == wanted) return index;
          }
          return lines - 1 + wanted - seen;
        }
        for (var index = lines - 1; index >= 0; index--) {
          if (!_named(index, name, isColumn, areas, names)) continue;
          seen++;
          if (seen == -wanted) return index;
        }
        return -(-wanted - seen);
    }
    return null;
  }

  /// Whether the explicit line [index] is called [name], in the template
  /// or as the `-start` or `-end` line of a named area.
  static bool _named(
    int index,
    String name,
    bool isColumn,
    _Areas? areas,
    List<List<String>> names,
  ) {
    if (index < names.length && names[index].contains(name)) return true;
    if (areas == null) return false;
    for (final (suffix, atStart) in const [('-start', true), ('-end', false)]) {
      if (!name.endsWith(suffix)) continue;
      final rect = areas.rects[name.substring(0, name.length - suffix.length)];
      if (rect == null) continue;
      final (r0, c0, r1, c1) = rect;
      final edge = switch ((isColumn, atStart)) {
        (true, true) => c0 - 1,
        (true, false) => c1 - 1,
        (false, true) => r0 - 1,
        (false, false) => r1 - 1,
      };
      if (edge == index) return true;
    }
    return false;
  }

  /// The end line of the span [end] from the line [from]: [end]'s count of
  /// lines on, or of lines called its name, implicit lines all counting.
  int _spanOn(
    _Line end,
    int from,
    bool isColumn,
    _Areas? areas,
    List<List<String>> names,
    int explicitCount,
  ) {
    if (end.name.isEmpty) return from + end.number;
    final lines = explicitCount + 1;
    var seen = 0;
    for (var index = from + 1; index < lines; index++) {
      if (index >= 0 && !_named(index, end.name, isColumn, areas, names)) {
        continue;
      }
      seen++;
      if (seen == end.number) return index;
    }
    return math.max(from, lines - 1) + end.number - seen;
  }

  /// The start line of the span [start] back from the line [to], as
  /// [_spanOn] counts.
  int _spanBack(
    _Line start,
    int to,
    bool isColumn,
    _Areas? areas,
    List<List<String>> names,
    int explicitCount,
  ) {
    if (start.name.isEmpty) return to - start.number;
    final lines = explicitCount + 1;
    var seen = 0;
    for (var index = to - 1; index >= 0; index--) {
      if (index < lines && !_named(index, start.name, isColumn, areas, names)) {
        continue;
      }
      seen++;
      if (seen == start.number) return index;
    }
    return math.min(to, 0) - (start.number - seen);
  }

  // ───────────── placement ─────────────

  /// Resolves one axis of [item]: a definite 0-based start (or `null`) and a
  /// span, from its two `grid-*-start/end` lines. The start may stand
  /// before the explicit grid (negative).
  (int?, int) _axis(
    _Line start,
    _Line end,
    bool isColumn,
    _Areas? areas,
    List<List<String>> names,
    int explicitCount,
  ) {
    final startIndex = _lineIndex(
      start,
      true,
      isColumn,
      areas,
      names,
      explicitCount,
    );
    final endIndex = _lineIndex(
      end,
      false,
      isColumn,
      areas,
      names,
      explicitCount,
    );
    if (startIndex != null && endIndex != null) {
      final low = math.min(startIndex, endIndex);
      final high = math.max(startIndex, endIndex);
      return (low, math.max(1, high - low));
    }
    if (startIndex != null) {
      final to = switch (end.kind == 2) {
        true => _spanOn(end, startIndex, isColumn, areas, names, explicitCount),
        false => startIndex + 1,
      };
      return (startIndex, math.max(1, to - startIndex));
    }
    if (endIndex != null) {
      final from = switch (start.kind == 2) {
        true => _spanBack(
          start,
          endIndex,
          isColumn,
          areas,
          names,
          explicitCount,
        ),
        false => endIndex - 1,
      };
      return (math.min(from, endIndex - 1), math.max(1, endIndex - from));
    }
    // An auto-placed item spans its count of tracks, one for a named span.
    int spanOf(_Line line) => switch ((line.kind, line.name.isEmpty)) {
      (2, true) => line.number,
      _ => 1,
    };
    return (null, math.max(spanOf(start), spanOf(end)));
  }

  /// How many implicit tracks the definite starts of [items] on one axis
  /// reach before the explicit grid.
  static int _shiftOf(List<_GridItem> items, {required bool isColumn}) {
    var least = 0;
    for (final item in items) {
      final start = switch (isColumn) {
        true => item.column,
        false => item.row,
      };
      if (start != null) least = math.min(least, start);
    }
    return -least;
  }

  /// Moves the definite starts of [items] past the implicit tracks before
  /// the explicit grid, [columns] and [rows] of them.
  static void _shift(List<_GridItem> items, int columns, int rows) {
    for (final item in items) {
      if (item.column case final column?) item.column = column + columns;
      if (item.row case final row?) item.row = row + rows;
    }
  }

  /// Auto-placement in `grid-auto-flow` order. Returns the number of columns
  /// and rows the grid ends up with.
  (int, int) _place(
    List<_GridItem> items,
    int explicitColumns,
    int explicitRows,
    bool columnFlow,
    bool dense,
  ) {
    int? mainOf(_GridItem item) => switch (columnFlow) {
      true => item.row,
      false => item.column,
    };
    int? crossOf(_GridItem item) => switch (columnFlow) {
      true => item.column,
      false => item.row,
    };
    int mainSpanOf(_GridItem item) => switch (columnFlow) {
      true => item.rowSpan,
      false => item.columnSpan,
    };
    int crossSpanOf(_GridItem item) => switch (columnFlow) {
      true => item.columnSpan,
      false => item.rowSpan,
    };
    void put(_GridItem item, int main, int cross) {
      if (columnFlow) {
        item.row = main;
        item.column = cross;
      } else {
        item.column = main;
        item.row = cross;
      }
    }

    var mainCount = switch (columnFlow) {
      true => explicitRows,
      false => explicitColumns,
    };
    for (final item in items) {
      final reach = (mainOf(item) ?? 0) + mainSpanOf(item);
      mainCount = math.max(mainCount, reach);
    }
    mainCount = math.max(1, mainCount);

    final occupied = <List<bool>>[];
    List<bool> rowAt(int cross) {
      while (occupied.length <= cross) {
        occupied.add(List<bool>.filled(mainCount + 64, false, growable: true));
      }
      return occupied[cross];
    }

    bool overlaps(int main, int cross, int mainSpan, int crossSpan) {
      for (var c = cross; c < cross + crossSpan; c++) {
        final row = rowAt(c);
        for (var m = main; m < main + mainSpan; m++) {
          if (m < row.length && row[m]) return true;
        }
      }
      return false;
    }

    void mark(int main, int cross, int mainSpan, int crossSpan) {
      for (var c = cross; c < cross + crossSpan; c++) {
        final row = rowAt(c);
        while (row.length < main + mainSpan) {
          row.add(false);
        }
        for (var m = main; m < main + mainSpan; m++) {
          row[m] = true;
        }
      }
    }

    final pending = <_GridItem>[];
    final crossFixed = <_GridItem>[];
    for (final item in items) {
      final main = mainOf(item);
      final cross = crossOf(item);
      if (main != null && cross != null) {
        mark(main, cross, mainSpanOf(item), crossSpanOf(item));
        continue;
      }
      switch (cross != null) {
        case true:
          crossFixed.add(item);
        case false:
          pending.add(item);
      }
    }
    final lastEnd = <int, int>{};
    for (final item in crossFixed) {
      final cross = crossOf(item) ?? 0;
      var main = switch (dense) {
        true => 0,
        false => lastEnd[cross] ?? 0,
      };
      final span = mainSpanOf(item);
      final crossSpan = crossSpanOf(item);
      while (overlaps(main, cross, span, crossSpan)) {
        main++;
      }
      put(item, main, cross);
      mark(main, cross, span, crossSpan);
      lastEnd[cross] = main + span;
      mainCount = math.max(mainCount, main + span);
    }
    var cursorMain = 0;
    var cursorCross = 0;
    for (final item in pending) {
      final span = mainSpanOf(item);
      final crossSpan = crossSpanOf(item);
      if (dense) {
        cursorMain = 0;
        cursorCross = 0;
      }
      final main = mainOf(item);
      if (main != null) {
        if (!dense && main < cursorMain) cursorCross++;
        cursorMain = main;
        while (overlaps(cursorMain, cursorCross, span, crossSpan)) {
          cursorCross++;
        }
        put(item, cursorMain, cursorCross);
        mark(cursorMain, cursorCross, span, crossSpan);
        continue;
      }
      while (true) {
        if (cursorMain + span > mainCount) {
          cursorMain = 0;
          cursorCross++;
          continue;
        }
        if (overlaps(cursorMain, cursorCross, span, crossSpan)) {
          cursorMain++;
          continue;
        }
        break;
      }
      put(item, cursorMain, cursorCross);
      mark(cursorMain, cursorCross, span, crossSpan);
    }

    var crossCount = switch (columnFlow) {
      true => explicitColumns,
      false => explicitRows,
    };
    for (final item in items) {
      final cross = crossOf(item) ?? 0;
      crossCount = math.max(crossCount, cross + crossSpanOf(item));
    }
    return switch (columnFlow) {
      true => (crossCount, mainCount),
      false => (mainCount, crossCount),
    };
  }

  // ───────────── sizing ─────────────

  /// Sizes flexible rows again when, sized to their content, they stand
  /// taller than the container's `max-height`: the fr rows then share what
  /// the maximum leaves, no less than their items' minimums, an item that
  /// scrolls asking for no more than its padding and border, as the grid
  /// algorithm redoes the flex fraction for a definite maximum.
  void _fitRowsUnderMaxHeight(
    ComputedStyle style,
    BoxMetrics metrics,
    List<_Track> rowTracks,
    double rowGap,
    List<_GridItem> items,
    double fontSize,
  ) {
    if (style.kindOf(Prop.maxHeight) != ValueKind.length) return;
    if (style.percentOf(Prop.maxHeight) != 0) return;
    if (!rowTracks.any((track) => track.fr > 0 && !track.collapsed)) return;
    final given = style.lengthOf(Prop.maxHeight, 0);
    final limit = switch (style.sizesBorderBox) {
      true => math.max(0.0, given - metrics.extraHeight),
      false => given,
    };
    final active = [
      for (final track in rowTracks)
        if (!track.collapsed) track,
    ];
    final used =
        active.fold(0.0, (sum, track) => sum + track.base) +
        rowGap * math.max(0, active.length - 1);
    if (used <= limit + 0.01) return;
    _sizeAxis(
      rowTracks,
      rowGap,
      limit,
      [
        for (final item in items)
          ...switch (_rowPartsOf(item)) {
            final parts? => _subgridRowParts(item, parts),
            null => [
              _AxisItem.known(
                item.row ?? 0,
                item.rowSpan,
                switch (_scrolls(item.style)) {
                  true =>
                    item.marginTop +
                        item.metrics.marginBottom +
                        item.metrics.extraHeight,
                  false => item.rowContribution,
                },
                item.rowContribution,
              ),
            ],
          },
      ],
      fontSize,
      stretchAuto: false,
    );
  }

  /// The border-box widths the items of [items] whose width follows their
  /// height through `aspect-ratio` ask of the columns once the rows are
  /// sized: an item aligned to stretch down its rows, with no width and no
  /// height of its own or a percentage width, as tall as its rows less its
  /// margins, that height times its ratio across, within its min-width and
  /// max-width, those of percentages taken of the grid's [contentWidth].
  Map<_GridItem, double> _ratioWidths(
    List<_GridItem> items,
    List<_Track> rowTracks,
    double rowGap,
    double contentWidth,
  ) {
    final asked = <_GridItem, double>{};
    for (final item in items) {
      if (item.textItems.isNotEmpty || item.estimated) continue;
      final style = item.style;
      final ratio = engine.block.aspectRatio(style);
      if (ratio == null) continue;
      final fixedWidth =
          style.kindOf(Prop.width) == ValueKind.length &&
          style.percentOf(Prop.width) == 0;
      if (fixedWidth || !style.isAuto(Prop.height)) continue;
      // One aligned to the start, centre or end of its rows asks nothing:
      // its height is the one its width gives.
      if (!item.alignsStretch) continue;
      final outer = _span(rowTracks, item.row ?? 0, item.rowSpan, rowGap);
      final height = math.max(
        0.0,
        outer - item.marginTop - item.metrics.marginBottom,
      );
      final extraWidth = item.metrics.extraWidth;
      final extraHeight = item.metrics.extraHeight;
      final width = switch (style.sizesBorderBox) {
        true => height * ratio,
        false => math.max(0.0, height - extraHeight) * ratio + extraWidth,
      };
      asked[item] = BoxMetrics.clampWidth(
        style,
        width,
        contentWidth,
        engine.units,
      );
    }
    return asked;
  }

  /// Sizes the rows again when, sized to their content, they stand shorter
  /// than the container's `min-height`: the grid algorithm takes the room
  /// that minimum gives as definite, so flexible rows share what it leaves
  /// and auto rows stretch into it as `align-content` lets them, as Chrome
  /// lays them out.
  void _fillRowsToMinHeight(
    ComputedStyle style,
    BoxMetrics metrics,
    List<_Track> rowTracks,
    double rowGap,
    List<_GridItem> items,
    double fontSize,
  ) {
    if (style.kindOf(Prop.minHeight) != ValueKind.length) return;
    if (style.percentOf(Prop.minHeight) != 0) return;
    final given = style.lengthOf(Prop.minHeight, 0);
    final least = switch (style.sizesBorderBox) {
      true => math.max(0.0, given - metrics.extraHeight),
      false => given,
    };
    final active = [
      for (final track in rowTracks)
        if (!track.collapsed) track,
    ];
    if (active.isEmpty) return;
    final used =
        active.fold(0.0, (sum, track) => sum + track.base) +
        rowGap * math.max(0, active.length - 1);
    if (used >= least - 0.01) return;
    _sizeAxis(
      rowTracks,
      rowGap,
      least,
      [
        for (final item in items)
          ...switch (_rowPartsOf(item)) {
            final parts? => _subgridRowParts(item, parts),
            null => [
              _AxisItem.known(
                item.row ?? 0,
                item.rowSpan,
                item.rowContribution,
                item.rowContribution,
              ),
            ],
          },
      ],
      fontSize,
      stretchAuto: _stretchesTracks(style.keywordOf(Prop.alignContent)),
    );
  }

  static bool _scrolls(ComputedStyle style) => switch (style.overflowY) {
    Kw.auto || Kw.scroll || Kw.hidden => true,
    _ => false,
  };

  /// What [item] asks of the rows it spans, sized over the grid's height.
  _AxisItem _rowItem(_GridItem item) => _AxisItem.known(
    item.row ?? 0,
    item.rowSpan,
    item.rowContribution,
    item.rowContribution,
    autoMinimum: _rowAutoMinimum(item),
  );

  /// The least outer height a scroll container, a textarea among them,
  /// takes of an `auto` row minimum, having no content-based minimum
  /// (css-grid-1, 6.6): its set `min-height`, or no content at all, inside
  /// its padding and border; `null` for any other item, which keeps its
  /// content's height.
  double? _rowAutoMinimum(_GridItem item) {
    if (item.textItems.isNotEmpty) return null;
    final style = item.style;
    final scrolls =
        (style.isScrollContainer &&
            engine.measureReplaced(item.node, style) == null) ||
        engine.scrollsAsControl(item.node);
    if (!scrolls) return null;
    final metrics = item.metrics;
    final extra = metrics.extraHeight;
    final border = switch (style.kindOf(Prop.minHeight) == ValueKind.length) {
      false => extra,
      true => switch (style.sizesBorderBox) {
        true => math.max(style.lengthOf(Prop.minHeight, 0), extra),
        false => style.lengthOf(Prop.minHeight, 0) + extra,
      },
    };
    return border + item.marginTop + metrics.marginBottom;
  }

  /// Sizes the tracks of one axis. [available] is the space to fill, or
  /// `null` for intrinsic measurement; [maximize] picks max-content over
  /// min-content then. [maxContent] marks sizing under a max-content
  /// constraint, as a grid's max-content width is found.
  void _sizeAxis(
    List<_Track> tracks,
    double gap,
    double? available,
    List<_AxisItem> items,
    double fontSize, {
    required bool stretchAuto,
    bool maximize = false,
    bool maxContent = false,
  }) {
    final active = [
      for (final track in tracks)
        if (!track.collapsed) track,
    ];
    final gaps = gap * math.max(0, active.length - 1);
    for (final track in tracks) {
      final def = track.def;
      track.base = switch (def.min.kind) {
        _Size.length => _px(def.min, available, fontSize),
        _ => 0,
      };
      track.limit = switch (def.max.kind) {
        _Size.length => _px(def.max, available, fontSize),
        _ => double.infinity,
      };
      track.fr = switch (def.max.kind) {
        _Size.fr => def.max.number,
        _ => 0,
      };
      track.growth = 0;
      track.grown = false;
      track.growsFreely = false;
      if (track.limit < track.base) track.limit = track.base;
    }
    final sorted = [...items]..sort((a, b) => a.span.compareTo(b.span));
    final spanning = <_AxisItem>[];
    final flexSpanning = <_AxisItem>[];
    for (final item in sorted) {
      final span = tracks.sublist(item.start, item.start + item.span);
      if (item.span != 1) {
        switch (span.any((track) => track.fr > 0 && !track.collapsed)) {
          case true:
            flexSpanning.add(item);
          case false:
            if (!span.any((track) => track.fr > 0)) spanning.add(item);
        }
        continue;
      }
      final track = span.first;
      if (track.collapsed) continue;
      final def = track.def;
      if (def.min.isIntrinsic) {
        final wanted = switch (def.min.kind) {
          _Size.maxContent => item.maxContribution,
          _Size.auto => item.heldMinimum(item.autoMinimum, span, gap),
          _ => item.minContribution,
        };
        track.base = math.max(track.base, wanted);
      }
      if (def.max.isIntrinsic) {
        final wanted = switch (def.max.kind) {
          _Size.minContent => item.minContribution,
          _ => item.maxContribution,
        };
        track.growth = math.max(track.growth, wanted);
        track.grown = true;
      }
      // A flexible track of a grid with no definite size is as big as
      // its items want, whatever its least size.
      final flexes =
          def.max.kind == _Size.fr &&
          (def.min.kind != _Size.length || available == null);
      if (flexes) {
        track.growth = math.max(track.growth, item.maxContribution);
      }
      if (def.fitContent) {
        track
          ..growth = math.max(track.growth, item.maxContribution)
          ..grown = true;
      }
    }
    // Items spanning several tracks, those of fewer tracks first and those
    // of as many together, each track taking the most any of them needs of
    // it (css-grid-1, 11.5.3).
    for (var from = 0; from < spanning.length;) {
      var to = from;
      while (to < spanning.length && spanning[to].span == spanning[from].span) {
        to++;
      }
      final group = spanning.sublist(from, to);
      from = to;
      _spanBases(tracks, group, gap);
      _spanGrowths(tracks, group, gap, minimum: true);
      _spanGrowths(tracks, group, gap, minimum: false);
    }
    _flexBases(tracks, flexSpanning, gap, maxContent: maxContent);
    for (final track in tracks) {
      if (track.def.fitContent) {
        track.limit = math.max(track.base, math.min(track.growth, track.limit));
      } else if (track.def.max.isIntrinsic) {
        track.limit = math.max(track.base, track.growth);
      } else if (track.limit < track.base) {
        track.limit = track.base;
      }
    }

    final hasFr = tracks.any((track) => track.fr > 0 && !track.collapsed);
    if (available == null) {
      if (maximize) {
        for (final track in active) {
          if (track.fr == 0 && track.limit.isFinite) {
            track.base = math.max(track.base, track.limit);
          }
        }
        // The fr is as big as any flexible track or item needs it to be
        // (css-grid-1, 11.7: free space of an indefinite length); a track's
        // factor below 1 counts as 1 there, as in "find the size of an fr".
        var frSize = 0.0;
        for (final track in active) {
          if (track.fr > 0) {
            frSize = math.max(frSize, track.growth / math.max(track.fr, 1));
            frSize = math.max(frSize, switch (track.fr > 1) {
              true => track.base / track.fr,
              false => track.base,
            });
          }
        }
        for (final item in flexSpanning) {
          final span = tracks.sublist(item.start, item.start + item.span);
          frSize = math.max(frSize, _frSize(span, item.maxContribution, gap));
        }
        for (final track in active) {
          if (track.fr > 0) {
            track.base = math.max(track.base, frSize * track.fr);
          }
        }
      }
      return;
    }

    var free = available - gaps;
    for (final track in active) {
      free -= track.base;
    }
    if (free > 0) {
      while (true) {
        final growable = [
          for (final track in active)
            if (track.fr == 0 &&
                track.limit.isFinite &&
                track.base < track.limit - 0.001)
              track,
        ];
        if (growable.isEmpty || free <= 0.001) break;
        final share = free / growable.length;
        var spent = 0.0;
        for (final track in growable) {
          final grow = math.min(share, track.limit - track.base);
          track.base += grow;
          spent += grow;
        }
        free -= spent;
        if (spent <= 0.0001) break;
      }
    }
    if (hasFr) {
      var leftover = available - gaps;
      for (final track in active) {
        if (track.fr == 0) leftover -= track.base;
      }
      final flexible = [
        for (final track in active)
          if (track.fr > 0) track,
      ];
      final frozen = <_Track>{};
      var frSize = 0.0;
      while (true) {
        var sumFr = 0.0;
        var remaining = leftover;
        for (final track in flexible) {
          if (frozen.contains(track)) {
            remaining -= track.base;
          } else {
            sumFr += track.fr;
          }
        }
        frSize = remaining / math.max(1.0, sumFr);
        var changed = false;
        for (final track in flexible) {
          if (frozen.contains(track)) continue;
          if (frSize * track.fr < track.base - 0.001) {
            frozen.add(track);
            changed = true;
          }
        }
        if (!changed) break;
      }
      for (final track in flexible) {
        if (frozen.contains(track)) continue;
        track.base = math.max(0.0, frSize * track.fr);
      }
      return;
    }
    if (free > 0.001 && stretchAuto) {
      final autos = [
        for (final track in active)
          if (track.def.max.kind == _Size.auto) track,
      ];
      if (autos.isNotEmpty) {
        for (final track in autos) {
          track.base += free / autos.length;
        }
      }
    }
  }

  /// Offsets and positions the tracks of one axis inside [available],
  /// applying `justify-content` or `align-content` to leftover space;
  /// tracks too big for it start at its start when [safe].
  double _position(
    List<_Track> tracks,
    double gap,
    double? available,
    int content, {
    bool safe = false,
    List<double> afters = const [],
  }) {
    final active = [
      for (final track in tracks)
        if (!track.collapsed) track,
    ];
    var used = gap * math.max(0, active.length - 1);
    for (final track in active) {
      used += track.base;
    }
    // A subgridded axis keeps the space its grid's content distribution
    // put between the tracks it gave, and puts none of its own.
    if (afters.isNotEmpty) {
      var cursor = 0.0;
      for (var index = 0; index < tracks.length; index++) {
        final track = tracks[index];
        final after = switch (index < afters.length && !track.collapsed) {
          true => afters[index],
          false => 0.0,
        };
        track
          ..position = cursor
          ..after = after;
        if (track.collapsed) continue;
        cursor += track.base + gap + after;
        used += after;
      }
      return used;
    }
    var offset = 0.0;
    var spacing = 0.0;
    if (available != null && active.isNotEmpty) {
      final free = available - used;
      if (free > 0) {
        switch (content) {
          case Kw.center:
            offset = free / 2;
          case Kw.flexEnd || Kw.end || Kw.right:
            offset = free;
          case Kw.spaceBetween:
            if (active.length > 1) spacing = free / (active.length - 1);
          case Kw.spaceAround:
            spacing = free / active.length;
            offset = spacing / 2;
          case Kw.spaceEvenly:
            spacing = free / (active.length + 1);
            offset = spacing;
        }
      }
      // Tracks bigger than the room overflow both ways when centred and
      // before the start when aligned to the end, as Chrome aligns them
      // with no safe keyword; the space-* values fall back safely.
      if (free < 0 && !safe) {
        offset = switch (content) {
          Kw.center => free / 2,
          Kw.flexEnd || Kw.end || Kw.right => free,
          _ => 0.0,
        };
      }
    }
    var cursor = offset;
    for (final track in tracks) {
      if (track.collapsed) {
        track
          ..position = cursor
          ..after = 0;
        continue;
      }
      track
        ..position = cursor
        ..after = spacing;
      cursor += track.base + gap + spacing;
    }
    return used;
  }

  // ───────────── layout ─────────────

  static final ComputedStyle _blank = _makeBlank();

  static ComputedStyle _makeBlank() {
    final pool = StylePool();
    return pool[pool.initialId];
  }

  double _minContentOf(_GridItem item) => switch (item.textItems.isEmpty) {
    true => engine.intrinsic.minContent(item.node),
    false => _textWidths(item).$1,
  };

  double _autoMinimumOf(_GridItem item) {
    // A set min-width is the item's least size, whatever it holds.
    if (_setMinimumOf(item) case final minimum?) return minimum;
    // A scroll container's minimum is nothing, a textarea's too; a box that
    // only clips (`overflow: clip`) or a replaced box, which never scrolls,
    // keeps its min-content width, as in Chrome.
    final style = engine.style(item.node);
    final scrolls =
        item.textItems.isEmpty &&
        ((style.isScrollContainer &&
                engine.measureReplaced(item.node, style) == null) ||
            engine.scrollsAsControl(item.node));
    return switch (scrolls) {
      true => item.metrics.marginWidth,
      false => _minContentOf(item) + item.metrics.marginWidth,
    };
  }

  /// The outer width [item]'s `min-width` gives it, a percentage counted
  /// as nothing; `null` when the item has none set.
  double? _setMinimumOf(_GridItem item) {
    if (item.textItems.isNotEmpty) return null;
    final style = engine.style(item.node);
    if (style.kindOf(Prop.minWidth) != ValueKind.length) return null;
    final minimum = style.lengthOf(Prop.minWidth, 0);
    final extra = item.metrics.extraWidth;
    final border = switch (style.sizesBorderBox) {
      true => math.max(minimum, extra),
      false => minimum + extra,
    };
    return border + item.metrics.marginWidth;
  }

  double _maxContentOf(_GridItem item) => switch (item.textItems.isEmpty) {
    true => engine.intrinsic.maxContent(item.node),
    false => _textWidths(item).$2,
  };

  (double, double) _textWidths(_GridItem item) =>
      item.textWidths ??= engine.intrinsic.runIntrinsic(
        engine.arena.flatParent(item.node),
        item.textItems,
      );

  List<_GridItem> _collect(
    int node,
    ComputedStyle containerStyle,
    double width,
  ) {
    final items = <_GridItem>[];
    final floating = <int>[];
    _GridItem? open;
    // A fieldset's legend stands in its border, no item.
    final legend = engine.borderLegend(node);
    for (final child in engine.flowChildren(node)) {
      final kind = engine.classify(child);
      if (kind == FlowKind.skip || child == legend) continue;
      if (kind == FlowKind.outOfFlow) {
        engine.store.staticX[child] = 0;
        engine.store.staticLine[child] = 0;
        engine.store.staticY[child] = 0;
        engine.deferral.placedStatic(child);
        floating.add(child);
        continue;
      }
      if (engine.joinsAnonymousItem(child)) {
        // Text and the <br>s between it run on in one anonymous item.
        if (open != null) {
          open.textItems = [...open.textItems, child];
          continue;
        }
        if (engine.isBlankItemText(child)) continue;
        final item = _GridItem(
          child,
          _blank,
          BoxMetrics(_blank, width, engine.units),
          0,
        )..textItems = [child];
        open = item;
        items.add(item);
        continue;
      }
      open = null;
      final style = engine.style(child);
      items.add(
        _GridItem(
          child,
          style,
          BoxMetrics(style, width, engine.units),
          style.numberOf(Prop.order).toInt(),
        ),
      );
    }
    switch (floating.isEmpty) {
      case true:
        engine.store.outOfFlow.remove(node);
      case false:
        engine.store.outOfFlow[node] = floating;
    }
    final indexed = [for (var i = 0; i < items.length; i++) (i, items[i])];
    indexed.sort((a, b) {
      final byOrder = a.$2.order.compareTo(b.$2.order);
      if (byOrder != 0) return byOrder;
      return a.$1.compareTo(b.$1);
    });
    return [for (final entry in indexed) entry.$2];
  }

  /// The item's lines on both axes, given the template names and areas.
  void _resolveLines(
    List<_GridItem> items,
    _Areas? areas,
    _Expanded columns,
    _Expanded rows,
    int explicitColumns,
    int explicitRows,
  ) {
    for (final item in items) {
      final style = item.style;
      final (column, columnSpan) = _axis(
        _lineOf(style.rawAtom(Prop.gridColumnStart)),
        _lineOf(style.rawAtom(Prop.gridColumnEnd)),
        true,
        areas,
        columns.names,
        explicitColumns,
      );
      final (row, rowSpan) = _axis(
        _lineOf(style.rawAtom(Prop.gridRowStart)),
        _lineOf(style.rawAtom(Prop.gridRowEnd)),
        false,
        areas,
        rows.names,
        explicitRows,
      );
      item
        ..column = column
        ..row = row
        ..columnSpan = columnSpan
        ..rowSpan = rowSpan;
    }
  }

  /// The [total] tracks of one axis: [shift] implicit ones before the
  /// explicit grid, sized by [autoPattern] counted back from its last entry,
  /// then the explicit ones, then implicit ones counting it on. On an axis
  /// with no [definite] size, a percentage counts as `auto`.
  List<_Track> _tracks(
    _Expanded explicit,
    List<_TrackDef> autoPattern,
    int total, {
    int shift = 0,
    bool definite = true,
  }) {
    _TrackDef sized(_TrackDef def) => switch (definite) {
      true => def,
      false => _indefinite(def),
    };
    final tracks = <_Track>[];
    final repeat = autoPattern.length;
    for (var index = 0; index < total; index++) {
      final local = index - shift;
      switch ((local < 0, local < explicit.defs.length)) {
        case (true, _):
          tracks.add(
            _Track(sized(autoPattern[(repeat - -local % repeat) % repeat])),
          );
        case (false, true):
          tracks.add(
            _Track(sized(explicit.defs[local]))..fit = explicit.fits[local],
          );
        case (false, false):
          final offset = local - explicit.defs.length;
          tracks.add(_Track(sized(autoPattern[offset % repeat])));
      }
    }
    return tracks;
  }

  /// [def] with each bound that is a percentage counted as `auto`, as the
  /// tracks of an axis with no definite size to take it of are sized
  /// (css-grid-1, 7.2.1); the grid then lays out at the size they give.
  static _TrackDef _indefinite(_TrackDef def) {
    if (!_hasPercent(def)) return def;
    const auto = _Bound(_Size.auto);
    return _TrackDef(
      switch (_isPercent(def.min)) {
        true => auto,
        false => def.min,
      },
      switch (_isPercent(def.max)) {
        true => auto,
        false => def.max,
      },
      fitContent: def.fitContent,
    );
  }

  static bool _hasPercent(_TrackDef def) =>
      _isPercent(def.min) || _isPercent(def.max);

  static bool _isPercent(_Bound bound) => switch (bound.value) {
    final value? => value.percent != 0 || (value.math?.hasPercent ?? false),
    null => false,
  };

  int _justify(_GridItem item, ComputedStyle container) =>
      _inFlow(switch (item.style.keywordOf(Prop.justifySelf)) {
        Kw.auto => container.keywordOf(Prop.justifyItems),
        final own => own,
      });

  int _align(_GridItem item, ComputedStyle container) =>
      _inFlow(switch (item.style.keywordOf(Prop.alignSelf)) {
        Kw.auto => container.keywordOf(Prop.alignItems),
        final own => own,
      });

  /// Whether the alignment [_justify] or [_align] reads for [item], its own
  /// or its container's, as [self] and [items] name them, is `safe`.
  static bool _isSafe(
    _GridItem item,
    ComputedStyle container,
    int self,
    int items,
  ) => switch (item.style.keywordOf(self)) {
    Kw.auto => container.isSafe(items),
    _ => item.style.isSafe(self),
  };

  /// Away from an anchor, `anchor-center` centres.
  static int _inFlow(int alignment) => switch (alignment) {
    Kw.anchorCenter => Kw.center,
    _ => alignment,
  };

  /// Whether [alignment] stretches an item: `normal` does unless it is a
  /// picture, which only an explicit `stretch` stretches.
  bool _isStretch(int alignment, bool isReplaced) {
    if (isReplaced) return alignment == Kw.stretch;
    return alignment == Kw.stretch || alignment == Kw.normal;
  }

  /// Keeps an item with an aspect ratio stretched in one axis only, the
  /// other following through the ratio, as Chrome stretches it: `normal`
  /// stretches it across unless its height is set or `align-self` is an
  /// explicit `stretch`, and down only when its width is auto and not
  /// stretched; an explicit `stretch` always stretches.
  void _stretchOneAxis(_GridItem item, int justify, int align) {
    final style = item.style;
    if (style.rawAtom(Prop.aspectRatio) < 0) return;
    if (engine.block.aspectRatio(style) == null) return;
    final widthAuto = style.isAuto(Prop.width);
    final heightAuto = style.isAuto(Prop.height);
    final across = switch (justify) {
      Kw.stretch => true,
      Kw.normal => heightAuto && align != Kw.stretch,
      _ => false,
    };
    final down = switch (align) {
      Kw.stretch => true,
      Kw.normal => widthAuto && !(across && item.stretchesWidth),
      _ => false,
    };
    item
      ..stretchesWidth = item.stretchesWidth && across
      ..stretchesHeight = item.stretchesHeight && down;
  }

  /// Whether [node] is a form control, which a grid aligns as a box: of
  /// the elements measured as replaced, only pictures, frames and the like
  /// keep their own size under `normal` alignment, as in Chrome.
  bool _isFormControl(int node) {
    final arena = engine.arena;
    return switch (arena.tagAtom[node]) {
      Atoms.select || Atoms.textarea => true,
      Atoms.input =>
        (arena.attribute(node, Atoms.typeAttr) ?? '').trim().toLowerCase() !=
            'image',
      _ => switch (arena.atoms.resolve(arena.tagAtom[node])) {
        'meter' || 'progress' => true,
        _ => false,
      },
    };
  }

  /// Resolves the percentage margins and padding of each block item against
  /// the width of its grid area across [columns], as block layout resolves
  /// them inside it; with no [columns], against the container's
  /// [contentWidth] again, as the columns are sized.
  void _fitMetrics(
    List<_GridItem> items,
    List<_Track>? columns,
    double gap, {
    double contentWidth = 0,
  }) {
    for (final item in items) {
      if (item.textItems.isNotEmpty) continue;
      final width = switch (columns) {
        final tracks? => _span(
          tracks,
          item.column ?? 0,
          item.columnSpan,
          gap,
        ),
        null => contentWidth,
      };
      item.metrics = BoxMetrics(item.style, width, engine.units);
    }
  }

  /// The size of the area [span] tracks from [start] make, with the gaps
  /// between them and the space content distribution put there.
  double _span(List<_Track> tracks, int start, int span, double gap) {
    var total = 0.0;
    var counted = 0;
    var between = 0.0;
    for (var index = start; index < start + span; index++) {
      final track = tracks[index];
      if (track.collapsed) continue;
      total += between + track.base;
      between = track.after;
      counted++;
    }
    return total + gap * math.max(0, counted - 1);
  }

  /// The style of the grid container whose tracks are being sized, whose
  /// font `ch` in a track size is measured in; a grid inside it lays out
  /// in between and puts it back.
  ComputedStyle? _font;

  /// The grid container whose tracks are being sized, whose container its
  /// container query units measure.
  int _grid = DocumentArena.noNode;

  /// Lays out the children of the grid container [node] and returns the
  /// content height.
  double layout(
    int node,
    double contentWidth,
    double? definiteHeight,
    BoxMetrics metrics,
  ) {
    final outer = _font;
    final outerGrid = _grid;
    _font = engine.style(node);
    _grid = node;
    try {
      return _layout(node, contentWidth, definiteHeight, metrics);
    } finally {
      _font = outer;
      _grid = outerGrid;
    }
  }

  double _layout(
    int node,
    double contentWidth,
    double? definiteHeight,
    BoxMetrics metrics,
  ) {
    final style = engine.style(node);
    final fontSize = style.fontSize;
    // A subgrid takes the tracks its grid gives an axis it subgrids.
    final subgridColumns = _isSubgrid(style.rawAtom(Prop.gridTemplateColumns));
    final subgridRows = _isSubgrid(style.rawAtom(Prop.gridTemplateRows));
    final inheritedColumns = switch (subgridColumns) {
      true => _inheritedColumns[node],
      false => null,
    };
    final inheritedRows = switch (subgridRows) {
      true => _inheritedRows[node],
      false => null,
    };
    final parent = _subgridParents[node];
    final columnGap = _gapOf(
      style,
      Prop.columnGap,
      contentWidth,
      inheritedColumns,
    );
    var rowGap = _gapOf(
      style,
      Prop.rowGap,
      definiteHeight ?? 0,
      inheritedRows,
    );
    final columnTemplate = _templateOf(style.rawAtom(Prop.gridTemplateColumns));
    final rowTemplate = _templateOf(style.rawAtom(Prop.gridTemplateRows));
    final areas = _areasOf(style.rawAtom(Prop.gridTemplateAreas));
    final columns = switch (subgridColumns) {
      true => _subgridAxis(
        inheritedColumns,
        columnGap,
        metrics.marginLeft + metrics.borderLeft + metrics.paddingLeft,
        metrics.marginRight + metrics.borderRight + metrics.paddingRight,
        parent?.columnSpan ?? 1,
        parent?.columnNames ?? const [],
        _ownNames(style.rawAtom(Prop.gridTemplateColumns)),
      ),
      false => _expand(columnTemplate, contentWidth, columnGap, fontSize),
    };
    final rows = switch (subgridRows) {
      true => _subgridAxis(
        inheritedRows,
        rowGap,
        metrics.marginTop + metrics.borderTop + metrics.paddingTop,
        metrics.marginBottom + metrics.borderBottom + metrics.paddingBottom,
        parent?.rowSpan ?? 1,
        parent?.rowNames ?? const [],
        _ownNames(style.rawAtom(Prop.gridTemplateRows)),
      ),
      false => switch ((
        definiteHeight,
        rowTemplate?.autoRepeats ?? false,
      )) {
        // With no height, an auto repeat counts in its max or min height.
        (null, true) => _expandIn(
          rowTemplate,
          _repeatRoom(
            style,
            Prop.maxHeight,
            Prop.minHeight,
            metrics.extraHeight,
          ),
          rowGap,
          fontSize,
        ),
        _ => _expand(rowTemplate, definiteHeight, rowGap, fontSize),
      },
    };
    final explicitColumns = math.max(columns.defs.length, areas?.columns ?? 0);
    final explicitRows = math.max(rows.defs.length, areas?.rows ?? 0);

    final items = _collect(node, style, contentWidth);
    _resolveLines(items, areas, columns, rows, explicitColumns, explicitRows);
    // A subgridded axis has no implicit tracks: its items are clamped to it.
    void clamp() {
      if (subgridColumns) {
        _clampTo(items, columns.defs.length, isColumn: true);
      }
      if (subgridRows) _clampTo(items, rows.defs.length, isColumn: false);
    }

    clamp();
    // Lines before the explicit grid add implicit tracks ahead of it.
    final columnShift = _shiftOf(items, isColumn: true);
    final rowShift = _shiftOf(items, isColumn: false);
    _shift(items, columnShift, rowShift);
    final flowText = switch (style.rawAtom(Prop.gridAutoFlow)) {
      final atom when atom >= 0 => _text(atom).toLowerCase(),
      _ => 'row',
    };
    final (placedColumns, placedRows) = _place(
      items,
      columnShift + explicitColumns,
      rowShift + explicitRows,
      flowText.contains('column'),
      flowText.contains('dense'),
    );
    clamp();
    final columnCount = switch (subgridColumns) {
      true => columns.defs.length,
      false => placedColumns,
    };
    final rowCount = switch (subgridRows) {
      true => rows.defs.length,
      false => placedRows,
    };
    final columnTracks = _tracks(
      columns,
      _autoTrackDefs(style.rawAtom(Prop.gridAutoColumns)),
      columnCount,
      shift: columnShift,
    );
    final rowTracks = _tracks(
      rows,
      _autoTrackDefs(style.rawAtom(Prop.gridAutoRows)),
      rowCount,
      shift: rowShift,
      definite: definiteHeight != null,
    );
    _collapseEmptyFits(columnTracks, items, true);
    _collapseEmptyFits(rowTracks, items, false);
    _markSubgrids(items, columns, rows, columnShift, rowShift, areas);
    final subgrids = [
      for (final item in items)
        if (item.subgridColumns || item.subgridRows) item,
    ];
    for (final item in subgrids) {
      _subgridParents[item.node] = _SubgridParent(
        item.columnSpan,
        item.rowSpan,
        columnGap,
        rowGap,
        item.columnNames,
        item.rowNames,
      );
    }

    for (final item in items) {
      final align = _align(item, style);
      final justify = _justify(item, style);
      final replaced =
          item.textItems.isEmpty &&
          engine.measureReplaced(item.node, item.style) != null &&
          !engine.isBrokenBlockPicture(item.node, item.style) &&
          !_isFormControl(item.node);
      item
        ..stretchesWidth =
            _isStretch(justify, replaced) &&
            item.style.isAuto(Prop.width) &&
            !item.metrics.autoMarginLeft &&
            !item.metrics.autoMarginRight
        ..stretchesHeight =
            _isStretch(align, replaced) &&
            item.style.isAuto(Prop.height) &&
            !item.metrics.autoMarginTop &&
            !item.metrics.autoMarginBottom;
      item.alignsStretch = item.stretchesHeight;
      if (!replaced && item.textItems.isEmpty) {
        _stretchOneAxis(item, justify, align);
      }
    }
    // A subgrid fills the tracks it takes, whatever its alignment.
    for (final item in subgrids) {
      if (item.subgridColumns && item.style.isAuto(Prop.width)) {
        item.stretchesWidth = true;
      }
      if (item.subgridRows && item.style.isAuto(Prop.height)) {
        item
          ..stretchesHeight = true
          ..alignsStretch = true;
      }
    }
    // Gives each column subgrid the columns it spans, and has each subgrid
    // laid out again: a row subgrid then tells, without rows of this grid,
    // what its items ask of them.
    void readySubgrids() {
      for (final item in subgrids) {
        if (item.subgridColumns) {
          _inheritedColumns[item.node] = _Inherited(
            _sizesOf(columnTracks, item.column ?? 0, item.columnSpan),
            columnGap,
            _aftersOf(columnTracks, item.column ?? 0, item.columnSpan),
          );
        }
        if (item.subgridRows) _subgridRowItems.remove(item.node);
        engine.store.cacheFlags[item.node] &= ~LayoutStore.cacheValid;
      }
    }

    // Columns first: their sizes come from what the items need across.
    _sizeAxis(
      columnTracks,
      columnGap,
      contentWidth,
      _columnAxisItems(items, columnGap),
      fontSize,
      stretchAuto: _stretchesTracks(style.keywordOf(Prop.justifyContent)),
    );
    final columnAfters = inheritedColumns?.afters ?? const <double>[];
    _position(
      columnTracks,
      columnGap,
      contentWidth,
      style.keywordOf(Prop.justifyContent),
      safe: style.isSafe(Prop.justifyContent),
      afters: columnAfters,
    );
    _fitMetrics(items, columnTracks, columnGap);
    readySubgrids();

    // Then lay the items out at their column widths to learn their heights.
    // Rows that grow with their items stack down the page, so those that
    // start below what layout reaches can be estimated.
    final stacksRows =
        definiteHeight == null &&
        !subgridRows &&
        subgrids.isEmpty &&
        !rowTracks.any((track) => track.fit) &&
        items.every((item) => item.rowSpan == 1);
    final deferral = engine.deferral;
    deferral.setFlowLike(node, value: stacksRows);
    switch (stacksRows && deferral.active) {
      case true:
        _layoutRows(
          items,
          columnTracks,
          rowTracks,
          columnGap,
          rowGap,
          metrics,
          fontSize,
        );
      case false:
        for (final item in items) {
          final width = _span(
            columnTracks,
            item.column ?? 0,
            item.columnSpan,
            columnGap,
          );
          // A percentage height counts as auto while the rows are sized,
          // as in Chrome: it is of the item's grid area.
          _layoutItem(item, width, null, null);
        }
    }
    _baselineShifts(items, style);
    if (subgridRows && inheritedRows == null) {
      _recordRowItems(node, items, rowGap, metrics);
    }
    _sizeAxis(
      rowTracks,
      rowGap,
      definiteHeight,
      _rowAxisItems(items),
      fontSize,
      stretchAuto: _stretchesTracks(style.keywordOf(Prop.alignContent)),
      maximize: definiteHeight == null,
    );
    if (definiteHeight == null) {
      _fitRowsUnderMaxHeight(
        style,
        metrics,
        rowTracks,
        rowGap,
        items,
        fontSize,
      );
      _fillRowsToMinHeight(
        style,
        metrics,
        rowTracks,
        rowGap,
        items,
        fontSize,
      );
    }
    // A box whose width follows its height through its ratio asks the
    // columns again once the rows are sized, as tall as its rows, and the
    // columns and rows are sized again for it (css-grid 12.1, step 3), as
    // Chrome sizes them.
    final asked = switch (stacksRows && deferral.active) {
      true => const <_GridItem, double>{},
      false => _ratioWidths(items, rowTracks, rowGap, contentWidth),
    };
    if (asked.isNotEmpty) {
      _fitMetrics(items, null, columnGap, contentWidth: contentWidth);
      _sizeAxis(
        columnTracks,
        columnGap,
        contentWidth,
        _columnAxisItems(items, columnGap, asked),
        fontSize,
        stretchAuto: _stretchesTracks(style.keywordOf(Prop.justifyContent)),
      );
      _position(
        columnTracks,
        columnGap,
        contentWidth,
        style.keywordOf(Prop.justifyContent),
        afters: columnAfters,
      );
      _fitMetrics(items, columnTracks, columnGap);
      readySubgrids();
      for (final item in items) {
        final width = _span(
          columnTracks,
          item.column ?? 0,
          item.columnSpan,
          columnGap,
        );
        _layoutItem(item, width, null, null);
      }
      _baselineShifts(items, style);
      _sizeAxis(
        rowTracks,
        rowGap,
        definiteHeight,
        _rowAxisItems(items),
        fontSize,
        stretchAuto: _stretchesTracks(style.keywordOf(Prop.alignContent)),
        maximize: definiteHeight == null,
      );
      if (definiteHeight == null) {
        _fitRowsUnderMaxHeight(
          style,
          metrics,
          rowTracks,
          rowGap,
          items,
          fontSize,
        );
        _fillRowsToMinHeight(
          style,
          metrics,
          rowTracks,
          rowGap,
          items,
          fontSize,
        );
      }
    }
    final rowsUsed = _position(
      rowTracks,
      rowGap,
      definiteHeight,
      style.keywordOf(Prop.alignContent),
      safe: style.isSafe(Prop.alignContent),
      afters: inheritedRows?.afters ?? const [],
    );
    // Rows sized as auto for want of a height to take their percentages of
    // are sized again for the height that gave the grid, which it keeps,
    // their percentages and the row gap's taken of it (css-grid-1, 7.2.1),
    // as Chrome lays them out.
    final autoRows = _autoTrackDefs(style.rawAtom(Prop.gridAutoRows));
    final percentRows =
        style.percentOf(Prop.rowGap) != 0 ||
        rows.defs.any(_hasPercent) ||
        autoRows.any(_hasPercent);
    if (definiteHeight == null && percentRows) {
      rowGap = style.lengthOf(Prop.rowGap, rowsUsed);
      final resolved = _tracks(
        rows,
        autoRows,
        rowTracks.length,
        shift: rowShift,
      );
      _collapseEmptyFits(resolved, items, false);
      _sizeAxis(
        resolved,
        rowGap,
        rowsUsed,
        _rowAxisItems(items),
        fontSize,
        stretchAuto: _stretchesTracks(style.keywordOf(Prop.alignContent)),
      );
      _position(
        resolved,
        rowGap,
        rowsUsed,
        style.keywordOf(Prop.alignContent),
        safe: style.isSafe(Prop.alignContent),
      );
      for (var index = 0; index < resolved.length; index++) {
        rowTracks[index]
          ..base = resolved[index].base
          ..position = resolved[index].position
          ..after = resolved[index].after;
      }
    }

    // Finally place every item in its area, stretching where asked. Right
    // to left, the columns run from the right edge of the content box.
    final rightToLeft = style.keywordOf(Prop.direction) == Kw.rtl;
    final paint = <int>[];
    final runs = <InlineRun>[];
    for (final item in items) {
      final column = item.column ?? 0;
      final row = item.row ?? 0;
      final areaWidth = _span(columnTracks, column, item.columnSpan, columnGap);
      final areaHeight = _span(rowTracks, row, item.rowSpan, rowGap);
      final natural = item.height + item.marginTop + item.metrics.marginBottom;
      // An item already as tall as its area is stretched to it all the
      // same when what it holds reads a percentage of its height: the
      // stretch makes that height definite, as Chrome lays it out again.
      final percentBelow =
          engine.store.heightFlags[item.node] &
              LayoutStore.heightPercentBelow !=
          0;
      final restretch =
          item.stretchesHeight &&
          item.textItems.isEmpty &&
          !item.estimated &&
          ((areaHeight - natural).abs() > 0.01 || percentBelow);
      final percentHeight =
          item.textItems.isEmpty &&
          item.style.kindOf(Prop.height) == ValueKind.length &&
          item.style.percentOf(Prop.height) != 0;
      if (item.subgridRows) {
        // A row subgrid is laid out again on the rows it spans.
        _inheritedRows[item.node] = _Inherited(
          _sizesOf(rowTracks, row, item.rowSpan),
          rowGap,
          _aftersOf(rowTracks, row, item.rowSpan),
        );
        engine.store.cacheFlags[item.node] &= ~LayoutStore.cacheValid;
        _layoutItem(item, areaWidth, areaHeight, areaHeight);
        _inheritedRows.remove(item.node);
      } else if (_layoutThroughRatio(item, areaWidth, areaHeight)) {
        // Sized from its area's height, across through its ratio.
      } else if (restretch &&
          !_resize(item, areaWidth, areaHeight, areaHeight)) {
        _layoutItem(item, areaWidth, areaHeight, areaHeight);
      } else if (percentHeight && !item.estimated) {
        _layoutItem(item, areaWidth, null, areaHeight);
      }
      final columnPosition = switch (rightToLeft) {
        true => contentWidth - columnTracks[column].position - areaWidth,
        false => columnTracks[column].position,
      };
      _placeItem(
        item,
        style,
        metrics,
        columnPosition,
        rowTracks[row].position,
        areaWidth,
        areaHeight,
        rightToLeft: rightToLeft,
      );
      switch (item.run) {
        case final run?:
          paint.add(-1 - runs.length);
          runs.add(run);
        case null:
          if (item.textItems.isEmpty) paint.add(item.node);
      }
    }
    switch (paint.isEmpty) {
      case true:
        engine.store.paintItems.remove(node);
      case false:
        engine.store.paintItems[node] = paint;
    }
    switch (runs.isEmpty) {
      case true:
        engine.store.runs.remove(node);
      case false:
        engine.store.runs[node] = runs;
    }
    engine.store.gridTracks[node] = GridTracks(
      columns: [
        for (final track in columnTracks)
          switch (track.collapsed) {
            true => 0.0,
            false => track.size,
          },
      ],
      rows: [
        for (final track in rowTracks)
          switch (track.collapsed) {
            true => 0.0,
            false => track.size,
          },
      ],
      columnNames: [
        for (var index = 0; index < columnShift; index++) const <String>[],
        ...columns.names,
      ],
      rowNames: [
        for (var index = 0; index < rowShift; index++) const <String>[],
        ...rows.names,
      ],
      columnPositions: [for (final track in columnTracks) track.position],
      rowPositions: [for (final track in rowTracks) track.position],
      explicitColumns: explicitColumns,
      explicitRows: explicitRows,
      columnShift: columnShift,
      rowShift: rowShift,
    );
    _recordBaseline(node, items, metrics);
    for (final item in subgrids) {
      _inheritedColumns.remove(item.node);
      _subgridParents.remove(item.node);
      _subgridRowItems.remove(item.node);
    }
    return definiteHeight ?? rowsUsed;
  }

  /// Records the baseline of the grid container [node]: that of its first
  /// item in grid order, the first across the first row that holds one,
  /// or the bottom edge of that item when it has no line, as the grid spec
  /// and Chrome take it. A grid with no item has none.
  void _recordBaseline(int node, List<_GridItem> items, BoxMetrics metrics) {
    final store = engine.store;
    store.baseline[node] = double.nan;
    _GridItem? first;
    for (final item in items) {
      final row = item.row ?? 0;
      final column = item.column ?? 0;
      final earlier = switch (first) {
        null => true,
        final chosen =>
          row < (chosen.row ?? 0) ||
              (row == (chosen.row ?? 0) && column < (chosen.column ?? 0)),
      };
      if (earlier) first = item;
    }
    if (first == null) return;
    if (first.run case final run?) {
      final inRun = switch (run.baseline.isNaN) {
        true => run.height,
        false => run.baseline,
      };
      store.baseline[node] = run.y - metrics.contentTop + inRun;
      return;
    }
    // An anonymous item with no line, as the empty text a `::before`
    // generates, synthesizes its baseline from its bottom edge.
    if (first.textItems.isNotEmpty) {
      store.baseline[node] =
          first.emptyTop - metrics.contentTop + first.emptyHeight;
      return;
    }
    final own = store.baseline[first.node];
    final inItem = switch (own.isNaN) {
      true => engine.height(first.node),
      false => own,
    };
    store.baseline[node] = engine.y(first.node) - metrics.contentTop + inItem;
  }

  /// Whether auto tracks share the room left, which only `normal` and
  /// `stretch` ask for: any other alignment, `start` among them, leaves it.
  bool _stretchesTracks(int content) =>
      content == Kw.normal || content == Kw.stretch;

  void _collapseEmptyFits(
    List<_Track> tracks,
    List<_GridItem> items,
    bool isColumn,
  ) {
    if (!tracks.any((track) => track.fit)) return;
    for (final item in items) {
      final start = switch (isColumn) {
        true => item.column ?? 0,
        false => item.row ?? 0,
      };
      final span = switch (isColumn) {
        true => item.columnSpan,
        false => item.rowSpan,
      };
      for (
        var index = start;
        index < start + span && index < tracks.length;
        index++
      ) {
        tracks[index].used = true;
      }
    }
    for (final track in tracks) {
      if (track.fit && !track.used) track.collapsed = true;
    }
  }

  /// Lays out the items row by row, estimating the rows that start below
  /// what layout reaches. A row's top is worked out from the rows above it,
  /// never below where it ends up.
  void _layoutRows(
    List<_GridItem> items,
    List<_Track> columnTracks,
    List<_Track> rowTracks,
    double columnGap,
    double rowGap,
    BoxMetrics metrics,
    double fontSize,
  ) {
    final deferral = engine.deferral;
    final flowY = deferral.flowY;
    final byRow = [for (final _ in rowTracks) <_GridItem>[]];
    for (final item in items) {
      byRow[(item.row ?? 0).clamp(0, byRow.length - 1)].add(item);
    }
    var rowTop = flowY + metrics.contentTop;
    for (var row = 0; row < byRow.length; row++) {
      final inRow = byRow[row];
      var rise = 0.0;
      for (final item in inRow) {
        rise = math.min(rise, item.metrics.marginTop);
      }
      final estimates = deferral.mayEstimateAt(rowTop + rise);
      var tallest = 0.0;
      for (final item in inRow) {
        final width = _span(
          columnTracks,
          item.column ?? 0,
          item.columnSpan,
          columnGap,
        );
        final estimated =
            estimates && item.textItems.isEmpty && _estimate(item, width);
        if (!estimated) {
          deferral.flowY = rowTop + math.min(0.0, item.metrics.marginTop);
          _layoutItem(item, width, null, null);
        }
        tallest = math.max(
          tallest,
          item.height + item.marginTop + item.metrics.marginBottom,
        );
      }
      rowTop += _rowFloor(rowTracks[row].def, tallest, fontSize) + rowGap;
    }
    deferral.flowY = flowY;
  }

  /// The least height a row of a grid that grows with its rows can end up
  /// with, when its tallest item asks for [tallest].
  double _rowFloor(_TrackDef def, double tallest, double fontSize) {
    if (def.fitContent) return 0;
    final grows = switch (def.max.kind) {
      _Size.length => math.min(tallest, _px(def.max, null, fontSize)),
      _Size.auto || _Size.minContent || _Size.maxContent => tallest,
      _Size.fr => 0.0,
    };
    final least = switch (def.min.kind) {
      _Size.length => _px(def.min, null, fontSize),
      _ => 0.0,
    };
    return math.max(0.0, math.max(grows, least));
  }

  bool _estimate(_GridItem item, double width) {
    final metrics = item.metrics;
    final node = item.node;
    final estimated = engine.deferral.estimate(
      node,
      item.style,
      width,
      switch (item.stretchesWidth) {
        true => math.max(0.0, width - metrics.marginWidth),
        false => null,
      },
    );
    if (!estimated) return false;
    final store = engine.store;
    item
      ..estimated = true
      ..width = engine.width(node)
      ..height = engine.height(node)
      ..marginLeft = store.marginLeft[node]
      ..marginTop = store.marginTop[node];
    return true;
  }

  /// Stretches [item] to an area [height] tall without laying its content
  /// out again, when nothing inside moves with its height. Returns whether
  /// it did.
  bool _resize(
    _GridItem item,
    double width,
    double height,
    double? containerHeight,
  ) {
    final metrics = item.metrics;
    final node = item.node;
    final resized = engine.block.resizeHeight(
      node,
      width,
      forcedWidth: switch (item.stretchesWidth) {
        true => BoxMetrics.clampWidth(
          item.style,
          math.max(0.0, width - metrics.marginWidth),
          width,
          engine.units,
        ),
        false => null,
      },
      containingHeight: switch (item.style.kindOf(Prop.height) ==
          ValueKind.length) {
        true => containerHeight,
        false => null,
      },
      shrinkToFit: !item.stretchesWidth,
      forcedHeight: BoxMetrics.clampHeight(
        item.style,
        math.max(0.0, height - metrics.marginTop - metrics.marginBottom),
        containerHeight,
        engine.units,
      ),
    );
    if (!resized) return false;
    item.height = engine.height(node);
    return true;
  }

  /// Works out the [_GridItem.baselineShift] of each item aligned by
  /// `baseline`, among those in the row it starts in, or by `last
  /// baseline`, among those in the row it ends in (css-align-3, 9.3): an
  /// item with no baseline has one synthesized from its border box's
  /// bottom edge; one with an auto margin down its row is left out.
  void _baselineShifts(List<_GridItem> items, ComputedStyle container) {
    final ascents = <int, double>{};
    final descents = <int, double>{};
    final aligned = <_GridItem, int>{};
    for (final item in items) {
      item.baselineShift = 0;
      if (item.metrics.autoMarginTop || item.metrics.autoMarginBottom) {
        continue;
      }
      final alignment = _align(item, container);
      switch (alignment) {
        case Kw.baseline:
          final row = item.row ?? 0;
          final ascent = item.marginTop + _baselineOf(item, last: false);
          ascents[row] = math.max(ascents[row] ?? 0, ascent);
        case Kw.lastBaseline:
          final row = (item.row ?? 0) + item.rowSpan - 1;
          final descent =
              item.height -
              _baselineOf(item, last: true) +
              item.metrics.marginBottom;
          descents[row] = math.max(descents[row] ?? 0, descent);
        default:
          continue;
      }
      aligned[item] = alignment;
    }
    aligned.forEach((item, alignment) {
      item.baselineShift = switch (alignment) {
        Kw.baseline =>
          (ascents[item.row ?? 0] ?? 0) -
              item.marginTop -
              _baselineOf(item, last: false),
        _ =>
          (descents[(item.row ?? 0) + item.rowSpan - 1] ?? 0) -
              (item.height -
                  _baselineOf(item, last: true) +
                  item.metrics.marginBottom),
      };
    });
  }

  /// The first or [last] baseline of [item] from its border box's top, or
  /// its bottom edge when it has none.
  double _baselineOf(_GridItem item, {required bool last}) {
    final own = switch ((item.run, item.textItems.isNotEmpty, last)) {
      (final run?, _, false) => run.baseline,
      (final run?, _, true) => run.lastBaseline,
      (null, true, _) => double.nan,
      (null, false, false) => engine.store.baseline[item.node],
      (null, false, true) => engine.store.lastBaseline[item.node],
    };
    return switch (own.isNaN || item.estimated) {
      true => item.height,
      false => own,
    };
  }

  /// Lays out [item] when it has an aspect ratio and is stretched down its
  /// area but not across it: as tall as the area of [areaHeight] less its
  /// margins, as wide as that height makes it through the ratio within its
  /// min-width and max-width, and as tall again as that width makes it, as
  /// Chrome sizes it. Returns whether it did.
  bool _layoutThroughRatio(
    _GridItem item,
    double areaWidth,
    double areaHeight,
  ) {
    if (!item.stretchesHeight || item.stretchesWidth) return false;
    if (item.textItems.isNotEmpty || item.estimated) return false;
    final style = item.style;
    if (!style.isAuto(Prop.width)) return false;
    final ratio = engine.block.aspectRatio(style);
    if (ratio == null || ratio <= 0) return false;
    final metrics = item.metrics;
    final height = math.max(
      0.0,
      areaHeight - metrics.marginTop - metrics.marginBottom,
    );
    final extraWidth = metrics.extraWidth;
    final extraHeight = metrics.extraHeight;
    final width = BoxMetrics.clampWidth(
      style,
      switch (style.sizesBorderBox) {
        true => height * ratio,
        false => math.max(0.0, height - extraHeight) * ratio + extraWidth,
      },
      areaWidth,
      engine.units,
    );
    final fitted = switch (style.sizesBorderBox) {
      true => width / ratio,
      false => math.max(0.0, width - extraWidth) / ratio + extraHeight,
    };
    engine.block.layout(
      item.node,
      areaWidth,
      forcedWidth: width,
      forcedHeight: fitted,
      shrinkToFit: false,
      bfcRoot: true,
      memo: true,
    );
    final store = engine.store;
    item
      ..width = engine.width(item.node)
      ..height = engine.height(item.node)
      ..marginLeft = store.marginLeft[item.node]
      ..marginTop = store.marginTop[item.node];
    return true;
  }

  /// Lays out [item] for an area [width] wide, and [height] tall when it is
  /// being stretched.
  void _layoutItem(
    _GridItem item,
    double width,
    double? height,
    double? containerHeight,
  ) {
    final metrics = item.metrics;
    if (item.textItems.isNotEmpty) {
      final available = switch (item.stretchesWidth) {
        true => width,
        false => math.min(width, _maxContentOf(item)),
      };
      final run = engine.inline.layoutRun(
        engine.arena.flatParent(item.node),
        item.textItems,
        available,
      );
      item
        ..run = run
        ..width = available
        ..height = run?.height ?? 0
        ..marginLeft = 0
        ..marginTop = 0;
      return;
    }
    final forcedWidth = switch (item.stretchesWidth) {
      true => BoxMetrics.clampWidth(
        item.style,
        math.max(0.0, width - metrics.marginWidth),
        width,
        engine.units,
      ),
      false => null,
    };
    final forcedHeight = switch ((height, item.stretchesHeight)) {
      (final value?, true) => BoxMetrics.clampHeight(
        item.style,
        math.max(0.0, value - metrics.marginTop - metrics.marginBottom),
        containerHeight,
        engine.units,
      ),
      _ => null,
    };
    engine.block.layout(
      item.node,
      width,
      forcedWidth: forcedWidth,
      forcedHeight: forcedHeight,
      containingHeight: switch (item.style.kindOf(Prop.height) ==
          ValueKind.length) {
        true => containerHeight,
        false => null,
      },
      shrinkToFit: !item.stretchesWidth,
      bfcRoot: true,
      memo: true,
    );
    final store = engine.store;
    item
      ..width = engine.width(item.node)
      ..height = engine.height(item.node)
      ..marginLeft = store.marginLeft[item.node]
      ..marginTop = store.marginTop[item.node];
  }

  void _placeItem(
    _GridItem item,
    ComputedStyle container,
    BoxMetrics metrics,
    double columnPosition,
    double rowPosition,
    double areaWidth,
    double areaHeight, {
    bool rightToLeft = false,
  }) {
    final store = engine.store;
    final node = item.node;
    final isText = item.textItems.isNotEmpty;
    final outerWidth = switch (isText) {
      true => item.width,
      false => item.width + item.marginLeft + store.marginRight[node],
    };
    final outerHeight = switch (isText) {
      true => item.height,
      false => item.height + item.marginTop + store.marginBottom[node],
    };
    var x = 0.0;
    var y = 0.0;
    final freeWidth = areaWidth - outerWidth;
    final freeHeight = areaHeight - outerHeight;
    final box = item.metrics;
    if (box.autoMarginLeft || box.autoMarginRight) {
      if (freeWidth > 0) {
        x = switch ((box.autoMarginLeft, box.autoMarginRight)) {
          (true, true) => freeWidth / 2,
          (true, false) => freeWidth,
          _ => 0,
        };
      }
    } else if (!item.stretchesWidth) {
      x = switch ((_justify(item, container), rightToLeft)) {
        (Kw.center, _) => freeWidth / 2,
        (Kw.right, _) => freeWidth,
        (Kw.left, _) => 0,
        (Kw.end || Kw.flexEnd || Kw.selfEnd, final reversed) =>
          switch (reversed) {
            true => 0,
            false => freeWidth,
          },
        (_, true) => freeWidth,
        _ => 0,
      };
    }
    if (box.autoMarginTop || box.autoMarginBottom) {
      if (freeHeight > 0) {
        y = switch ((box.autoMarginTop, box.autoMarginBottom)) {
          (true, true) => freeHeight / 2,
          (true, false) => freeHeight,
          _ => 0,
        };
      }
    } else if (!item.stretchesHeight) {
      y = switch (_align(item, container)) {
        Kw.center => freeHeight / 2,
        Kw.end || Kw.flexEnd || Kw.selfEnd => freeHeight,
        Kw.baseline => item.baselineShift,
        Kw.lastBaseline => freeHeight - item.baselineShift,
        _ => 0,
      };
    }
    // An item larger than its area overflows it as it is aligned, not kept
    // at its start: the overflow is not safe unless asked, as in Chrome.
    final safeX =
        freeWidth < 0 &&
        _isSafe(item, container, Prop.justifySelf, Prop.justifyItems);
    final safeY =
        freeHeight < 0 &&
        _isSafe(item, container, Prop.alignSelf, Prop.alignItems);
    if (safeX) {
      x = switch (rightToLeft) {
        true => freeWidth,
        false => 0.0,
      };
    }
    if (safeY) y = 0;
    final left = metrics.contentLeft + columnPosition + x + item.marginLeft;
    final top = metrics.contentTop + rowPosition + y + item.marginTop;
    if (item.run case final run?) {
      run.x = left - run.glyphShift;
      run.y = top;
      engine.inline.placeRun(run);
      return;
    }
    if (isText) {
      item
        ..emptyTop = top
        ..emptyHeight = switch (item.stretchesHeight) {
          true => areaHeight,
          false => 0.0,
        };
      return;
    }
    engine.setPosition(node, left, top);
  }

  // ───────────── intrinsic sizes ─────────────

  /// Min-content and max-content widths of the grid container [node].
  (double, double) intrinsic(int node) {
    final outer = _font;
    final outerGrid = _grid;
    _font = engine.style(node);
    _grid = node;
    try {
      return _intrinsic(node);
    } finally {
      _font = outer;
      _grid = outerGrid;
    }
  }

  (double, double) _intrinsic(int node) {
    final style = engine.style(node);
    final fontSize = style.fontSize;
    final columnGap = style.lengthOf(Prop.columnGap, 0);
    final columnTemplate = _templateOf(style.rawAtom(Prop.gridTemplateColumns));
    final rowTemplate = _templateOf(style.rawAtom(Prop.gridTemplateRows));
    final areas = _areasOf(style.rawAtom(Prop.gridTemplateAreas));
    // A subgridded axis has as many tracks as the subgrid spans.
    final parent = _subgridParents[node];
    final subgridColumns = _isSubgrid(style.rawAtom(Prop.gridTemplateColumns));
    final subgridRows = _isSubgrid(style.rawAtom(Prop.gridTemplateRows));
    final columns = switch (subgridColumns) {
      true => _subgridAxis(
        null,
        0,
        0,
        0,
        parent?.columnSpan ?? 1,
        parent?.columnNames ?? const [],
        _ownNames(style.rawAtom(Prop.gridTemplateColumns)),
      ),
      // An auto repeat counts in the grid's max or min width.
      false => switch (columnTemplate?.autoRepeats ?? false) {
        true => _expandIn(
          columnTemplate,
          _repeatRoom(
            style,
            Prop.maxWidth,
            Prop.minWidth,
            BoxMetrics(style, 0, engine.units).extraWidth,
          ),
          columnGap,
          fontSize,
        ),
        false => _expand(columnTemplate, null, columnGap, fontSize),
      },
    };
    final rows = switch (subgridRows) {
      true => _subgridAxis(
        null,
        0,
        0,
        0,
        parent?.rowSpan ?? 1,
        parent?.rowNames ?? const [],
        _ownNames(style.rawAtom(Prop.gridTemplateRows)),
      ),
      // An auto repeat counts in the grid's height, else its max or min
      // height, as its layout counts it.
      false => switch (rowTemplate?.autoRepeats ?? false) {
        true => _expandIn(rowTemplate, _rowRoom(style), 0, fontSize),
        false => _expand(rowTemplate, null, 0, fontSize),
      },
    };
    final explicitColumns = math.max(columns.defs.length, areas?.columns ?? 0);
    final explicitRows = math.max(rows.defs.length, areas?.rows ?? 0);
    final items = _collect(node, style, 0);
    if (items.isEmpty) return (0, 0);
    _resolveLines(items, areas, columns, rows, explicitColumns, explicitRows);
    void clamp() {
      if (subgridColumns) {
        _clampTo(items, columns.defs.length, isColumn: true);
      }
      if (subgridRows) _clampTo(items, rows.defs.length, isColumn: false);
    }

    clamp();
    final columnShift = _shiftOf(items, isColumn: true);
    final rowShift = _shiftOf(items, isColumn: false);
    _shift(items, columnShift, rowShift);
    final flowText = switch (style.rawAtom(Prop.gridAutoFlow)) {
      final atom when atom >= 0 => _text(atom).toLowerCase(),
      _ => 'row',
    };
    final (placedColumns, _) = _place(
      items,
      columnShift + explicitColumns,
      rowShift + explicitRows,
      flowText.contains('column'),
      flowText.contains('dense'),
    );
    clamp();
    final columnCount = switch (subgridColumns) {
      true => columns.defs.length,
      false => placedColumns,
    };
    _markSubgrids(items, columns, rows, columnShift, rowShift, areas);
    final axisItems = _columnAxisItems(items, columnGap);
    final autoColumns = _autoTrackDefs(style.rawAtom(Prop.gridAutoColumns));
    double total({required bool maximize}) {
      final tracks = _tracks(
        columns,
        autoColumns,
        columnCount,
        shift: columnShift,
        definite: false,
      );
      // Empty auto-fit tracks collapse, gaps and all, as in layout.
      _collapseEmptyFits(tracks, items, true);
      _sizeAxis(
        tracks,
        columnGap,
        null,
        axisItems,
        fontSize,
        stretchAuto: false,
        maximize: maximize,
        maxContent: maximize,
      );
      var active = 0;
      var sum = 0.0;
      for (final track in tracks) {
        if (track.collapsed) continue;
        active++;
        sum += track.base;
      }
      return sum + columnGap * math.max(0, active - 1);
    }

    return (total(maximize: false), total(maximize: true));
  }
}
