import 'dart:math' as math;

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/src/dom/collections.dart';
import 'package:fluffy_js/src/dom/document_cookies.dart';
import 'package:fluffy_js/src/dom/element_walk.dart';
import 'package:fluffy_js/src/dom/svg_names.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// A JavaScript view of one arena node. The node is only an integer; the
/// wrapper is created the first time a script touches it and then reused, so
/// `===` between two lookups of the same element holds.
base class JsDomNode extends JsObject {
  JsDomNode(super.proto, this.id);

  /// The arena index.
  int id;

  @override
  String get className => 'HTMLElement';
}

/// A box in document coordinates.
typedef DomBox = ({double x, double y, double width, double height});

/// A scroll `scrollIntoView` makes: the scroll container [node] goes to
/// [left] and [top], as `scrollLeft` and `scrollTop` read them.
typedef DomScrollStep = ({int node, double left, double top});

/// The sizes of the tracks of a grid container along one axis, and the names
/// of the lines between them: one list of names per line, which may be
/// shorter than the tracks are many when the lines past the template have
/// none.
typedef DomTracks = ({List<double> sizes, List<List<String>> names});

/// A scroll or view timeline as it stands now: its progress, as a share of
/// its whole range (`null` while it is inactive), and the scroll offsets
/// that range starts and ends at.
typedef DomTimeline = ({double? progress, double start, double end});

/// The boxes a scroll or view timeline follows: its scroll container
/// ([DomTimelineSource.page] for the page's own scroll), the subject of a
/// view timeline (`-1` for a scroll timeline) and its axis.
typedef DomTimelineBoxes = ({int source, int subject, bool vertical});

/// A CSS animation on a scroll or view timeline: the keyframes it runs,
/// the timeline it follows (`null` when it finds none), that timeline's
/// progress and where the animation's range starts and ends, as shares of
/// the timeline's whole range (`null` while it is inactive).
typedef DomScrollAnimation = ({
  String name,
  int index,
  DomTimelineBoxes? timeline,
  double? progress,
  double? rangeStart,
  double? rangeEnd,
});

/// A transition or an animation on the clock as script sees it: its key,
/// whether it is a transition, the keyframes it runs or the property it
/// moves, its place in the `animation-name` list, where it stands in
/// milliseconds, its play state (`running`, `paused` or `finished`) and its
/// timing.
typedef DomTimedAnimation = ({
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

/// The source of a timeline that follows the page's own scroll.
abstract final class DomTimelineSource {
  static const int page = -2;
}

/// What the script engine needs to know about the page it runs in.
abstract interface class DomEnvironment {
  double get viewportWidth;

  double get viewportHeight;

  double get scrollY;

  /// How far a page written down is scrolled across, as `scrollX` counts.
  double get scrollX;

  /// Brings layout up to date, for synchronous layout reads.
  void ensureLayout();

  /// Brings the style of [node] up to date for a computed-style read, and
  /// as little else as that allows.
  void ensureStyleFor(int node);

  /// Brings layout up to date for a read of [node]'s geometry, and as
  /// little else as that allows.
  void ensureLayoutFor(int node);

  /// The border-box width of the element [node] and its width inside its
  /// borders, as `offsetWidth` and `clientWidth` read them, when the host
  /// can work them out laying out no more than they need; `null` leaves the
  /// read to [ensureLayoutFor].
  ({double offset, double client})? widths(int node);

  /// Where the element [node]'s border box sits from the padding edge of
  /// its offset parent, as `offsetLeft` and `offsetTop` read it, when the
  /// host can work it out laying out no more than it needs; `null` leaves
  /// the read to [ensureLayoutFor].
  ({double left, double top})? offsetPosition(int node);

  /// Whether the element [node] is laid out as a box, as a block, an
  /// inline block or a replaced element is, rather than as an inline that
  /// wraps what it holds, or not at all: `width` and `height` of an inline
  /// read as `auto`.
  bool makesBox(int node);

  /// The used value in pixels of the margin, padding or offset [prop] of
  /// the element [node], for a computed value that layout resolves (`auto`
  /// or a percentage), and `null` when [node] is not a box that has one.
  /// The host lays out what the read needs, and no more.
  double? usedLength(int node, int prop);

  /// The tracks the grid container [node] laid out, or `null` when it is
  /// not one that is laid out.
  ({DomTracks columns, DomTracks rows})? gridTracks(int node);

  /// Whether bringing layout up to date now would restyle or lay out what
  /// the view's next frames do anyway, cut to fit them, as while the page
  /// scrolls: work that may wait a frame, as observers' checks may, waits
  /// rather than doing all of it at once.
  bool get layoutOwed;

  /// The border box of [node] in document coordinates, if laid out.
  ({double x, double y, double width, double height})? boundingBox(int node);

  /// The scrolls `scrollIntoView` makes in the scroll containers around
  /// [node] to bring its box into their views, the innermost first, each
  /// aligned as [block] and [inline] (`start`, `center`, `end` or
  /// `nearest`) say along that container's own block and inline axes, and
  /// where the box stands in the document once they are made, as
  /// [boundingBox] answers; nothing is scrolled yet. The page's own scroll
  /// is not among them.
  ({List<DomScrollStep> steps, DomBox? box}) scrollIntoViewSteps(
    int node, {
    required String block,
    required String inline,
  });

  /// An estimate of [node]'s box when the host can tell, without laying the
  /// page out, that the box starts below the document y [y]; `null` when
  /// only [boundingBox] can tell.
  ({double x, double y, double width, double height})? boxBelow(
    int node,
    double y,
  );

  /// Scrolls the viewport to [y]; a [smooth] scroll animates there, as the
  /// page asked with `behavior` or `scroll-behavior`.
  void scrollTo(double y, {bool smooth = false});

  /// Scrolls the viewport across to [x], as `scrollX` counts it.
  void scrollAcrossTo(double x);

  /// The border boxes of [node] in document coordinates, transforms
  /// applied: one per line an inline element spans, one for another box,
  /// none when it makes no box.
  List<DomBox> clientRects(int node);

  /// The bounding box of [node], an element inside an `<svg>`, in its own
  /// user space, before its own transform; `null` when the host does not
  /// lay SVG out or [node] is not shown.
  DomBox? svgUserBox(int node);

  /// The boxes of the text node [node] from [start] to [end] in its data,
  /// one per line, in document coordinates.
  List<DomBox> textRects(int node, int start, int end);

  /// `offsetParent` of [node], or `-1`, and its `offsetLeft`, `offsetTop`,
  /// `offsetWidth` and `offsetHeight`; `null` when it makes no box.
  ({int parent, DomBox box})? offsetGeometry(int node);

  /// `clientLeft`, `clientTop`, `clientWidth` and `clientHeight` of [node].
  DomBox clientBox(int node);

  /// The picture of the `<img>` [node] as `naturalWidth`, `naturalHeight`
  /// and `complete` read it: its own size once it has loaded, and whether
  /// it is done loading, loaded or failed. A picture naming no source is
  /// complete whatever this says.
  ({int width, int height, bool complete}) imageState(int node);

  /// The scroll state of the element box [node], or `null` when it is not
  /// laid out.
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  elementScroll(int node);

  /// The scroll state of the element box [node] that is no scroll
  /// container ([elementScroll] answers `null` for it): never scrolled,
  /// over the scrollable overflow of what it holds; `null` when it is not
  /// laid out as a box of its own.
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  unscrolledOverflow(int node);

  /// Scrolls the element box [node]; a `null` coordinate is left as it is.
  void scrollElementTo(
    int node, {
    double? left,
    double? top,
    bool smooth = false,
  });

  /// Asks the host to repaint soon.
  void requestUpdate();

  /// Where the scroll timeline of [source] (an element, or
  /// [DomTimelineSource.page]), or the view timeline of [subject] when it
  /// is not `-1`, stands now, its view [inset] as `view-timeline-inset`
  /// writes it; `null` when the host lays nothing out.
  DomTimeline? timelineState({
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  });

  /// The scroll container a view timeline of [subject] follows, or
  /// [DomTimelineSource.page].
  int timelineSource(int subject);

  /// The CSS animations of [node] on scroll and view timelines.
  List<DomScrollAnimation> scrollAnimations(int node);

  /// The elements with CSS animations on scroll and view timelines, in
  /// document order.
  List<int> scrollAnimatedNodes();

  /// The transitions and animations on the clock of [node], transitions
  /// first, in the order Chrome keeps them.
  List<DomTimedAnimation> timedAnimations(int node);

  /// The elements with transitions or animations on the clock, in document
  /// order.
  List<int> timedAnimatedNodes();

  /// How the run [id] of a transition or animation that is gone ended:
  /// `finished` or `idle`; `null` when it is not known.
  String? timedEnded(int id);

  /// Pauses, plays, cancels or finishes the animation [key] of [node] (the
  /// [action]), or moves it to [time] milliseconds (`seek`).
  void controlTimedAnimation(
    int node,
    String key,
    String action, {
    double time = 0,
  });

  /// Makes the timeline script built known to the page's animations by
  /// [name], which an `animation-timeline` names it by.
  void defineTimeline(
    String name, {
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  });

  /// Blocking dialogs: `alert`, `confirm`, `prompt`.
  void alert(String message);

  bool confirm(String message);

  String? prompt(String message, String defaultValue);

  /// Whether the host can show the page fullscreen: `fullscreenEnabled`.
  bool get supportsFullscreen;

  /// Asks the host to enter or leave fullscreen. Completes with whether it
  /// did; Esc and the host's own controls end it without a call from here.
  Future<bool> setFullscreen({required bool on});

  /// Navigates, for `location.href = ...` and `window.open`: [newTab]
  /// opens [url] in a tab of its own, which never has an opener, and
  /// [noReferrer] sends no `Referer`, as the `noreferrer` feature asks.
  void navigate(String url, {bool newTab = false, bool noReferrer = false});
}

/// A [DomEnvironment] with fixed values, for tests and headless runs.
final class HeadlessEnvironment implements DomEnvironment {
  HeadlessEnvironment({this.viewportWidth = 800, this.viewportHeight = 600});

  @override
  double viewportWidth;

  @override
  double viewportHeight;

  @override
  double scrollY = 0;

  @override
  double scrollX = 0;

  final List<String> alerts = [];
  final List<String> navigations = [];

  /// How many times script or observers asked for layout, for tests.
  int layoutReads = 0;

  @override
  void ensureLayout() => layoutReads++;

  @override
  void ensureStyleFor(int node) => layoutReads++;

  @override
  void ensureLayoutFor(int node) => layoutReads++;

  @override
  ({double offset, double client})? widths(int node) => null;

  @override
  bool makesBox(int node) => boxes.containsKey(node);

  @override
  double? usedLength(int node, int prop) => null;

  @override
  ({DomTracks columns, DomTracks rows})? gridTracks(int node) => null;

  @override
  ({double left, double top})? offsetPosition(int node) => null;

  /// Whether the host's frames owe layout, as while the page scrolls; set by
  /// tests.
  @override
  bool layoutOwed = false;

  @override
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  elementScroll(int node) => null;

  @override
  ({
    double left,
    double top,
    double width,
    double height,
    double clientWidth,
    double clientHeight,
  })?
  unscrolledOverflow(int node) => null;

  /// Every scroll scripts asked for, the viewport's as node `-1`.
  final List<({int node, double? top, bool smooth})> scrolls = [];

  @override
  void scrollElementTo(
    int node, {
    double? left,
    double? top,
    bool smooth = false,
  }) => scrolls.add((node: node, top: top, smooth: smooth));

  /// Boxes tests give to nodes, in document coordinates.
  final Map<int, ({double x, double y, double width, double height})> boxes =
      {};

  @override
  ({double x, double y, double width, double height})? boundingBox(int node) =>
      boxes[node];

  /// No box scrolls without layout: the element's box is as it stands.
  @override
  ({List<DomScrollStep> steps, DomBox? box}) scrollIntoViewSteps(
    int node, {
    required String block,
    required String inline,
  }) => (steps: const [], box: boundingBox(node));

  @override
  ({double x, double y, double width, double height})? boxBelow(
    int node,
    double y,
  ) => null;

  /// One box per element, as if every element made one: the box a test
  /// gave it, else an empty one at the origin.
  @override
  List<DomBox> clientRects(int node) => [
    boxes[node] ?? (x: 0, y: 0, width: 0, height: 0),
  ];

  @override
  DomBox? svgUserBox(int node) => null;

  @override
  List<DomBox> textRects(int node, int start, int end) => const [];

  @override
  ({int parent, DomBox box})? offsetGeometry(int node) => switch (boxes[node]) {
    final box? => (parent: -1, box: box),
    null => null,
  };

  @override
  ({int width, int height, bool complete}) imageState(int node) =>
      (width: 0, height: 0, complete: false);

  @override
  DomBox clientBox(int node) => switch (boxes[node]) {
    final box? => (x: 0, y: 0, width: box.width, height: box.height),
    null => (x: 0, y: 0, width: 0, height: 0),
  };

  @override
  void scrollTo(double y, {bool smooth = false}) {
    scrollY = y;
    scrolls.add((node: -1, top: y, smooth: smooth));
  }

  @override
  void scrollAcrossTo(double x) => scrollX = x;

  @override
  void requestUpdate() {}

  @override
  DomTimeline? timelineState({
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  }) => null;

  @override
  int timelineSource(int subject) => DomTimelineSource.page;

  @override
  List<DomScrollAnimation> scrollAnimations(int node) => const [];

  @override
  List<int> scrollAnimatedNodes() => const [];

  @override
  List<DomTimedAnimation> timedAnimations(int node) => const [];

  @override
  List<int> timedAnimatedNodes() => const [];

  @override
  String? timedEnded(int id) => null;

  @override
  void controlTimedAnimation(
    int node,
    String key,
    String action, {
    double time = 0,
  }) {}

  @override
  void defineTimeline(
    String name, {
    required int source,
    required int subject,
    required bool vertical,
    String inset = 'auto',
  }) {}

  @override
  void alert(String message) => alerts.add(message);

  @override
  bool confirm(String message) => true;

  @override
  String? prompt(String message, String defaultValue) => defaultValue;

  @override
  bool supportsFullscreen = false;

  /// What the host answers a request to enter fullscreen.
  bool fullscreenAnswer = true;

  /// Every request to enter (`true`) or leave (`false`) fullscreen.
  final List<bool> fullscreenCalls = [];

  @override
  Future<bool> setFullscreen({required bool on}) async {
    fullscreenCalls.add(on);
    return fullscreenAnswer;
  }

  /// The tabs `window.open` opened, in order.
  final List<({String url, bool noReferrer})> tabs = [];

  @override
  void navigate(String url, {bool newTab = false, bool noReferrer = false}) {
    if (newTab) {
      tabs.add((url: url, noReferrer: noReferrer));
      return;
    }
    navigations.add(url);
  }
}

/// Shared state of the DOM bindings.
final class DomContext {
  DomContext({
    required this.vm,
    required this.arena,
    required this.environment,
    this.styles,
    HtmlParser? parser,
  }) : parser = parser ?? HtmlParser(arena),
       selectors = SelectorParser(arena.atoms),
       matcher = SelectorMatcher(arena);

  final Interpreter vm;
  final DocumentArena arena;
  final DomEnvironment environment;
  final StyleEngine? styles;

  /// Checks and writes declaration values for `element.style`.
  late final SpecifiedValue specifiedValue = SpecifiedValue(arena.atoms);

  /// Physical pixels per CSS pixel, for `window.devicePixelRatio`.
  double devicePixelRatio = 1;
  final HtmlParser parser;

  /// Moves the children of every `<template>` under a node into its content
  /// fragment. The node tree edits that parse markup call it afterwards.
  void Function(int root) adoptTemplates = _ignoreNode;

  /// The content fragment of a `<template>` node, created on first use.
  int Function(int node) templateContent = _sameNode;

  /// `super()` in a custom element: the element a constructor call makes.
  Object? Function(JsObject target)? constructHtmlElement;

  /// An instance of the custom element defined for a tag, or `null`.
  Object? Function(int tag) createCustom = _noCustom;

  /// Runs queued custom element callbacks.
  void Function() flushReactions = _noReactions;

  /// Markup was parsed straight into a node; custom elements may now be
  /// connected.
  void Function(int root) markParsed = _ignoreNode;

  /// Makes the wrapper of a `<form>`, which answers its controls' names.
  JsDomNode Function(JsObject proto, int node)? formWrapper;

  /// Resets [form] the way `form.reset()` does: a `reset` event, then the
  /// controls' defaults unless it was cancelled.
  void Function(int form)? resetForm;

  /// The `<script>` elements script made with `createElement`, whose `async`
  /// reads true until script sets it, as the platform's force-async flag has
  /// it.
  final Set<int> forcedAsyncScripts = {};

  /// A form reset reached the form-associated custom element [node].
  void Function(int node)? onCustomControlReset;

  /// Submits [form] the way `form.requestSubmit(submitter)` does: the
  /// controls are checked, then a `submit` event, then the host submits.
  void Function(int form, int submitter)? requestSubmit;

  /// Told just before [node] leaves its parent, for node iterators.
  void Function(int node)? beforeRemove;

  /// The node being removed and its siblings before it left, for the
  /// mutation records of the removal.
  ({int node, int previous, int next})? removing;

  /// Runs [body], which replaces the children of the parent, as one change.
  void Function(int parent, void Function() body) batchChildren = _runBatch;

  /// Told that a text or comment node's data changed from the old value.
  void Function(int node, String oldValue)? onCharacterData;

  /// Told when the data of a text or comment [node] changes: [count] code
  /// units from [offset] were replaced by [inserted] new ones.
  void Function(int node, int offset, int count, int inserted)? onReplaceData;

  /// The part of [node]'s data its next data change replaces, when it is
  /// not the whole of it (`insertData`, `deleteData` and the like).
  ({int node, int offset, int count})? pendingDataEdit;

  /// Fires `formdata` at [form] once `new FormData(form)` collected it.
  void Function(int form, JsObject formData)? onFormData;

  /// Moves [child] under [parent] before [reference] (the end when it is
  /// `noNode`) the way `insertBefore` does, with observers and child lists
  /// told. Set by the node API.
  late void Function(int parent, int child, int reference) insertChild;

  /// Takes [node] out of its parent the way `removeChild` does.
  late void Function(int node) removeNode;

  /// Replaces the children of [node] with one text node, as `textContent`.
  late void Function(int node, String text) setText;
  final SelectorParser selectors;
  final SelectorMatcher matcher;

  late JsObject nodeProto;
  late JsObject elementProto;

  /// `HTMLElement.prototype` and `SVGElement.prototype`, under which each
  /// tag's own prototype sits in [tagProtos].
  late JsObject htmlElementProto;
  late JsObject svgElementProto;
  final Map<int, JsObject> tagProtos = {};
  late JsObject textProto;
  late JsObject commentProto;
  late JsObject characterDataProto;
  late JsObject fragmentProto;
  late JsObject documentProto;

  /// `HTMLDocument.prototype`, the prototype of document nodes.
  late JsObject htmlDocumentProto;
  late JsObject nodeListProto;
  late JsObject htmlCollectionProto;

  /// The wrapper of each node by index, filled as script reaches nodes; a
  /// list rather than a map, since walks wrap every node they pass.
  final List<JsDomNode?> _wrappers = [];
  final Map<String, List<ComplexSelector>> _selectorCache = {};

  /// Called whenever a script changes the document.
  void Function()? onMutation;

  /// Called when `<style>` or stylesheet `<link>` content changed.
  void Function()? onStyleSheetsChanged;

  /// Runs [body] the way an event handler runs: with its own instruction
  /// budget, errors reported, and microtasks drained afterwards.
  void Function(void Function() body)? runCallback;

  /// Makes a `DOMRect`, once the geometry classes are installed.
  JsObject Function(double x, double y, double width, double height)? makeRect;

  /// What `getBoundingClientRect` makes of [rects]: nothing at the origin,
  /// the first when none has an area, else the bounds of those that have.
  static DomBox boundsOf(List<DomBox> rects) {
    const empty = (x: 0.0, y: 0.0, width: 0.0, height: 0.0);
    if (rects.isEmpty) return empty;
    final sized = [
      for (final rect in rects)
        if (rect.width != 0 && rect.height != 0) rect,
    ];
    if (sized.isEmpty) return rects.first;
    var left = sized.first.x;
    var top = sized.first.y;
    var right = left + sized.first.width;
    var bottom = top + sized.first.height;
    for (final rect in sized.skip(1)) {
      left = math.min(left, rect.x);
      top = math.min(top, rect.y);
      right = math.max(right, rect.x + rect.width);
      bottom = math.max(bottom, rect.y + rect.height);
    }
    return (x: left, y: top, width: right - left, height: bottom - top);
  }

  /// [rects] in viewport coordinates, as `getClientRects` lists them.
  JsObject rectList(List<DomBox> rects) =>
      vm.newArray([for (final rect in rects) viewportRect(rect)]);

  /// A `DOMRect` of the document box [box] in viewport coordinates.
  JsObject viewportRect(DomBox box) {
    final x = box.x;
    final y = box.y - environment.scrollY;
    final width = box.width;
    final height = box.height;
    if (makeRect case final make?) return make(x, y, width, height);
    final rect = vm.newObject();
    rect.put('x', x);
    rect.put('y', y);
    rect.put('width', width);
    rect.put('height', height);
    rect.put('top', y);
    rect.put('left', x);
    rect.put('right', x + width);
    rect.put('bottom', y + height);
    return rect;
  }

  /// Page time in milliseconds.
  double Function()? now;

  /// Reads a script file the host can serve, for `Worker` and
  /// `importScripts`; `null` when it cannot.
  String? Function(String url)? loadScript;

  /// Runs [action] as its own task after [delay] milliseconds of page time.
  void Function(void Function() action, int delay)? schedule;

  /// Where a policy violation goes instead of the page's document while a
  /// worker is being judged: the worker hears its own.
  void Function(Map<String, Object?> fields)? violationSink;

  /// Called when a script gives or takes focus; `noNode` clears it.
  void Function(int node)? onFocus;

  /// The element inside [root] that takes focus when a dialog or popover
  /// opens: one that asks for it with `autofocus`, or, unless
  /// [autofocusOnly], the first that can hold focus. `noNode` when none.
  int Function(int root, {bool autofocusOnly})? focusDelegate;

  /// Runs the activation behavior of a button that invokes a popover or
  /// dialog; returns whether it did.
  bool Function(int node)? activateInvoker;

  /// Runs what a button with `command` and `commandfor` does when pressed;
  /// returns whether it took the press.
  bool Function(int node)? activateCommand;

  /// Called for `element.click()`; returns whether the host clicked it.
  bool Function(int node)? onClick;

  /// Clicks a node when there is no host to do it.
  void Function(int node)? clickWithoutHost;

  /// Called for `form.submit()`.
  void Function(int node)? onSubmit;

  /// Called when `onclick`-style attributes appear.
  void Function(int node, String eventName)? onInlineHandler;

  /// Called after a node is attached to the document, for dynamic scripts.
  void Function(int node)? onNodeInserted;

  /// Makes the rendering context of a `<canvas>` for `getContext(type)`.
  Object? Function(int node, String type)? onGetContext;

  /// The `data:` URL of a `<canvas>`'s pixels for `toDataURL(type)`, or
  /// `null` when the host cannot read them.
  String? Function(int node, String type)? onCanvasDataUrl;

  /// Called when an image's `src` is set from script, so the host can load it
  /// and fire `load` or `error`.
  void Function(int node, String source)? onImageSource;

  /// Called when `document.title` is set.
  void Function(String title)? onTitleChanged;

  /// The focused element, for `document.activeElement`.
  int Function()? activeElement;

  /// Element under a viewport point, for `document.elementFromPoint`.
  int Function(double x, double y)? hitTest;

  /// Makes an event object for `document.createEvent`.
  Object? Function(String type)? createEvent;

  /// The `document` wrapper, set once the DOM is installed.
  late JsDomNode document;

  /// The cookies `document.cookie` reads and writes; without them the
  /// document has none and keeps none.
  DocumentCookies? cookies;

  var baseUrl = 'about:blank';

  /// The `<script>` element running now, for `document.currentScript`.
  int currentScript = DocumentArena.noNode;

  /// Whether the page is shown, for `document.visibilityState`.
  var visible = true;

  /// Whether the document was parsed in quirks mode.
  var quirks = false;
  var readyState = 'loading';

  AtomTable get atoms => arena.atoms;

  /// The JavaScript object for [node], or `null` for no node.
  Object? wrap(int node) {
    if (node == DocumentArena.noNode) return null;
    final known = _wrappers;
    if (node < known.length) {
      final existing = known[node];
      if (existing != null) return existing;
    }
    final tag = arena.tagAtom[node];
    final proto = switch (tag) {
      Atoms.document => htmlDocumentProto,
      Atoms.text => textProto,
      Atoms.comment => commentProto,
      _ => tagProtos[tag] ?? htmlElementProto,
    };
    final wrapper = switch ((tag, formWrapper)) {
      (Atoms.form, final make?) => make(proto, node),
      _ => JsDomNode(proto, node),
    };
    if (node >= known.length) {
      known.length = node + 1 + (node >> 3);
    }
    known[node] = wrapper;
    return wrapper;
  }

  /// The arena node behind a script value, or [DocumentArena.noNode].
  int unwrap(Object? value) {
    if (value is JsDomNode) return value.id;
    return DocumentArena.noNode;
  }

  int requireNode(Object? value, [String what = 'argument']) {
    final node = unwrap(value);
    if (node == DocumentArena.noNode) {
      vm.throwError(
        'TypeError',
        "Failed to execute: parameter 1 is not of type 'Node'.",
      );
    }
    return node;
  }

  List<ComplexSelector> parseSelector(String text) {
    final cached = _selectorCache[text];
    if (cached != null) return cached;
    final parsed = selectors.parseList(text);
    if (parsed.isEmpty) {
      vm.throwDomError('SyntaxError', "'$text' is not a valid selector.");
    }
    if (_selectorCache.length > 512) _selectorCache.clear();
    return _selectorCache[text] = parsed;
  }

  /// Whether [node] matches one of [list]. [scope] is what `:scope` stands
  /// for, the element a query was called on.
  bool matches(
    int node,
    List<ComplexSelector> list, {
    int scope = DocumentArena.noNode,
  }) {
    final saved = matcher.scope;
    // On the document itself `:scope` is the root element.
    matcher.scope = switch (scope) {
      0 => DocumentArena.noNode,
      _ => scope,
    };
    try {
      for (final selector in list) {
        // A pseudo-element is no element a query can find.
        if (_namesGeneratedBox(selector)) continue;
        if (matcher.matches(selector, node)) return true;
      }
      return false;
    } finally {
      matcher.scope = saved;
    }
  }

  static bool _namesGeneratedBox(ComplexSelector selector) =>
      switch (selector.pseudoElement) {
        PseudoElement.before ||
        PseudoElement.after ||
        PseudoElement.marker ||
        PseudoElement.backdrop ||
        PseudoElement.placeholder ||
        PseudoElement.selection ||
        PseudoElement.firstLine ||
        PseudoElement.sliderTrack ||
        PseudoElement.sliderThumb => true,
        _ => false,
      };

  /// Marks the document changed and tells the host.
  void changed() {
    flushReactions();
    onMutation?.call();
    environment.requestUpdate();
  }

  /// Whether [node] is attached to the document.
  bool isConnected(int node) => arena.isConnected(node);

  late final int _fragmentTag = arena.atoms.intern('#fragment');

  /// Whether [node] is a document fragment or a shadow root: a container
  /// that is a node but not an element.
  bool isFragmentLike(int node) =>
      arena.tagAtom[node] == _fragmentTag ||
      arena.tagAtom[node] == arena.shadow.rootTag;

  /// Elements under [root] in document order. The tree must not change
  /// while it is walked; use [elementsUnderLive] when the loop runs script.
  Iterable<int> elementsUnder(int root) => ElementWalk(arena, root);

  /// Elements under [root] in document order, tolerating changes made between
  /// steps: each step reads the links as they are then.
  Iterable<int> elementsUnderLive(int root) sync* {
    var child = arena.firstChildIdx[root];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) {
        yield child;
        yield* elementsUnderLive(child);
      }
      child = arena.nextSiblingIdx[child];
    }
  }

  int documentElement([int root = 0]) {
    var child = arena.firstChildIdx[root];
    while (child != DocumentArena.noNode) {
      if (arena.isElement(child)) return child;
      child = arena.nextSiblingIdx[child];
    }
    return DocumentArena.noNode;
  }

  int _childWithTag(int parent, int tag) {
    if (parent == DocumentArena.noNode) return DocumentArena.noNode;
    var child = arena.firstChildIdx[parent];
    while (child != DocumentArena.noNode) {
      if (arena.tagAtom[child] == tag) return child;
      child = arena.nextSiblingIdx[child];
    }
    return DocumentArena.noNode;
  }

  int body([int root = 0]) => _childWithTag(documentElement(root), Atoms.body);

  int head([int root = 0]) => _childWithTag(documentElement(root), Atoms.head);

  String tagName(int node) => arena.atoms.resolve(arena.tagAtom[node]);

  /// Whether [node] is one of the SVG elements.
  bool isSvg(int node) {
    final proto = tagProtos[arena.tagAtom[node]];
    return identical(proto?.proto, svgElementProto) ||
        identical(proto?.proto?.proto, svgElementProto);
  }

  /// What a scroll method returns: as in Chrome, a promise settled with
  /// `{interrupted: false}`.
  JsPromise scrollDone() {
    final promise = vm.newPromise();
    final result = vm.newObject()..put('interrupted', false);
    vm.resolvePromise(promise, result);
    return promise;
  }

  /// Elements of XML documents `DOMParser` built, whose names keep their
  /// case.
  final Set<int> xmlElements = {};

  /// `tagName` as script sees it: upper case for HTML, as written for SVG
  /// and XML.
  String displayName(int node) => switch (xmlElements.contains(node)) {
    true => tagName(node),
    false => switch (_inSvg(node)) {
      true => SvgNames.element(tagName(node)),
      false => tagName(node).toUpperCase(),
    },
  };

  /// `localName` as script sees it: an SVG element's in its mixed case.
  String localName(int node) => switch (_inSvg(node)) {
    true => SvgNames.element(tagName(node)),
    false => tagName(node),
  };

  bool _inSvg(int node) => isSvg(node) || SvgNames.inSvg(arena, node);

  /// The stored name of the attribute script names [written] on [node], or
  /// null when it names none. An HTML element's names are matched in any
  /// case; an SVG element's only as spelled (`viewBox`, never `viewbox`),
  /// while the parser keeps every name in lower case. A name spelled
  /// otherwise than any SVG attribute (`Foo`) is kept as written.
  String? attributeKey(int node, String written) {
    if (xmlElements.contains(node)) return written;
    final lower = written.toLowerCase();
    if (!_inSvg(node)) return lower;
    final spelled = SvgNames.attribute(lower);
    if (spelled == written) return lower;
    if (spelled != lower && written == lower) return null;
    return written;
  }

  JsArray arrayOfNodes(Iterable<int> nodes) =>
      vm.newArray([for (final node in nodes) wrap(node)]);

  /// A static `NodeList` of [nodes], as `querySelectorAll` returns.
  JsNodeCollection nodeList(Iterable<int> nodes) => JsNodeCollection(
    nodeListProto,
    this,
    isHtmlCollection: false,
    items: List<int>.of(nodes),
  );

  /// Tree changes that were only the creation of detached nodes, which no
  /// live list can hold yet.
  int _detachedBumps = 0;

  /// A number that changes whenever the tree changes in a way a live list
  /// could show: creating a node that is not in the tree yet is not one.
  int get treeStamp => arena.structureVersion - _detachedBumps;

  int _createDetached(int Function() create) {
    final before = arena.structureVersion;
    final node = create();
    _detachedBumps += arena.structureVersion - before;
    return node;
  }

  /// A new element outside the tree.
  int createDetachedElement(int tag) =>
      _createDetached(() => arena.createElement(tag));

  /// A new text node outside the tree.
  int createDetachedText(String text) =>
      _createDetached(() => arena.createTextNode(text));

  /// A new comment outside the tree.
  int createDetachedComment(String text) =>
      _createDetached(() => arena.createComment(text));

  /// A live `NodeList` that selects its nodes again after document changes.
  JsNodeCollection liveNodeList(
    List<int> Function() select, {
    bool attributeSensitive = true,
  }) => JsNodeCollection(
    nodeListProto,
    this,
    isHtmlCollection: false,
    select: select,
    attributeSensitive: attributeSensitive,
  );

  /// A live `HTMLCollection`.
  JsNodeCollection htmlCollection(
    List<int> Function() select, {
    bool attributeSensitive = true,
  }) => JsNodeCollection(
    htmlCollectionProto,
    this,
    isHtmlCollection: true,
    select: select,
    attributeSensitive: attributeSensitive,
  );
}

void _ignoreNode(int node) {}

void _runBatch(int parent, void Function() body) => body();

int _sameNode(int node) => node;

Object? _noCustom(int tag) => null;

void _noReactions() {}
