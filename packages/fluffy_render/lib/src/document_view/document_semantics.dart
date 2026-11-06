import 'dart:ui' as ui;

import 'package:fluffy_render/src/document_view/document_outline.dart';
import 'package:flutter/rendering.dart';

/// The semantics nodes of a document view: one per paragraph, picture and
/// link, the widgets' own nodes among them, grouped [groupSize] at a time
/// under nodes that hold them.
///
/// The groups keep a scroll cheap: a scroll moves the page's node, and
/// what it lists and sends again is its few groups, not every paragraph
/// and widget on the page. The nodes are kept between builds, so one that
/// did not change is not sent again.
final class DocumentSemantics {
  DocumentSemantics({required this.reveal, required this.onLink});

  /// Brings [rect], in the page's frame, into view.
  final void Function(ui.Rect rect) reveal;

  /// Follows a link, `null` when links are not followed.
  final void Function(String href)? Function() onLink;

  /// How many entries of the outline one group holds.
  static const groupSize = 32;

  DocumentOutline _outline = DocumentOutline.empty;

  /// The outline the nodes read, the page's last layout.
  DocumentOutline get outline => _outline;

  /// Whether the outline must be read again before the next build.
  bool stale = true;

  set outline(DocumentOutline value) {
    _outline = value;
    stale = false;
    _built = false;
  }

  /// Whether the nodes of the entries were made from [outline].
  var _built = false;

  /// The entries the nodes were last made from: a node whose entry is the
  /// same is kept as it is.
  List<OutlineEntry> _builtEntries = const [];
  ui.TextDirection? _builtDirection;

  /// One node, or a node of parts, per entry; `null` for a widget's entry.
  final List<SemanticsNode?> _entryNodes = [];

  /// The nodes standing in for widgets whose own nodes are not built, by
  /// widget index.
  final Map<int, SemanticsNode> _stand = {};
  final List<List<SemanticsNode>> _partNodes = [];
  final List<SemanticsNode> _groups = [];
  final List<List<SemanticsNode>> _groupChildren = [];

  /// The widgets' entries of the outline.
  List<OutlineSlot> _slotEntries = const [];

  /// The widgets of each group, and whether it is to be made again at the
  /// next build: a group none of whose widgets has its own semantics, then
  /// or now, does not change between builds of the same outline.
  final List<List<int>> _groupSlots = [];
  final List<bool> _groupLive = [];

  /// Builds [node], the page's, from [config] and [children], the nodes of
  /// the widgets whose own semantics are built; [slotsBuilt] tells which
  /// those are.
  void assemble(
    SemanticsNode node,
    SemanticsConfiguration config,
    Iterable<SemanticsNode> children,
    bool Function(int slot) slotsBuilt,
    ui.TextDirection textDirection,
  ) {
    final entries = _outline.entries;
    if (!_built) _buildEntries(entries, textDirection);
    final bySlot = _childrenBySlot(children, slotsBuilt);
    final groupCount = (entries.length + groupSize - 1) ~/ groupSize;
    while (_groups.length > groupCount) {
      _groups.removeLast();
      _groupChildren.removeLast();
      _groupSlots.removeLast();
      _groupLive.removeLast();
    }
    for (var group = 0; group < groupCount; group++) {
      final settled =
          group < _groups.length &&
          !_groupLive[group] &&
          !_groupSlots[group].any(slotsBuilt);
      if (settled) continue;
      final from = group * groupSize;
      final to = switch (from + groupSize < entries.length) {
        true => from + groupSize,
        false => entries.length,
      };
      final members = <SemanticsNode>[];
      var rect = entries[from].rect;
      final groupSlots = <int>[];
      var live = false;
      for (var index = from; index < to; index++) {
        final entry = entries[index];
        rect = rect.expandToInclude(entry.rect);
        if (entry is OutlineSlot) {
          groupSlots.add(entry.slot);
          final own = bySlot[entry.slot];
          if (own != null) {
            live = true;
            members.addAll(own);
            continue;
          }
          if (slotsBuilt(entry.slot)) {
            live = true;
            continue;
          }
          if (_standIn(entry, textDirection) case final standIn?
              when !standIn.isInvisible) {
            members.add(standIn);
          }
          continue;
        }
        if (_entryNodes[index] case final entryNode?
            when !entryNode.isInvisible) {
          members.add(entryNode);
        }
      }
      if (group == _groups.length) {
        _groups.add(SemanticsNode());
        _groupChildren.add(const []);
        _groupSlots.add(groupSlots);
        _groupLive.add(live);
      }
      _groupSlots[group] = groupSlots;
      _groupLive[group] = live;
      final groupNode = _groups[group];
      groupNode.rect = rect;
      if (_sameNodes(_groupChildren[group], members)) continue;
      _groupChildren[group] = members;
      groupNode.updateWith(config: null, childrenInInversePaintOrder: members);
    }
    _stand.removeWhere((slot, _) => slotsBuilt(slot));
    node.updateWith(
      config: config,
      childrenInInversePaintOrder: List.of(_groups),
    );
  }

  static bool _sameNodes(List<SemanticsNode> a, List<SemanticsNode> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (!identical(a[index], b[index])) return false;
    }
    return true;
  }

  /// The widgets' nodes by widget: each node goes to the widget whose box
  /// holds its middle, or the nearest one.
  Map<int, List<SemanticsNode>> _childrenBySlot(
    Iterable<SemanticsNode> children,
    bool Function(int slot) slotsBuilt,
  ) {
    final bySlot = <int, List<SemanticsNode>>{};
    if (children.isEmpty) return bySlot;
    final slots = [
      for (final entry in _slotEntries)
        if (slotsBuilt(entry.slot)) entry,
    ];
    if (slots.isEmpty) return bySlot;
    for (final child in children) {
      final rect = switch (child.transform) {
        final transform? => MatrixUtils.transformRect(transform, child.rect),
        null => child.rect,
      };
      final middle = rect.center;
      OutlineSlot? best;
      var bestDistance = double.infinity;
      for (final slot in slots) {
        final distance = _distance(slot.rect, middle);
        if (distance >= bestDistance) continue;
        bestDistance = distance;
        best = slot;
        if (distance == 0) break;
      }
      if (best == null) continue;
      (bySlot[best.slot] ??= []).add(child);
    }
    return bySlot;
  }

  static double _distance(ui.Rect rect, ui.Offset point) {
    final dx = switch (point.dx) {
      final x when x < rect.left => rect.left - x,
      final x when x > rect.right => x - rect.right,
      _ => 0.0,
    };
    final dy = switch (point.dy) {
      final y when y < rect.top => rect.top - y,
      final y when y > rect.bottom => y - rect.bottom,
      _ => 0.0,
    };
    return dx + dy;
  }

  void _buildEntries(List<OutlineEntry> entries, ui.TextDirection direction) {
    _built = true;
    if (direction != _builtDirection) _builtEntries = const [];
    _slotEntries = entries.whereType<OutlineSlot>().toList();
    _groupLive.fillRange(0, _groupLive.length, true);
    while (_entryNodes.length > entries.length) {
      _entryNodes.removeLast();
      _partNodes.removeLast();
    }
    for (var index = 0; index < entries.length; index++) {
      if (index == _entryNodes.length) {
        _entryNodes.add(null);
        _partNodes.add([]);
      }
      final entry = entries[index];
      final same =
          index < _builtEntries.length &&
          identical(entry, _builtEntries[index]) &&
          (entry is OutlineSlot || _entryNodes[index] != null);
      if (same) continue;
      switch (entry) {
        case OutlineSlot():
          _entryNodes[index] = null;
        case OutlineImage(:final alt, :final rect):
          final node = _entryNodes[index] ??= _node(rect);
          node.rect = rect;
          node.updateWith(
            config: SemanticsConfiguration()
              ..label = alt
              ..isImage = true
              ..textDirection = direction,
          );
        case OutlineParagraph(:final parts, :final rect, :final headingLevel):
          final node = _entryNodes[index] ??= _node(rect);
          node.rect = rect;
          _buildParagraph(node, index, parts, headingLevel, direction);
      }
    }
    _builtEntries = entries;
    _builtDirection = direction;
    _stand.removeWhere((slot, _) => slot >= _slotEntries.length);
  }

  void _buildParagraph(
    SemanticsNode node,
    int index,
    List<OutlinePart> parts,
    int headingLevel,
    ui.TextDirection direction,
  ) {
    final partNodes = _partNodes[index];
    final single = parts.length == 1 && parts.first.href == null;
    if (single) {
      partNodes.clear();
      node.updateWith(
        config: _partConfig(parts.first, headingLevel, direction),
        childrenInInversePaintOrder: const [],
      );
      return;
    }
    while (partNodes.length > parts.length) {
      partNodes.removeLast();
    }
    for (var part = 0; part < parts.length; part++) {
      if (part == partNodes.length) partNodes.add(_node(parts[part].rect));
      final partNode = partNodes[part];
      partNode.rect = parts[part].rect;
      partNode.updateWith(
        config: _partConfig(parts[part], headingLevel, direction)
          ..sortKey = OrdinalSortKey(part.toDouble()),
      );
    }
    node.updateWith(
      config: SemanticsConfiguration()..textDirection = direction,
      childrenInInversePaintOrder: [
        for (final partNode in partNodes)
          if (!partNode.isInvisible) partNode,
      ],
    );
  }

  SemanticsConfiguration _partConfig(
    OutlinePart part,
    int headingLevel,
    ui.TextDirection direction,
  ) {
    final config = SemanticsConfiguration()
      ..label = part.text
      ..textDirection = direction;
    if (headingLevel > 0) {
      config
        ..isHeader = true
        ..headingLevel = headingLevel;
    }
    final href = part.href;
    if (href == null) return config;
    config
      ..isLink = true
      ..linkUrl = Uri.tryParse(href);
    if (onLink() != null) {
      config.onTap = () => onLink()?.call(href);
    }
    return config;
  }

  SemanticsNode? _standIn(OutlineSlot entry, ui.TextDirection direction) {
    if (entry.text.isEmpty) return null;
    final existing = _stand[entry.slot];
    final current =
        existing != null &&
        existing.label == entry.text &&
        existing.rect == entry.rect;
    if (current) return existing;
    final node = _stand[entry.slot] ??= _node(entry.rect);
    node
      ..rect = entry.rect
      ..updateWith(
        config: SemanticsConfiguration()
          ..label = entry.text
          ..isHidden = true
          ..textDirection = direction,
      );
    return node;
  }

  SemanticsNode _node(ui.Rect rect) {
    late final SemanticsNode node;
    node = SemanticsNode(showOnScreen: () => reveal(node.rect))..rect = rect;
    return node;
  }
}
