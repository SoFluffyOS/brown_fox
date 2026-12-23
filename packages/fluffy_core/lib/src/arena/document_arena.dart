import 'dart:typed_data';

import 'package:fluffy_core/src/arena/arena_lanes.dart';
import 'package:fluffy_core/src/arena/control_state.dart';
import 'package:fluffy_core/src/arena/descendant_walk.dart';
import 'package:fluffy_core/src/arena/internals_state.dart';
import 'package:fluffy_core/src/arena/shadow_tree.dart';
import 'package:fluffy_core/src/arena/style_invalidation.dart';
import 'package:fluffy_core/src/arena/top_layer.dart';
import 'package:fluffy_core/src/atoms/atoms.dart';
import 'package:fluffy_core/src/budget/budget.dart';
import 'package:fluffy_core/src/events/pointer_registry.dart';
import 'package:fluffy_core/src/flags/flags.dart';
import 'package:fluffy_core/src/source/source.dart';
import 'package:fluffy_core/src/text/text.dart';

/// The whole document as parallel typed arrays, one slot per node. A node is
/// an `int` index; nothing is allocated per node, and [reset] recycles the
/// lanes in O(1).
///
/// Nodes made by the parser are laid out in pre-order, so [subtreeSize] lets
/// a walk skip a subtree with `i += subtreeSize[i]` while [isLinear] holds.
/// Script edits link nodes through the child and sibling lanes instead, and
/// clear [isLinear]; walks that must stay correct follow those links.
final class DocumentArena {
  /// An empty arena whose names are atoms of [atoms], with room for [capacity] nodes.
  DocumentArena(this.atoms, {int capacity = 1024})
    : _capacity = capacity,
      _decode = decodeHtmlEntities {
    _start(capacity);
  }

  /// An empty arena for an XML document, such as a standalone SVG: its
  /// source text reads XML's character references, the five it predefines
  /// and numeric ones, rather than HTML's named references, whose table an
  /// app that parses only XML leaves out.
  DocumentArena.xml(this.atoms, {int capacity = 1024})
    : _capacity = capacity,
      _decode = decodeXmlEntities {
    _start(capacity);
  }

  void _start(int capacity) {
    shadow = ShadowTree(this);
    controls = ControlState(this);
    internals = InternalsState(this);
    _allocateLanes(capacity);
  }

  /// How the character references of the source text read.
  final String Function(String text, {bool inAttribute}) _decode;

  /// The index that stands for no node.
  static const int noNode = -1;

  /// The id that stands for no source buffer.
  static const int noBuffer = -1;

  /// The names (tags, attributes, classes, ids) of the document, as integers.
  final AtomTable atoms;
  final List<SourceText> _sources = [];

  /// A [nodeCeiling] that holds nothing back: the largest integer a
  /// JavaScript number holds exactly, so the package compiles for the web.
  static const int noCeiling = 0x1FFFFFFFFFFFFF;

  /// The most nodes the document may hold right now. A host lowers it while
  /// script runs, to what the document held plus what one task may add, so a
  /// loop that makes nodes without end throws [BudgetExceeded] instead of
  /// growing the lanes until memory is gone. Parsing a page to its end is
  /// bounded by its text, and runs with none.
  int nodeCeiling = noCeiling;

  int _capacity;
  int _length = 0;
  int _attrCapacity = 0;
  int _attrLength = 0;

  /// Whether node order still equals pre-order, so [subtreeSize] is exact.
  bool isLinear = true;

  /// Union of every dirty flag raised since the last [clearDirty].
  int pipelineDirtyMask = DirtyFlags.clean;

  /// End offset the next [closeNode] records, or `-1` to keep the default.
  int pendingEnd = -1;

  /// Bumped on every tree edit, so caches can tell when to rebuild.
  int structureVersion = 0;

  /// Bumped when script sets or removes an attribute, for caches of lists
  /// selected by attribute such as `getElementsByClassName`.
  int attributeVersion = 0;

  /// Moves on whenever an element is flagged for a restyle, as a change to
  /// its state, such as hover or focus, flags it: answers worked out from
  /// the tree, such as those of `:has()`, hold while it and the structure
  /// and attribute versions stay.
  int styleFlagVersion = 0;

  /// Shadow roots, slot assignment and the flat tree.
  late final ShadowTree shadow;

  /// Live value, checkedness and selectedness of form controls.
  late final ControlState controls;

  /// What `attachInternals()` keeps for custom elements.
  late final InternalsState internals;

  /// The first child of [node] in the flat tree style and layout walk.
  int flatFirstChild(int node) => switch (shadow.isEmpty) {
    true => firstChildIdx[node],
    false => shadow.firstChild(node),
  };

  /// The next sibling of [node] in the flat tree.
  int flatNextSibling(int node) => switch (shadow.isEmpty) {
    true => nextSiblingIdx[node],
    false => shadow.nextSibling(node),
  };

  /// The parent of [node] in the flat tree.
  int flatParent(int node) => switch (shadow.isEmpty) {
    true => parentIdx[node],
    false => shadow.parent(node),
  };

  /// The next node up the event path from [node].
  int eventParent(
    int node, {
    bool composed = true,
    int targetRoot = noNode,
  }) => switch (shadow.isEmpty) {
    true => parentIdx[node],
    false => shadow.eventParent(
      node,
      composed: composed,
      targetRoot: targetRoot,
    ),
  };

  /// Whether [node] is part of the page, through shadow hosts as well.
  bool isConnected(int node) => switch (shadow.isEmpty) {
    true => isInside(node, 0),
    false => shadow.shadowIncludingRoot(node) == 0,
  };

  /// Custom elements whose definition has run, for `:defined`.
  final Set<int> definedElements = {};

  /// Sparse side table: a `<template>` node to the detached fragment node
  /// that holds its contents. Templates are rare, so no lane is spent on it.
  final Map<int, int> templateContents = {};

  /// The tag of each node, as an atom; text and comments have atoms of their own.
  late Int32List tagAtom;

  /// The `id` of each node, as an atom, or `0`.
  late Int32List idAtom;

  /// The parent of each node, or [noNode].
  late Int32List parentIdx;

  /// The first child of each node, or [noNode].
  late Int32List firstChildIdx;

  /// The last child of each node, or [noNode].
  late Int32List lastChildIdx;

  /// The next sibling of each node, or [noNode].
  late Int32List nextSiblingIdx;

  /// The previous sibling of each node, or [noNode].
  late Int32List prevSiblingIdx;

  /// The number of nodes under each node and itself, exact while [isLinear].
  late Int32List subtreeSize;

  /// The source buffer holding each node's text, or [noBuffer].
  late Int32List bufferId;

  /// Where each node's source text starts in its buffer.
  late Int32List sourceStart;

  /// The length of each node's source text.
  late Int32List sourceLength;

  /// End of the node's source text, past its closing tag for elements.
  late Int32List sourceEnd;

  /// The computed style of each node, as an index into a style pool.
  late Int32List styleId;

  /// The parsed `style` attribute of each node, as an index into a style pool.
  late Int32List inlineStyleId;

  /// The first attribute slot of each node, or [noNode].
  late Int32List firstAttr;

  /// Where each node's classes start in [classPool].
  late Int32List classStart;

  /// How many classes each node has.
  late Int32List classCount;

  /// The [DirtyFlags] of each node.
  late Uint8List dirtyFlags;

  /// The [StateFlags] of each node, such as hover and focus.
  late Uint8List stateFlags;

  /// Four floats per node for the box a renderer lays it out in.
  late Float32List layoutBoxes;

  /// Two floats per node for how far its content is scrolled.
  late Float32List scrollOffsets;

  /// The name of each attribute slot, as an atom.
  late Int32List attrName;

  /// The next attribute slot of the same node, or [noNode].
  late Int32List attrNext;

  /// The source buffer holding each attribute's value.
  late Int32List attrBuffer;

  /// Where each attribute's value starts in its buffer.
  late Int32List attrStart;

  /// The length of each attribute's value.
  late Int32List attrLength;

  /// Class atoms of every node, in runs addressed by [classStart] and
  /// [classCount].
  Int32List classPool = Int32List(256);
  int _classPoolLength = 0;

  /// The element each id atom was first given to.
  final Map<int, int> idIndex = {};

  /// Ids more than one element was given, whose first in tree order
  /// [elementById] looks for; `null` until worked out after lanes were
  /// adopted, which keep no record of them.
  Set<int>? _sharedIds = {};

  /// The answers for [_sharedIds], kept while the tree and attributes stay.
  final Map<int, int> _firstById = {};
  var _firstByIdKey = (-1, -1, -1);

  /// The text of nodes whose text was changed, by node.
  final Map<int, String> textOverrides = {};

  /// How many code units at the start of a text node its element's
  /// `::first-letter` box shows in its place, by text node.
  final Map<int, int> textCuts = {};

  /// The values of attributes that were changed, by slot.
  final Map<int, String> attrOverrides = {};

  /// Event listeners by [listenerKey]: closure ids in the order they were added.
  final Map<int, List<int>> eventListeners = {};

  /// The number of nodes.
  int get length => _length;

  /// The number of nodes the lanes have room for.
  int get capacity => _capacity;

  /// The number of attribute slots in use.
  int get attrCount => _attrLength;

  /// Class atoms in use in [classPool].
  int get classPoolLength => _classPoolLength;

  /// Makes room for [count] nodes at the end and returns the first index.
  /// Their lanes are the caller's to fill; the style, state and layout
  /// lanes start as [openNode] leaves them.
  int reserveNodes(int count) {
    if (_length + count > nodeCeiling) _passedCeiling();
    while (_length + count > _capacity) {
      _growNodes();
    }
    final first = _length;
    _length += count;
    final end = _length;
    styleId.fillRange(first, end, 0);
    inlineStyleId.fillRange(first, end, -1);
    dirtyFlags.fillRange(first, end, DirtyFlags.all);
    stateFlags.fillRange(first, end, StateFlags.none);
    layoutBoxes.fillRange(first * 4, end * 4, 0);
    scrollOffsets.fillRange(first * 2, end * 2, 0);
    pipelineDirtyMask |= DirtyFlags.all;
    return first;
  }

  /// Makes room for [count] attribute slots and returns the first one; the
  /// caller fills and links them.
  int reserveAttrs(int count) {
    while (_attrLength + count > _attrCapacity) {
      _growAttrs();
    }
    final first = _attrLength;
    _attrLength += count;
    return first;
  }

  /// Makes room for [count] class atoms in [classPool] and returns where
  /// they start.
  int reserveClasses(int count) {
    var capacity = classPool.length;
    while (_classPoolLength + count > capacity) {
      capacity *= 2;
    }
    if (capacity != classPool.length) {
      classPool = Int32List(capacity)..setRange(0, _classPoolLength, classPool);
    }
    final first = _classPoolLength;
    _classPoolLength += count;
    return first;
  }

  /// Registers a source buffer and returns its id for spans.
  int registerSource(SourceText source) {
    _sources.add(source);
    return _sources.length - 1;
  }

  /// The source text of buffer [id], or null if there is none.
  SourceText? sourceOf(int id) {
    if (id < 0 || id >= _sources.length) return null;
    return _sources[id];
  }

  /// Forgets every node, keeping lane memory, in O(1) for the lanes.
  void reset() {
    _length = 0;
    _attrLength = 0;
    _classPoolLength = 0;
    pendingEnd = -1;
    isLinear = true;
    pipelineDirtyMask = DirtyFlags.clean;
    structureVersion++;
    idIndex.clear();
    _sharedIds = {};
    textOverrides.clear();
    textCuts.clear();
    attrOverrides.clear();
    eventListeners.clear();
    pseudoNodes.clear();
    topLayer.clear();
    pointers.clear();
    _sparePseudos.clear();
    templateContents.clear();
    definedElements.clear();
    shadow.clear();
    controls.clear();
    internals.clear();
    _sources.clear();
  }

  /// Whether [truncate] can drop the nodes from [first] on: the tree is as
  /// the parser made it, in pre-order with nothing made by script or style
  /// past the parsed nodes, and holds no shadow roots, top layer or
  /// template contents.
  bool canTruncate(int first) =>
      isLinear &&
      first > 0 &&
      first <= _length &&
      shadow.isEmpty &&
      topLayer.isEmpty &&
      templateContents.isEmpty;

  /// Drops the nodes from [first] on, so a parse can go on from there as
  /// the document's markup grows or changes at its end
  /// ([canTruncate] must hold).
  ///
  /// In pre-order every node from [first] on is [first], a node under it or
  /// a later sibling of it or of one of its ancestors, so what stays is the
  /// nodes before it, a tree on its own: the ancestors of [first] lose their
  /// trailing children and their [subtreeSize] ends at [first], and the tree
  /// stays linear. A parse that appends from here keeps it so, and the
  /// nodes it adds take the dropped indices, which callers that keep
  /// anything per node must forget first. Attributes and class atoms go
  /// with their nodes, which the parser gave them in node order.
  void truncate(int first) {
    assert(canTruncate(first), 'truncate needs a parsed, linear tree');
    if (first >= _length) return;
    final parent = parentIdx[first];
    final previous = prevSiblingIdx[first];
    switch (previous == noNode) {
      case true:
        if (parent != noNode) firstChildIdx[parent] = noNode;
      case false:
        nextSiblingIdx[previous] = noNode;
    }
    if (parent != noNode) lastChildIdx[parent] = previous;
    for (var cursor = parent; cursor != noNode; cursor = parentIdx[cursor]) {
      final above = parentIdx[cursor];
      if (above != noNode) {
        // An ancestor of [first] is the last child its parent keeps.
        nextSiblingIdx[cursor] = noNode;
        lastChildIdx[above] = cursor;
      }
      subtreeSize[cursor] = first - cursor;
    }
    var attrEnd = _attrLength;
    var classEnd = _classPoolLength;
    for (var node = first; node < _length; node++) {
      final slot = firstAttr[node];
      if (slot != noNode && slot < attrEnd) attrEnd = slot;
      if (classCount[node] > 0 && classStart[node] < classEnd) {
        classEnd = classStart[node];
      }
    }
    _length = first;
    _attrLength = attrEnd;
    _classPoolLength = classEnd;
    bool dropped(int node) => node >= first;
    final lostIds = <int>{};
    idIndex.removeWhere((id, node) {
      if (!dropped(node)) return false;
      lostIds.add(id);
      return true;
    });
    if (lostIds.isNotEmpty) {
      // An id a dropped element took from a kept one goes back to it.
      for (var node = 0; node < first; node++) {
        final id = idAtom[node];
        if (lostIds.contains(id)) idIndex.putIfAbsent(id, () => node);
      }
      _sharedIds = null;
    }
    _firstById.clear();
    _firstByIdKey = (-1, -1, -1);
    textOverrides.removeWhere((node, _) => dropped(node));
    textCuts.removeWhere((node, _) => dropped(node));
    // Overrides are kept by attribute slot, which go with their nodes.
    attrOverrides.removeWhere((slot, _) => slot >= attrEnd);
    eventListeners.removeWhere((node, _) => dropped(node));
    pseudoNodes.removeWhere((key, _) => dropped(key ~/ 2));
    definedElements.removeWhere(dropped);
    controls.forgetFrom(first);
    internals.forgetFrom(first);
    structureVersion++;
    attributeVersion++;
  }

  /// Puts [source] in place of the buffer [id] that text spans point into,
  /// for markup that grew or changed at its end: the spans of the nodes
  /// kept must read the same in it.
  void replaceSource(int id, SourceText source) {
    if (id < 0 || id >= _sources.length) return;
    _sources[id] = source;
  }

  /// The lanes a parse filled, trimmed to what is in use, for a parse made
  /// on a worker isolate.
  ArenaLanes exportLanes() {
    final nodes = _length;
    final attrs = _attrLength;
    Int32List nodeLane(Int32List lane) => lane.sublist(0, nodes);
    Int32List attrLane(Int32List Function() lane) => switch (attrs) {
      0 => Int32List(0),
      _ => lane().sublist(0, attrs),
    };
    return ArenaLanes(
      nodeCount: nodes,
      attrCount: attrs,
      classPoolLength: _classPoolLength,
      isLinear: isLinear,
      tagAtom: nodeLane(tagAtom),
      idAtom: nodeLane(idAtom),
      parentIdx: nodeLane(parentIdx),
      firstChildIdx: nodeLane(firstChildIdx),
      lastChildIdx: nodeLane(lastChildIdx),
      nextSiblingIdx: nodeLane(nextSiblingIdx),
      prevSiblingIdx: nodeLane(prevSiblingIdx),
      subtreeSize: nodeLane(subtreeSize),
      bufferId: nodeLane(bufferId),
      sourceStart: nodeLane(sourceStart),
      sourceLength: nodeLane(sourceLength),
      sourceEnd: nodeLane(sourceEnd),
      firstAttr: nodeLane(firstAttr),
      classStart: nodeLane(classStart),
      classCount: nodeLane(classCount),
      attrName: attrLane(() => attrName),
      attrNext: attrLane(() => attrNext),
      attrBuffer: attrLane(() => attrBuffer),
      attrStart: attrLane(() => attrStart),
      attrLength: attrLane(() => attrLength),
      classPool: classPool.sublist(0, _classPoolLength),
      idIndex: Int32List.fromList([
        for (final MapEntry(key: atom, value: node) in idIndex.entries) ...[
          atom,
          node,
        ],
      ]),
    );
  }

  /// Takes the lanes of a parse made elsewhere as this arena's nodes. The
  /// arena must be empty, new or [reset], and hold the sources the spans
  /// name; the lanes become the arena's own.
  void adoptLanes(ArenaLanes lanes) {
    assert(_length == 0, 'adoptLanes needs an empty arena');
    final nodes = lanes.nodeCount;
    final capacity = lanes.tagAtom.length;
    tagAtom = lanes.tagAtom;
    idAtom = lanes.idAtom;
    parentIdx = lanes.parentIdx;
    firstChildIdx = lanes.firstChildIdx;
    lastChildIdx = lanes.lastChildIdx;
    nextSiblingIdx = lanes.nextSiblingIdx;
    prevSiblingIdx = lanes.prevSiblingIdx;
    subtreeSize = lanes.subtreeSize;
    bufferId = lanes.bufferId;
    sourceStart = lanes.sourceStart;
    sourceLength = lanes.sourceLength;
    sourceEnd = lanes.sourceEnd;
    firstAttr = lanes.firstAttr;
    classStart = lanes.classStart;
    classCount = lanes.classCount;
    styleId = Int32List(capacity);
    inlineStyleId = Int32List(capacity)..fillRange(0, nodes, -1);
    dirtyFlags = Uint8List(capacity)..fillRange(0, nodes, DirtyFlags.all);
    stateFlags = Uint8List(capacity);
    layoutBoxes = Float32List(capacity * 4);
    scrollOffsets = Float32List(capacity * 2);
    _capacity = capacity;
    _length = nodes;
    if (lanes.attrName.isNotEmpty) {
      attrName = lanes.attrName;
      attrNext = lanes.attrNext;
      attrBuffer = lanes.attrBuffer;
      attrStart = lanes.attrStart;
      attrLength = lanes.attrLength;
      _attrCapacity = lanes.attrName.length;
    }
    _attrLength = lanes.attrCount;
    classPool = switch (lanes.classPool.isEmpty) {
      true => Int32List(256),
      false => lanes.classPool,
    };
    _classPoolLength = lanes.classPoolLength;
    final ids = lanes.idIndex;
    for (var index = 0; index + 1 < ids.length; index += 2) {
      idIndex[ids[index]] = ids[index + 1];
    }
    _sharedIds = null;
    isLinear = lanes.isLinear;
    structureVersion++;
    pipelineDirtyMask |= DirtyFlags.all;
  }

  /// Appends a node under [parent] (or as a root when [parent] is
  /// [noNode]) and returns its index. Call [closeNode] once its children
  /// are added so [subtreeSize] is exact.
  int openNode({
    required int tag,
    int parent = noNode,
    int buffer = noBuffer,
    int start = 0,
    int length = 0,
  }) {
    if (_length >= nodeCeiling) _passedCeiling();
    if (_length == _capacity) _growNodes();
    final node = _length++;
    tagAtom[node] = tag;
    idAtom[node] = Atoms.none;
    parentIdx[node] = parent;
    firstChildIdx[node] = noNode;
    lastChildIdx[node] = noNode;
    nextSiblingIdx[node] = noNode;
    prevSiblingIdx[node] = noNode;
    subtreeSize[node] = 1;
    bufferId[node] = buffer;
    sourceStart[node] = start;
    sourceLength[node] = length;
    sourceEnd[node] = start + length;
    styleId[node] = 0;
    inlineStyleId[node] = -1;
    firstAttr[node] = noNode;
    classStart[node] = 0;
    classCount[node] = 0;
    dirtyFlags[node] = DirtyFlags.all;
    stateFlags[node] = StateFlags.none;
    final box = node * 4;
    layoutBoxes[box] = 0;
    layoutBoxes[box + 1] = 0;
    layoutBoxes[box + 2] = 0;
    layoutBoxes[box + 3] = 0;
    scrollOffsets[node * 2] = 0;
    scrollOffsets[node * 2 + 1] = 0;
    pipelineDirtyMask |= DirtyFlags.all;
    if (parent != noNode) _linkLast(parent, node);
    return node;
  }

  /// Seals a node made by the parser: its subtree ends at the arena's end.
  void closeNode(int node) {
    subtreeSize[node] = _length - node;
    if (pendingEnd >= 0) sourceEnd[node] = pendingEnd;
  }

  /// Adds a leaf (text or comment) in one call.
  int addLeaf({
    required int tag,
    required int parent,
    required int buffer,
    required int start,
    required int length,
  }) => openNode(
    tag: tag,
    parent: parent,
    buffer: buffer,
    start: start,
    length: length,
  );

  /// Appends an attribute to [node]; its value is a slice of a source buffer.
  int addAttribute(
    int node, {
    required int name,
    required int buffer,
    required int start,
    required int length,
  }) {
    if (_attrLength == _attrCapacity) _growAttrs();
    final slot = _attrLength++;
    attrName[slot] = name;
    attrNext[slot] = noNode;
    attrBuffer[slot] = buffer;
    attrStart[slot] = start;
    attrLength[slot] = length;
    _linkAttribute(node, slot);
    _indexAttribute(node, name, slot);
    return slot;
  }

  /// Appends an attribute whose value is [value] itself, for a value no
  /// source holds as written, such as one a Markdown parser puts together.
  int addAttributeValue(
    int node, {
    required int name,
    required String value,
  }) {
    if (_attrLength == _attrCapacity) _growAttrs();
    final slot = _attrLength++;
    attrName[slot] = name;
    attrNext[slot] = noNode;
    attrBuffer[slot] = noBuffer;
    attrStart[slot] = 0;
    attrLength[slot] = 0;
    attrOverrides[slot] = value;
    _linkAttribute(node, slot);
    _indexAttribute(node, name, slot);
    return slot;
  }

  /// Gives [copy] the attributes of [source], as cloning does: [copy] was
  /// just made, holds no attribute and is in no tree, so nothing observes
  /// it and nothing is reported. The values share [source]'s spans.
  void copyAttributes(int source, int copy) {
    var from = firstAttr[source];
    while (from != noNode) {
      if (_attrLength == _attrCapacity) _growAttrs();
      final slot = _attrLength++;
      attrName[slot] = attrName[from];
      attrNext[slot] = noNode;
      attrBuffer[slot] = attrBuffer[from];
      attrStart[slot] = attrStart[from];
      attrLength[slot] = attrLength[from];
      if (attrOverrides[from] case final override?) {
        attrOverrides[slot] = override;
      }
      _linkAttribute(copy, slot);
      _indexCopied(copy, slot);
      from = attrNext[from];
    }
    attributeVersion++;
  }

  /// Indexes the attribute at [slot] of a copy. The id stays with an
  /// element of the document that carries it, which the copy, in no tree,
  /// does not come before; one in no document, such as the template the
  /// copy came from, gives it up to the copy, which is put in next.
  void _indexCopied(int copy, int slot) {
    if (attrName[slot] != Atoms.idAttr) {
      _indexAttribute(copy, attrName[slot], slot);
      return;
    }
    final value = atoms.intern(attributeAt(slot));
    idAtom[copy] = value;
    final holder = idIndex[value];
    _noteHolder(holder, copy, value);
    final held =
        holder != null && idAtom[holder] == value && isInside(holder, 0);
    if (!held) idIndex[value] = copy;
  }

  /// The slot of [node]'s attribute [name], or [noNode].
  int findAttribute(int node, int name) {
    var slot = firstAttr[node];
    while (slot != noNode) {
      if (attrName[slot] == name) return slot;
      slot = attrNext[slot];
    }
    return noNode;
  }

  /// Whether [node] has the attribute [name].
  bool hasAttribute(int node, int name) => findAttribute(node, name) != noNode;

  /// The decoded value of [node]'s attribute [name], or `null`.
  String? attribute(int node, int name) {
    final slot = findAttribute(node, name);
    if (slot == noNode) return null;
    return attributeAt(slot);
  }

  /// The decoded value of the attribute in [slot].
  String attributeAt(int slot) {
    if (attrOverrides[slot] case final override?) return override;
    final source = sourceOf(attrBuffer[slot]);
    if (source == null) return '';
    final start = attrStart[slot];
    final raw = source.slice(start, start + attrLength[slot]);
    // Most values hold no reference; they skip the call through [_decode].
    if (!raw.contains('&')) return raw;
    return _decode(raw, inAttribute: true);
  }

  /// Told about changes scripts can observe, after they happen: the kind
  /// (a `mutation*` constant), the node changed, a related node (the child
  /// added or removed), the attribute name atom, and an attribute's old value.
  void Function(int kind, int target, int related, int name, String? oldValue)?
  onMutation;

  /// Told before [node] leaves [parent], where it stands at [index], while
  /// both are still linked, so live ranges can move out of it first.
  void Function(int parent, int node, int index)? onBeforeRemove;

  static const int mutationChildAdded = 1;
  static const int mutationChildRemoved = 2;
  static const int mutationAttribute = 3;
  static const int mutationCharacterData = 4;

  /// Changes the data of a text or comment node outside script, as typing
  /// into editable content does, and tells [onMutation] with the old data.
  void setText(int node, String text) {
    final old = textOf(node);
    if (old == text) return;
    textOverrides[node] = text;
    markDirty(node, DirtyFlags.all);
    final parent = parentIdx[node];
    if (parent != noNode) markDirty(parent, DirtyFlags.all);
    _mutated(mutationCharacterData, node, noNode, 0, old);
  }

  void _mutated(int kind, int target, int related, int name, [String? old]) {
    final listener = onMutation;
    if (listener == null) return;
    if (tagAtom[target] == Atoms.pseudoBefore ||
        tagAtom[target] == Atoms.pseudoAfter) {
      return;
    }
    listener(kind, target, related, name, old);
  }

  /// Decides what a change to a class, the id, the `style` attribute or a
  /// `data-` or `aria-` attribute restyles;
  /// set by the style engine.
  StyleInvalidation? styleInvalidation;

  /// The classes and id of the element whose attribute is changing, before
  /// the change, for [styleInvalidation].
  var _oldClasses = Int32List(16);
  var _oldClassCount = 0;
  var _oldId = 0;

  /// Whether a change to the attribute [name] can be handed to
  /// [styleInvalidation], and if so notes what [node] carried before.
  bool _noteBefore(int node, int name) {
    if (styleInvalidation == null || !_isSelectorOnly(name)) return false;
    final count = classCount[node];
    if (_oldClasses.length < count) _oldClasses = Int32List(count * 2);
    final start = classStart[node];
    for (var index = 0; index < count; index++) {
      _oldClasses[index] = classPool[start + index];
    }
    _oldClassCount = count;
    _oldId = idAtom[node];
    return true;
  }

  /// Whether an attribute reaches layout only through the styles it
  /// selects or sets: classes, the id, the `style` attribute, and `data-`
  /// and `aria-` attributes, which neither layout nor the pseudo-classes
  /// read.
  bool _isSelectorOnly(int name) {
    if (name == Atoms.classAttr || name == Atoms.idAttr) return true;
    if (name == Atoms.style) return true;
    final text = atoms.resolve(name);
    return text.startsWith('data-') || text.startsWith('aria-');
  }

  /// Raises the flags an attribute change needs, through
  /// [styleInvalidation] when [noted] says it can tell.
  void _attributeDirty(int node, int name, {required bool noted}) {
    final handled =
        noted &&
        (styleInvalidation?.attributeChanged(
              node,
              name,
              _oldClasses,
              _oldClassCount,
              _oldId,
            ) ??
            false);
    switch (handled) {
      case true:
        markDirty(node, DirtyFlags.paint);
      case false:
        markDirty(node, _attributeFlags(name));
    }
  }

  /// Told before the `style` attribute of a node is set to a text, or
  /// removed (`null`), while it still holds the old one. Set by the style
  /// engine only when a page's policy judges `style` attributes.
  void Function(int node, String? text)? styleAttributeChanging;

  /// Sets or adds an attribute value from script.
  void setAttribute(int node, int name, String value) {
    if (name == Atoms.style) styleAttributeChanging?.call(node, value);
    final oldValue = switch (onMutation == null) {
      true => null,
      false => attribute(node, name),
    };
    final noted = _noteBefore(node, name);
    var slot = findAttribute(node, name);
    if (slot == noNode) {
      slot = addAttribute(
        node,
        name: name,
        buffer: noBuffer,
        start: 0,
        length: 0,
      );
    }
    attrOverrides[slot] = value;
    attributeVersion++;
    _indexAttribute(node, name, slot);
    _attributeDirty(node, name, noted: noted);
    shadow.attributeChanged(node, name);
    _mutated(mutationAttribute, node, noNode, name, oldValue);
  }

  /// What a change to the attribute [name] puts out of date. A class or id
  /// reaches layout only through the styles it selects, so the cascade raises
  /// the layout flag itself for the elements whose layout-affecting values
  /// changed; any other attribute may feed layout directly, like `colspan`.
  static int _attributeFlags(int name) => switch (name) {
    Atoms.classAttr || Atoms.idAttr => DirtyFlags.style | DirtyFlags.paint,
    _ => DirtyFlags.all,
  };

  /// Removes [node]'s attribute [name], if it has one.
  void removeAttribute(int node, int name) {
    final slot = findAttribute(node, name);
    if (slot == noNode) return;
    if (name == Atoms.style) styleAttributeChanging?.call(node, null);
    final oldValue = switch (onMutation == null) {
      true => null,
      false => attributeAt(slot),
    };
    final noted = _noteBefore(node, name);
    _unlinkAttribute(node, slot);
    attributeVersion++;
    attrOverrides.remove(slot);
    if (name == Atoms.idAttr) idAtom[node] = Atoms.none;
    if (name == Atoms.classAttr) classCount[node] = 0;
    _attributeDirty(node, name, noted: noted);
    shadow.attributeChanged(node, name);
    _mutated(mutationAttribute, node, noNode, name, oldValue);
  }

  /// The raw, undecoded text slice of a text or comment node's source.
  String rawText(int node) {
    final source = sourceOf(bufferId[node]);
    if (source == null) return '';
    final start = sourceStart[node];
    return source.slice(start, start + sourceLength[node]);
  }

  /// Whether the text node [node] holds only spaces, tabs, line feeds,
  /// carriage returns and form feeds, read from its source in place: a
  /// layout asks it of every text node between blocks.
  bool isBlankText(int node) {
    if (textOverrides[node] case final override?) return _blank(override);
    final source = sourceOf(bufferId[node]);
    if (source == null) return true;
    final start = sourceStart[node];
    final end = start + sourceLength[node];
    for (var index = start; index < end; index++) {
      final unit = source.codeUnitAt(index);
      // A character reference may stand for a space: decode and look again.
      if (unit == 0x26) return _blank(textOf(node));
      if (!_isBlankUnit(unit)) return false;
    }
    return true;
  }

  static bool _blank(String text) {
    for (var index = 0; index < text.length; index++) {
      if (!_isBlankUnit(text.codeUnitAt(index))) return false;
    }
    return true;
  }

  static bool _isBlankUnit(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0D ||
      unit == 0x0C;

  /// The decoded text of a text node, honouring script edits.
  String textOf(int node) {
    if (textOverrides[node] case final override?) return override;
    final raw = rawText(node);
    if (!raw.contains('&')) return raw;
    return _decode(raw);
  }

  /// All descendant text joined, as `textContent` reads it.
  String textContent(int node) {
    if (tagAtom[node] == Atoms.text) return textOf(node);
    final buffer = StringBuffer();
    _collectText(node, buffer);
    return buffer.toString();
  }

  /// Whether [node] is an element, not text, a comment or a document.
  bool isElement(int node) => tagAtom[node] > Atoms.doctype;

  /// Generated `::before` and `::after` boxes by `element * 2 + (0|1)`. They
  /// are nodes of their own whose parent is the element, but they are not in
  /// its child list, so scripts and selectors never see them.
  final Map<int, int> pseudoNodes = {};

  /// Whether [node] is a generated `::before` or `::after` box.
  bool isPseudo(int node) =>
      tagAtom[node] == Atoms.pseudoBefore || tagAtom[node] == Atoms.pseudoAfter;

  /// The generated box of [element]: `before` or `after`, or [noNode].
  int pseudoOf(int element, {required bool before}) =>
      pseudoNodes[element * 2 + (before ? 0 : 1)] ?? noNode;

  /// Records [pseudo] as the generated box of [element], or forgets it when
  /// [pseudo] is [noNode].
  void setPseudo(int element, {required bool before, required int pseudo}) {
    final key = element * 2 + (before ? 0 : 1);
    switch (pseudo == noNode) {
      case true:
        final dropped = pseudoNodes.remove(key);
        if (dropped != null) _sparePseudos.add(dropped);
      case false:
        pseudoNodes[key] = pseudo;
    }
  }

  /// Generated boxes that lost their element's rule; the next one reuses
  /// them, so restyling does not grow the lanes with orphans.
  final List<int> _sparePseudos = [];

  /// A new generated box for [element] holding [text].
  int createPseudo(int element, {required bool before, required String text}) {
    // A restyle makes these, and a script that holds the page at its ceiling
    // must not leave a restyle half done.
    final ceiling = nodeCeiling;
    nodeCeiling = noCeiling;
    try {
      return _createPseudo(element, before: before, text: text);
    } finally {
      nodeCeiling = ceiling;
    }
  }

  int _createPseudo(
    int element, {
    required bool before,
    required String text,
  }) {
    final tag = before ? Atoms.pseudoBefore : Atoms.pseudoAfter;
    if (_sparePseudos.isNotEmpty) {
      final box = _sparePseudos.removeLast();
      tagAtom[box] = tag;
      parentIdx[box] = element;
      textOverrides[firstChildIdx[box]] = text;
      styleId[box] = 0;
      dirtyFlags[box] = DirtyFlags.all;
      setPseudo(element, before: before, pseudo: box);
      return box;
    }
    final box = createElement(tag);
    final content = createTextNode(text);
    appendChild(box, content);
    parentIdx[box] = element;
    setPseudo(element, before: before, pseudo: box);
    return box;
  }

  /// Class names of [node] as atoms. Allocates; hot paths read
  /// [classCount] and [classPool] instead.
  List<int> classAtoms(int node) {
    final count = classCount[node];
    if (count == 0) return const [];
    final start = classStart[node];
    return classPool.sublist(start, start + count);
  }

  /// Whether [node] has class [atom].
  bool hasClass(int node, int atom) {
    final start = classStart[node];
    final end = start + classCount[node];
    for (var index = start; index < end; index++) {
      if (classPool[index] == atom) return true;
    }
    return false;
  }

  /// Creates a detached element for script, outside the parsed order.
  int createElement(int tag) {
    isLinear = false;
    structureVersion++;
    return openNode(tag: tag);
  }

  /// Creates a detached text node for script.
  int createTextNode(String text) {
    isLinear = false;
    structureVersion++;
    final node = openNode(tag: Atoms.text);
    textOverrides[node] = text;
    return node;
  }

  /// Creates a detached comment node for script.
  int createComment(String text) {
    isLinear = false;
    structureVersion++;
    final node = openNode(tag: Atoms.comment);
    textOverrides[node] = text;
    return node;
  }

  /// Moves [child] to the end of [parent]'s children.
  void appendChild(int parent, int child) {
    detach(child);
    isLinear = false;
    structureVersion++;
    parentIdx[child] = parent;
    _linkLast(parent, child);
    markDirty(parent, DirtyFlags.all);
    markDirty(child, DirtyFlags.all);
    _mutated(mutationChildAdded, parent, child, 0);
  }

  /// Moves [child] before [reference] under [parent]; at the end if
  /// [reference] is [noNode].
  void insertBefore(int parent, int child, int reference) {
    if (reference == noNode) return appendChild(parent, child);
    detach(child);
    isLinear = false;
    structureVersion++;
    final previous = prevSiblingIdx[reference];
    parentIdx[child] = parent;
    prevSiblingIdx[child] = previous;
    nextSiblingIdx[child] = reference;
    prevSiblingIdx[reference] = child;
    switch (previous == noNode) {
      case true:
        firstChildIdx[parent] = child;
      case false:
        nextSiblingIdx[previous] = child;
    }
    markDirty(parent, DirtyFlags.all);
    markDirty(child, DirtyFlags.all);
    _mutated(mutationChildAdded, parent, child, 0);
  }

  /// Moves [node], which a parse just added, before its sibling
  /// [reference], as the HTML parser places content it fosters out of a
  /// table. Nothing is told: the parse is still writing the tree.
  void placeBefore(int node, int reference) {
    final parent = parentIdx[reference];
    if (parent == noNode || parentIdx[node] != parent) return;
    detach(node);
    isLinear = false;
    structureVersion++;
    final previous = prevSiblingIdx[reference];
    parentIdx[node] = parent;
    prevSiblingIdx[node] = previous;
    nextSiblingIdx[node] = reference;
    prevSiblingIdx[reference] = node;
    switch (previous == noNode) {
      case true:
        firstChildIdx[parent] = node;
      case false:
        nextSiblingIdx[previous] = node;
    }
  }

  /// Moves [node], which a parse added, to the end of [parent]'s children,
  /// as the HTML parser's adoption agency moves a block out of a link it
  /// stands in. Nothing is told: the parse is still writing the tree.
  void placeLast(int node, int parent) {
    final old = parentIdx[node];
    if (old != noNode) {
      final previous = prevSiblingIdx[node];
      final next = nextSiblingIdx[node];
      switch (previous == noNode) {
        case true:
          firstChildIdx[old] = next;
        case false:
          nextSiblingIdx[previous] = next;
      }
      switch (next == noNode) {
        case true:
          lastChildIdx[old] = previous;
        case false:
          prevSiblingIdx[next] = previous;
      }
    }
    isLinear = false;
    structureVersion++;
    parentIdx[node] = parent;
    _linkLast(parent, node);
  }

  /// Unlinks [node] from its parent. Its slot stays until [reset].
  void detach(int node) {
    final parent = parentIdx[node];
    if (parent == noNode) return;
    if (onBeforeRemove case final hook?) hook(parent, node, _indexOf(node));
    final previous = prevSiblingIdx[node];
    final next = nextSiblingIdx[node];
    switch (previous == noNode) {
      case true:
        firstChildIdx[parent] = next;
      case false:
        nextSiblingIdx[previous] = next;
    }
    switch (next == noNode) {
      case true:
        lastChildIdx[parent] = previous;
      case false:
        prevSiblingIdx[next] = previous;
    }
    parentIdx[node] = noNode;
    prevSiblingIdx[node] = noNode;
    nextSiblingIdx[node] = noNode;
    isLinear = false;
    structureVersion++;
    markDirty(parent, DirtyFlags.all);
    if (topLayer.isNotEmpty) _leaveTopLayer();
    _mutated(mutationChildRemoved, parent, node, 0);
  }

  int _indexOf(int node) {
    var index = 0;
    for (var cursor = prevSiblingIdx[node]; cursor != noNode; index++) {
      cursor = prevSiblingIdx[cursor];
    }
    return index;
  }

  /// The elements drawn above the page: modal dialogs and showing popovers.
  final TopLayer topLayer = TopLayer();

  /// The roots of the view transitions that run, which
  /// `:active-view-transition` matches.
  final Set<int> viewTransitionRoots = {};

  /// The pointers scripts can see, and what holds their capture.
  final PointerRegistry pointers = PointerRegistry();

  late final int _inertAtom = atoms.intern('inert');

  /// Whether [node] is inert, out of reach of pointer and keyboard: inside
  /// an element with `inert`, or outside the modal dialog that blocks the
  /// rest of the page. A modal dialog that lost its `open` attribute is
  /// still modal, and blocks it as before.
  bool isInert(int node) {
    final modal = topLayer.topModal;
    final blocked = modal != noNode && !_isFlatInside(node, modal);
    if (blocked) return true;
    if (!_mayHaveInert) return false;
    var cursor = node;
    while (cursor != noNode) {
      if (hasAttribute(cursor, _inertAtom)) return true;
      cursor = flatParent(cursor);
    }
    return false;
  }

  var _inertScanVersion = -1;
  var _inertScanCount = -1;
  var _inertSeen = false;

  /// Whether any element carries `inert`, found again only after attributes
  /// changed, so pages without one skip the walk up the tree.
  bool get _mayHaveInert {
    if (_inertScanVersion == attributeVersion &&
        _inertScanCount == _attrLength) {
      return _inertSeen;
    }
    _inertScanVersion = attributeVersion;
    _inertScanCount = _attrLength;
    _inertSeen = false;
    for (var slot = 0; slot < _attrLength; slot++) {
      if (attrName[slot] == _inertAtom) {
        _inertSeen = true;
        break;
      }
    }
    return _inertSeen;
  }

  bool _isFlatInside(int node, int ancestor) {
    var cursor = node;
    while (cursor != noNode) {
      if (cursor == ancestor) return true;
      cursor = flatParent(cursor);
    }
    return false;
  }

  /// Drops the top layer elements a removal took out of the document, as
  /// the removing steps of a dialog or popover do, without events.
  void _leaveTopLayer() {
    final gone = topLayer.removeWhere((node) {
      var cursor = node;
      while (cursor != noNode) {
        if (cursor == 0) return false;
        cursor = flatParent(cursor);
      }
      return true;
    });
    for (final node in gone) {
      stateFlags[node] &= ~StateFlags.topLayer;
    }
  }

  /// Removes every child of [node].
  void clearChildren(int node) {
    var child = firstChildIdx[node];
    final hook = onBeforeRemove;
    while (child != noNode) {
      final next = nextSiblingIdx[child];
      // Each child leaves as the first of those left.
      hook?.call(node, child, 0);
      _mutated(mutationChildRemoved, node, child, 0);
      parentIdx[child] = noNode;
      prevSiblingIdx[child] = noNode;
      nextSiblingIdx[child] = noNode;
      child = next;
    }
    firstChildIdx[node] = noNode;
    lastChildIdx[node] = noNode;
    isLinear = false;
    structureVersion++;
    markDirty(node, DirtyFlags.all);
    if (topLayer.isNotEmpty) _leaveTopLayer();
  }

  /// Number of children of [node].
  int childCount(int node) {
    var count = 0;
    var child = firstChildIdx[node];
    while (child != noNode) {
      count++;
      child = nextSiblingIdx[child];
    }
    return count;
  }

  /// Whether [node] is [ancestor] or lies under it.
  bool isInside(int node, int ancestor) {
    var cursor = node;
    while (cursor != noNode) {
      if (cursor == ancestor) return true;
      cursor = parentIdx[cursor];
    }
    return false;
  }

  /// Told of each node [markDirty] or [markDirtyUp] flags, while set: a
  /// painter that keeps recordings of parts of the page learns which parts
  /// changed.
  void Function(int node)? onDirty;

  /// Raises [flag] on [node] and on the pipeline.
  void markDirty(int node, int flag) {
    onDirty?.call(node);
    dirtyFlags[node] |= flag;
    pipelineDirtyMask |= flag;
    if (flag & _restyleBits != 0) styleFlagVersion++;
    if (flag & DirtyFlags.style != 0) {
      _flagAncestors(node, DirtyFlags.subtreeStyle);
      if (relationalInvalidation != 0) _flagRelational(node);
    }
    if (flag & (DirtyFlags.ownStyle | DirtyFlags.selfStyle) != 0) {
      pipelineDirtyMask |= DirtyFlags.style;
      _flagAncestors(node, DirtyFlags.subtreeStyle);
    }
    if (flag & DirtyFlags.layout != 0) {
      _flagAncestors(node, DirtyFlags.layout);
    }
  }

  /// How far a style change can reach through `:has()` selectors: `0` not at
  /// all, `1` to the ancestors of the changed node, `2` to the earlier
  /// siblings of the node and of its ancestors as well. The style engine sets
  /// it from the sheets in use.
  int relationalInvalidation = 0;

  /// Flags the elements a `:has()` selector may now answer differently for
  /// after a change to [node] that restyled nothing else, so the walk
  /// reaches them.
  void flagRelational(int node) {
    if (relationalInvalidation == 0) return;
    pipelineDirtyMask |= DirtyFlags.style;
    _flagAncestors(node, DirtyFlags.subtreeStyle);
    _flagRelational(node);
  }

  /// Flags the elements a `:has()` selector may now answer differently for:
  /// the ancestors of [node], and with `relationalInvalidation == 2` the
  /// earlier siblings along the way.
  void _flagRelational(int node) {
    final siblings = relationalInvalidation == 2;
    var cursor = node;
    while (cursor != noNode) {
      if (siblings) {
        var earlier = prevSiblingIdx[cursor];
        while (earlier != noNode) {
          dirtyFlags[earlier] |= DirtyFlags.relationStyle;
          earlier = prevSiblingIdx[earlier];
        }
      }
      final parent = _dirtyParent(cursor);
      if (parent == noNode) return;
      if (dirtyFlags[parent] & DirtyFlags.relationStyle != 0) return;
      dirtyFlags[parent] |= DirtyFlags.relationStyle;
      cursor = parent;
    }
  }

  /// Sets [bit] on the ancestors of [node], stopping at the first that has
  /// it: a flagged node always has flagged ancestors.
  void _flagAncestors(int node, int bit) {
    var ancestor = _dirtyParent(node);
    while (ancestor != noNode && dirtyFlags[ancestor] & bit == 0) {
      dirtyFlags[ancestor] |= bit;
      ancestor = _dirtyParent(ancestor);
    }
  }

  /// The next node up for dirty flags: the flat parent, so a change inside a
  /// shadow tree or to a slotted node reaches the host that must redo it.
  int _dirtyParent(int node) {
    if (shadow.isEmpty) return parentIdx[node];
    final flat = shadow.parent(node);
    if (flat != noNode) return flat;
    return parentIdx[node];
  }

  /// Raises [flag] on [node] and every ancestor, for work that must reach
  /// the root such as a layout change.
  void markDirtyUp(int node, int flag) {
    onDirty?.call(node);
    if (flag & _restyleBits != 0) styleFlagVersion++;
    var cursor = node;
    while (cursor != noNode) {
      dirtyFlags[cursor] |= flag;
      cursor = _dirtyParent(cursor);
    }
    pipelineDirtyMask |= flag;
  }

  static const int _restyleBits =
      DirtyFlags.style |
      DirtyFlags.ownStyle |
      DirtyFlags.selfStyle |
      DirtyFlags.relationStyle;

  /// Marks every node as clean.
  void clearDirty() {
    dirtyFlags.fillRange(0, _length, DirtyFlags.clean);
    pipelineDirtyMask = DirtyFlags.clean;
  }

  /// Adds the closure [closureId] as a listener of [eventAtom] on [node].
  void addEventListener(int node, int eventAtom, int closureId) {
    final key = listenerKey(node, eventAtom);
    if (!pointers.listenedToAll) {
      pointers.noteListener(atoms.resolve(eventAtom));
    }
    eventListeners.putIfAbsent(key, () => []).add(closureId);
    stateFlags[node] |= StateFlags.hasListener;
  }

  /// Removes the closure [closureId] from the listeners of [eventAtom] on [node].
  void removeEventListener(int node, int eventAtom, int closureId) {
    final key = listenerKey(node, eventAtom);
    final listeners = eventListeners[key];
    if (listeners == null) return;
    listeners.remove(closureId);
    if (listeners.isEmpty) eventListeners.remove(key);
  }

  /// The closure ids listening for [eventAtom] on [node].
  List<int> listenersOf(int node, int eventAtom) =>
      eventListeners[listenerKey(node, eventAtom)] ?? const [];

  /// Added, not shifted: a browser's `<<` keeps only 32 bits.
  static int listenerKey(int node, int eventAtom) =>
      node * 0x1000000 + (eventAtom & 0xFFFFFF);

  /// Depth-first descendants of [node] in document order, by links.
  Iterable<int> descendants(int node) => DescendantWalk(this, node);

  /// The first element in tree order whose id attribute atom is [idValue],
  /// as Chrome finds it; else the last given it, which may be in no tree.
  int elementById(int idValue) {
    final shared = _sharedIds ??= _findSharedIds();
    if (shared.contains(idValue)) {
      final key = (structureVersion, attributeVersion, _length);
      if (key != _firstByIdKey) {
        _firstById.clear();
        _firstByIdKey = key;
      }
      final first = _firstById[idValue] ??= _firstInTree(idValue);
      if (first != noNode) return first;
    }
    final node = idIndex[idValue];
    if (node == null) return noNode;
    if (idAtom[node] != idValue) return noNode;
    return node;
  }

  int _firstInTree(int idValue) {
    if (_length == 0) return noNode;
    for (final node in descendants(0)) {
      if (idAtom[node] == idValue) return node;
    }
    return noNode;
  }

  Set<int> _findSharedIds() {
    final seen = <int>{};
    final shared = <int>{};
    for (var node = 0; node < _length; node++) {
      final value = idAtom[node];
      if (value == Atoms.none) continue;
      if (!seen.add(value)) shared.add(value);
    }
    return shared;
  }

  void _linkAttribute(int node, int slot) {
    if (firstAttr[node] == noNode) {
      firstAttr[node] = slot;
      return;
    }
    var last = firstAttr[node];
    while (attrNext[last] != noNode) {
      last = attrNext[last];
    }
    attrNext[last] = slot;
  }

  void _unlinkAttribute(int node, int slot) {
    if (firstAttr[node] == slot) {
      firstAttr[node] = attrNext[slot];
      return;
    }
    var previous = firstAttr[node];
    while (attrNext[previous] != slot) {
      previous = attrNext[previous];
    }
    attrNext[previous] = attrNext[slot];
  }

  void _indexAttribute(int node, int name, int slot) {
    if (name == Atoms.classAttr) {
      _indexClasses(node, slot);
      return;
    }
    if (name != Atoms.idAttr) return;
    final value = atoms.intern(attributeAt(slot));
    idAtom[node] = value;
    _noteHolder(idIndex[value], node, value);
    idIndex[value] = node;
  }

  /// Notes [value] as shared when [holder], the element the index named for
  /// it, still carries it as [node] takes it too.
  void _noteHolder(int? holder, int node, int value) {
    if (holder == null || holder == node || idAtom[holder] != value) return;
    _sharedIds?.add(value);
  }

  void _indexClasses(int node, int slot) {
    final source = sourceOf(attrBuffer[slot]);
    final override = attrOverrides[slot];
    if (override == null && source != null && !_hasAmpersand(source, slot)) {
      _tokenizeClasses(
        node,
        source,
        attrStart[slot],
        attrStart[slot] + attrLength[slot],
      );
      return;
    }
    final value = attributeAt(slot);
    final atomsFound = <int>[];
    var cursor = 0;
    while (cursor < value.length) {
      while (cursor < value.length && _isClassSpace(value.codeUnitAt(cursor))) {
        cursor++;
      }
      final tokenStart = cursor;
      while (cursor < value.length &&
          !_isClassSpace(value.codeUnitAt(cursor))) {
        cursor++;
      }
      if (cursor == tokenStart) break;
      atomsFound.add(atoms.intern(value.substring(tokenStart, cursor)));
    }
    _storeClasses(node, atomsFound);
  }

  bool _hasAmpersand(SourceText source, int slot) {
    final start = attrStart[slot];
    final end = start + attrLength[slot];
    for (var index = start; index < end; index++) {
      if (source.codeUnitAt(index) == 0x26) return true;
    }
    return false;
  }

  void _tokenizeClasses(int node, SourceText source, int start, int end) {
    final first = _classPoolLength;
    var cursor = start;
    var count = 0;
    while (cursor < end) {
      while (cursor < end && _isClassSpace(source.codeUnitAt(cursor))) {
        cursor++;
      }
      final tokenStart = cursor;
      while (cursor < end && !_isClassSpace(source.codeUnitAt(cursor))) {
        cursor++;
      }
      if (cursor == tokenStart) break;
      _pushClass(atoms.internSlice(source, tokenStart, cursor));
      count++;
    }
    classStart[node] = first;
    classCount[node] = count;
  }

  void _storeClasses(int node, List<int> values) {
    if (values.length <= classCount[node]) {
      final first = classStart[node];
      for (var index = 0; index < values.length; index++) {
        classPool[first + index] = values[index];
      }
      classCount[node] = values.length;
      return;
    }
    final first = _classPoolLength;
    values.forEach(_pushClass);
    classStart[node] = first;
    classCount[node] = values.length;
  }

  void _pushClass(int atom) {
    if (_classPoolLength == classPool.length) {
      classPool = Int32List(classPool.length * 2)
        ..setRange(0, _classPoolLength, classPool);
    }
    classPool[_classPoolLength++] = atom;
  }

  static bool _isClassSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0D ||
      unit == 0x0C;

  void _collectText(int node, StringBuffer buffer) {
    var child = firstChildIdx[node];
    while (child != noNode) {
      switch (tagAtom[child]) {
        case Atoms.text:
          buffer.write(textOf(child));
        case Atoms.comment:
          break;
        default:
          _collectText(child, buffer);
      }
      child = nextSiblingIdx[child];
    }
  }

  void _linkLast(int parent, int node) {
    final last = lastChildIdx[parent];
    prevSiblingIdx[node] = last;
    nextSiblingIdx[node] = noNode;
    switch (last == noNode) {
      case true:
        firstChildIdx[parent] = node;
      case false:
        nextSiblingIdx[last] = node;
    }
    lastChildIdx[parent] = node;
  }

  void _allocateLanes(int capacity) {
    tagAtom = Int32List(capacity);
    idAtom = Int32List(capacity);
    parentIdx = Int32List(capacity);
    firstChildIdx = Int32List(capacity);
    lastChildIdx = Int32List(capacity);
    nextSiblingIdx = Int32List(capacity);
    prevSiblingIdx = Int32List(capacity);
    subtreeSize = Int32List(capacity);
    bufferId = Int32List(capacity);
    sourceStart = Int32List(capacity);
    sourceLength = Int32List(capacity);
    sourceEnd = Int32List(capacity);
    styleId = Int32List(capacity);
    inlineStyleId = Int32List(capacity);
    firstAttr = Int32List(capacity);
    classStart = Int32List(capacity);
    classCount = Int32List(capacity);
    dirtyFlags = Uint8List(capacity);
    stateFlags = Uint8List(capacity);
    layoutBoxes = Float32List(capacity * 4);
    scrollOffsets = Float32List(capacity * 2);
  }

  Never _passedCeiling() => throw BudgetExceeded('DOM nodes', nodeCeiling);

  void _growNodes() {
    final next = _capacity * 2;
    tagAtom = _grown32(tagAtom, next);
    idAtom = _grown32(idAtom, next);
    parentIdx = _grown32(parentIdx, next);
    firstChildIdx = _grown32(firstChildIdx, next);
    lastChildIdx = _grown32(lastChildIdx, next);
    nextSiblingIdx = _grown32(nextSiblingIdx, next);
    prevSiblingIdx = _grown32(prevSiblingIdx, next);
    subtreeSize = _grown32(subtreeSize, next);
    bufferId = _grown32(bufferId, next);
    sourceStart = _grown32(sourceStart, next);
    sourceLength = _grown32(sourceLength, next);
    sourceEnd = _grown32(sourceEnd, next);
    styleId = _grown32(styleId, next);
    inlineStyleId = _grown32(inlineStyleId, next);
    firstAttr = _grown32(firstAttr, next);
    classStart = _grown32(classStart, next);
    classCount = _grown32(classCount, next);
    dirtyFlags = Uint8List(next)..setRange(0, _capacity, dirtyFlags);
    stateFlags = Uint8List(next)..setRange(0, _capacity, stateFlags);
    layoutBoxes = Float32List(next * 4)
      ..setRange(0, _capacity * 4, layoutBoxes);
    scrollOffsets = Float32List(next * 2)
      ..setRange(0, _capacity * 2, scrollOffsets);
    _capacity = next;
  }

  void _growAttrs() {
    final next = switch (_attrCapacity == 0) {
      true => 256,
      false => _attrCapacity * 2,
    };
    switch (_attrCapacity == 0) {
      case true:
        attrName = Int32List(next);
        attrNext = Int32List(next);
        attrBuffer = Int32List(next);
        attrStart = Int32List(next);
        attrLength = Int32List(next);
      case false:
        attrName = _grown32(attrName, next);
        attrNext = _grown32(attrNext, next);
        attrBuffer = _grown32(attrBuffer, next);
        attrStart = _grown32(attrStart, next);
        attrLength = _grown32(attrLength, next);
    }
    _attrCapacity = next;
  }

  // Inlined into each lane's growth, the copy came to kilobytes of code;
  // lanes grow a handful of times a document.
  @pragma('vm:never-inline')
  static Int32List _grown32(Int32List lane, int capacity) =>
      Int32List(capacity)..setRange(0, lane.length, lane);
}
