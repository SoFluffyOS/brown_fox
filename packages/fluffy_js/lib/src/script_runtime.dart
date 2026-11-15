import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/src/builtins/builtins.dart';
import 'package:fluffy_js/src/compile/script_compile_worker.dart';
import 'package:fluffy_js/src/dom/abort_api.dart';
import 'package:fluffy_js/src/dom/animation_api.dart';
import 'package:fluffy_js/src/dom/click_activation.dart';
import 'package:fluffy_js/src/dom/crypto_api.dart';
import 'package:fluffy_js/src/dom/cssom_api.dart';
import 'package:fluffy_js/src/dom/custom_elements.dart';
import 'package:fluffy_js/src/dom/document_extras.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/elements/elements.dart';
import 'package:fluffy_js/src/dom/event_api.dart';
import 'package:fluffy_js/src/dom/event_dispatcher.dart';
import 'package:fluffy_js/src/dom/event_target.dart';
import 'package:fluffy_js/src/dom/fonts_api.dart';
import 'package:fluffy_js/src/dom/geometry_api.dart';
import 'package:fluffy_js/src/dom/history_api.dart';
import 'package:fluffy_js/src/dom/image_bitmap_api.dart';
import 'package:fluffy_js/src/dom/image_data_api.dart';
import 'package:fluffy_js/src/dom/interface_tags.dart';
import 'package:fluffy_js/src/dom/navigator_api.dart';
import 'package:fluffy_js/src/dom/network_api.dart';
import 'package:fluffy_js/src/dom/node_api.dart';
import 'package:fluffy_js/src/dom/node_constants.dart';
import 'package:fluffy_js/src/dom/observers.dart';
import 'package:fluffy_js/src/dom/performance_api.dart';
import 'package:fluffy_js/src/dom/pointer_api.dart';
import 'package:fluffy_js/src/dom/range_api.dart';
import 'package:fluffy_js/src/dom/shadow_api.dart';
import 'package:fluffy_js/src/dom/sliced_dispatch.dart';
import 'package:fluffy_js/src/dom/style_api.dart';
import 'package:fluffy_js/src/dom/task_wake.dart';
import 'package:fluffy_js/src/dom/timers.dart';
import 'package:fluffy_js/src/dom/top_layer_api.dart';
import 'package:fluffy_js/src/dom/traversal_api.dart';
import 'package:fluffy_js/src/dom/typed_om.dart';
import 'package:fluffy_js/src/dom/url_api.dart';
import 'package:fluffy_js/src/dom/url_pattern_api.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/dom/window_extras.dart';
import 'package:fluffy_js/src/dom/window_messaging.dart';
import 'package:fluffy_js/src/dom/xml_serializer.dart';
import 'package:fluffy_js/src/dom/xpath_api.dart';
import 'package:fluffy_js/src/extension/extension.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';
import 'package:fluffy_js/src/module_loader.dart';
import 'package:fluffy_js/src/page_scripts.dart';
import 'package:fluffy_js/src/task_gate.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The page's script environment: an interpreter with the DOM, events,
/// timers and browser globals bound to a fluffy arena. It is the document's
/// [ScriptHost]: it delivers events to listeners and runs timers when the
/// widget ticks it.
final class ScriptRuntime
    implements
        ScriptHost,
        EventPathHost,
        SelectionHost,
        SelectionSource,
        DisplayHost,
        TaskHost,
        StyleSheetHost,
        TopLayerHost {
  ScriptRuntime({
    required this.arena,
    required this.environment,
    this.styles,
    double Function()? clock,
    this.scriptBudget = 30000000,
    this.callbackBudget = 6000000,
    this.allocationBudget = PageLimits.scriptAllocationUnits,
    this.nodesPerTask = PageLimits.nodesPerTask,
    String baseUrl = 'about:blank',
    this.extensions = const [],
    HostServices? hostServices,
  }) : hostServices = hostServices ?? HostServices() {
    final stopwatch = Stopwatch()..start();
    _clock = clock ?? (() => stopwatch.elapsedMicroseconds / 1000);
    _pageClock = clock;
    PendingFill.whileSetting(() => _install(baseUrl));
  }

  /// Builds the page's script world. Built-in methods are made when a
  /// script first touches the object that holds them (see [PendingFill]).
  void _install(String baseUrl) {
    vm = Interpreter()..installBuiltins();
    // A page run on a clock of the host's reads the date on it too, as a
    // browser's virtual time moves both.
    if (_pageClock case final pageClock?) {
      final origin =
          DateTime.now().millisecondsSinceEpoch.toDouble() - pageClock();
      vm.epochNow = () => origin + pageClock();
    }
    _gate = TaskGate(vm, _resumeTask);
    final builtinNames = InterfaceTags.namesOf(vm.globalObject);
    vm.onConsole = _console;
    vm.onUnhandledRejection = _unhandledRejection;
    ctx = DomContext(
      vm: vm,
      arena: arena,
      environment: environment,
      styles: styles,
    )..baseUrl = baseUrl;
    ctx.runCallback = (body) =>
        _task(callbackBudget, body, name: 'event handler');
    ctx.onMutation = () => onChanged?.call();
    ctx.onStyleSheetsChanged = () => onStyleSheetsChanged?.call();
    ctx.onGetContext = (node, type) => onGetContext?.call(node, type);
    ctx.onCanvasDataUrl = (node, type) => onCanvasDataUrl?.call(node, type);
    ctx.onImageSource = (node, source) => onImageSource?.call(node, source);
    ctx.onFocus = (node) => onFocusRequest?.call(node);
    ctx.onClick = (node) => onClickRequest?.call(node) ?? false;
    ctx.onSubmit = (node) => onSubmitRequest?.call(node);
    ctx.onTitleChanged = (title) => onTitleChanged?.call(title);
    ctx.onNodeInserted = _nodeInserted;
    ctx.onInlineHandler = _markInlineHandler;
    ctx.activeElement = () => activeElement?.call() ?? DocumentArena.noNode;
    ctx.focusDelegate = (root, {autofocusOnly = false}) =>
        focusDelegate?.call(root, autofocusOnly: autofocusOnly) ??
        DocumentArena.noNode;
    ctx.hitTest = (x, y) => hitTest?.call(x, y) ?? DocumentArena.noNode;

    NodeApi(ctx).install();
    final styleApi = StyleApi(ctx)..install();
    DocumentExtras(ctx).install();
    XmlSerializerApi(ctx).install();
    registry = ListenerRegistry(ctx)..compileAttribute = _attributeHandler;
    events = EventApi(ctx, registry)
      ..clock = _clock
      ..install();
    events.dispatchSynthetic = _dispatchSynthetic;
    events.dispatchWindow = dispatchWindowEvent;
    eventTargets = EventTargets(ctx, events)
      ..reportError = _uncaught
      ..holdsWhileBusy = ((dispatch) => _gate.hold(dispatch))
      ..install();
    exceptions = DomExceptionApi(ctx)..install();
    abort = AbortApi(ctx, eventTargets, exceptions)..install();
    customElements = CustomElementsApi(ctx, exceptions)
      ..reportError = _uncaught
      ..install();
    GeometryApi(ctx).install();
    imageData = ImageDataApi(vm)..install();
    imageBitmaps = ImageBitmapApi(ctx, imageData, _runLater)..install();
    TraversalApi(ctx).install();
    XPathApi(ctx, exceptions).install();
    ranges = RangeApi(ctx, exceptions)..install();
    final typedOm = TypedOm(vm)..install();
    cssom = CssomApi(ctx, exceptions, styleApi, typedOm)
      ..readSheet = ((href) => resolveScript?.call(href))
      ..install();
    fonts = FontsApi(ctx, eventTargets, exceptions, _runLater)..install();
    shadow = ShadowApi(ctx, exceptions, events)..install();
    cssom.installRootAdopted(shadow.rootProto);
    ElementsApi(
      ctx,
      eventTargets,
      _dispatchSynthetic,
      exceptions,
      customElements,
    ).install();
    topLayer = TopLayerApi(ctx, eventTargets, _dispatchSynthetic)..install();
    pointerApi = PointerApi(ctx, events)..install();
    arena.pointers.isSecure = () => isSecureContext(ctx.baseUrl);
    ctx.clickWithoutHost = ClickActivation(
      ctx,
      events,
      eventTargets,
      _dispatchSynthetic,
    ).click;
    dispatcher = EventDispatcher(
      arena: arena,
      registry: registry,
      shadow: shadow,
      runListener: _runListener,
    );
    ctx.flushReactions = () {
      customElements.drain();
      shadow.flushSoon();
    };
    ctx.document = ctx.wrap(0) as JsDomNode;
    timers = TimerQueue(vm, () => _virtualMs);
    _wake = TaskWake(
      timers: timers,
      runTimer: _runTimer,
      canRun: () => !_frozen && !_leaving && !_disposed && !_gate.isBusy,
      holdsThrottled: () => !ctx.visible,
    );
    timers
      ..onDueNow = _wake.wake
      ..onSet = _timerSet
      ..waits = (() => _gate.isBusy);
    ctx.now = () => _virtualMs;
    ctx.loadScript = (url) => resolveScript?.call(url);
    ctx.schedule = (action, delay) => timers.setTimeout(
      vm.makeNative('', (_, _) {
        _task(callbackBudget, action, name: 'async result');
        return undefined;
      }),
      delay,
      const [],
      repeat: false,
    );
    window = WindowApi(ctx, timers, eventTargets, clock: _clock)
      ..runLater = _runLater
      ..computedStyleOf = styleApi.computed
      ..mediaEnvironment = (() =>
          styles?.environment ??
          MediaEnvironment(
            width: environment.viewportWidth,
            height: environment.viewportHeight,
          ))
      ..install();
    UrlApi(ctx).install();
    UrlPatternApi(ctx).install();
    network = NetworkApi(ctx, window, eventTargets, abort, exceptions)
      ..install();
    HistoryApi(ctx, eventTargets, exceptions, dispatchWindowEvent).install();
    CryptoApi(ctx, exceptions).install();
    NavigatorApi(ctx, eventTargets, exceptions).install();
    WindowExtras(ctx, eventTargets, exceptions, timers).install();
    vm.method(vm.globalObject, 'reportError', (_, args) {
      _uncaught(args.isEmpty ? undefined : args.first);
      return undefined;
    }, arity: 1);
    PerformanceApi(ctx, eventTargets, exceptions, clock: _clock).install();
    WindowMessaging(ctx, eventTargets, dispatchWindowEvent).install();
    AnimationApi(ctx, eventTargets, exceptions, cssom, typedOm).install();
    _windowHandlers();
    observers = ObserverHub(ctx, _clock)
      ..runTask = ((body) => _task(callbackBudget, body, name: 'observer'))
      ..install();
    ctx
      ..batchChildren = observers.batchChildren
      ..onCharacterData = observers.characterDataChanged;
    arena.onMutation = (kind, target, related, name, oldValue) {
      if (kind == DocumentArena.mutationCharacterData) {
        observers.characterDataChanged(target, oldValue ?? '');
        return;
      }
      if (kind == DocumentArena.mutationChildAdded) {
        ranges.childInserted(target, related);
      }
      final isAttribute = kind == DocumentArena.mutationAttribute;
      if (isAttribute && arena.topLayer.isNotEmpty) {
        topLayer.attributeChanged(target, name);
      }
      if (isAttribute) topLayer.commands.attributeChanged(target, name);
      observers.onArenaMutation(kind, target, related, name, oldValue);
      customElements.onArenaMutation(kind, target, related, name, oldValue);
      final isImageSource =
          kind == DocumentArena.mutationAttribute &&
          switch (arena.tagAtom[target]) {
            Atoms.img => name == Atoms.srcAttr,
            final tag => tag == _svgImageAtom && _namesSvgPicture(name),
          };
      if (isImageSource) {
        onImageSource?.call(target, arena.attribute(target, name) ?? '');
      }
    };
    vm.hostInspector = _inspectHost;
    modules =
        ModuleLoader(
            vm,
            () => ctx.baseUrl,
            (url) => (resolveModule ?? resolveScript)?.call(url),
          )
          ..runTask = ((action) => _runLater(action))
          ..compileSlice = (() => scriptSlice);
    modules.fetch = (url, done) {
      final loader = loadModuleAsync ?? loadScriptAsync;
      if (loader == null) {
        done(null);
        return;
      }
      loader(url, (text) {
        if (_disposed) return;
        done(text);
      });
    };
    vm.globalObject.put(
      '*dynamicImport',
      vm.makeNative(
        'import',
        (_, args) => modules.dynamicImport(
          vm.toStringValue(args.isEmpty ? undefined : args.first),
          '',
        ),
        arity: 1,
      ),
    );
    vm.globalObject.nonEnumerable = {
      ...?vm.globalObject.nonEnumerable,
      '*dynamicImport',
    };
    realm = ScriptRealm(
      ctx: ctx,
      eventTargets: eventTargets,
      exceptions: exceptions,
      timers: timers,
      window: window,
      network: network,
      runLater: _runLater,
      dispatchEvent: dispatchEvent,
      dispatchWindowEvent: dispatchWindowEvent,
      host: hostServices,
    );
    for (final extension in extensions) {
      extension.install(realm);
    }
    NodeConstants(ctx).install();
    InterfaceTags(ctx, eventTargets.proto).install(builtinNames);
  }

  /// The optional API groups the host added, installed in this order.
  final List<ScriptExtension> extensions;

  /// What the host lends [extensions]: its sockets, cookies, clipboard and
  /// word that it left fullscreen. Each extension reads it when a page uses
  /// it, so a host may fill it after the runtime is built.
  final HostServices hostServices;

  /// What [extensions] were installed into.
  late final ScriptRealm realm;

  /// The state of an installed extension that is a [T], or `null` when no
  /// extension provided one.
  T? extension<T extends Object>() => realm.find<T>();

  final DocumentArena arena;
  final DomEnvironment environment;
  final StyleEngine? styles;

  /// Instruction budget for a script run, and for each callback.
  final int scriptBudget;
  final int callbackBudget;

  /// Units of allocation each task may make (see [Interpreter.charge]), and
  /// the nodes each may add to the document.
  int allocationBudget;
  int nodesPerTask;

  late final double Function() _clock;

  /// The clock the host gave, if any.
  double Function()? _pageClock;

  /// The SVG `<image>` element, whose `href` names a picture as an
  /// `<img>`'s `src` does.
  late final int _svgImageAtom = arena.atoms.intern('image');
  late final int _xlinkHrefAtom = arena.atoms.intern('xlink:href');

  bool _namesSvgPicture(int attribute) =>
      attribute == Atoms.hrefAttr || attribute == _xlinkHrefAtom;
  late final Interpreter vm;
  late final DomContext ctx;
  late final ListenerRegistry registry;
  late final EventDispatcher dispatcher;
  late final EventApi events;
  late final EventTargets eventTargets;
  late final DomExceptionApi exceptions;

  /// The `ImageData` class, for hosts that read or write pixels.
  late final ImageDataApi imageData;

  /// `ImageBitmap` and `createImageBitmap`; a canvas host sets its reader.
  late final ImageBitmapApi imageBitmaps;
  late final CustomElementsApi customElements;

  /// Dialogs and popovers.
  late final TopLayerApi topLayer;
  late final PointerApi pointerApi;
  late final ShadowApi shadow;
  late final AbortApi abort;
  late final CssomApi cssom;

  /// `document.fonts` and `FontFace`; the host gives it the page's fonts.
  late final FontsApi fonts;
  late final RangeApi ranges;
  late final TimerQueue timers;
  late final WindowApi window;
  late final NetworkApi network;
  late final ObserverHub observers;

  /// Loads `<script type="module">` code and what it imports.
  late final ModuleLoader modules;
  var _inlineModules = 0;

  /// Receives `console.*` output.
  void Function(String level, String text)? onConsole;

  /// Receives uncaught errors and warnings as readable messages.
  void Function(String message, {required bool isError})? onReport;

  /// Called when a script changed the document.
  void Function()? onChanged;

  /// How long the document's scripts may run in one event-loop task before
  /// the rest continue in the next, so input is not held behind all of
  /// them; `null` runs every script that can run at once.
  Duration? scriptSlice;

  /// How long script may run in one event-loop turn before the task is
  /// stopped and carries on in the next, after frames and input; `null`
  /// runs each task to its end at once. Only a host that runs the event
  /// loop for real sets it.
  Duration? get taskSlice => _gate.slice;

  set taskSlice(Duration? value) => _gate.slice = value;

  /// Script time the turns from one frame to the next may take in all while
  /// the view moves; see [TaskGate.frameShare].
  Duration? get frameShare => _gate.frameShare;

  set frameShare(Duration? value) => _gate.frameShare = value;

  late final TaskGate _gate;

  /// Whether something waits for the event loop, such as a frame the view
  /// asked for; while nothing does, a task runs on past [taskSlice], up to
  /// [longTaskSlice] a turn. Unset, every slice ends a turn.
  /// The longest a task runs in one turn while nothing waits for it.
  Duration get longTaskSlice => _gate.longSlice;

  set longTaskSlice(Duration value) => _gate.longSlice = value;

  bool Function()? get turnWanted => _gate.turnWanted;

  set turnWanted(bool Function()? value) => _gate.turnWanted = value;

  /// Time spent running the page's script tasks so far, compile included,
  /// with every turn of a task its slice stopped: what a browser reports as
  /// its script duration. Style and layout a script forced, which
  /// [hostWorkMicros] counts, are left out, as a browser counts them as
  /// style and layout.
  int get scriptMicros => _scriptMicros;
  var _scriptMicros = 0;

  /// The host's own count of time spent in style and layout, in
  /// microseconds; what grows of it while a task runs is the work the
  /// task's reads of styles and geometry forced, not script.
  int Function()? hostWorkMicros;

  /// The clock script time is counted on, in microseconds; the slice clock
  /// unless a test supplies its own, so what is counted can be checked
  /// without depending on how long the machine took.
  int Function() scriptClockMicros = _sliceClockMicros;

  static int _sliceClockMicros() => Interpreter.sliceClock.elapsedMicroseconds;

  int get _hostWork => hostWorkMicros?.call() ?? 0;

  /// Whether a task was stopped by its slice and waits to carry on; until
  /// it is done the page runs nothing else, and the host holds what would
  /// run script or change the document under it, such as the parser.
  @override
  bool get isBusy => _gate.isBusy;

  /// Whether tasks that came due while one was stopped wait to run.
  bool get hasWaitingTasks => _gate.hasHeld;

  /// Runs [action] once the stopped task is done, or now when none is.
  @override
  void whenIdle(void Function() action) {
    if (!_gate.hold(action)) action();
  }

  /// Called once the document's scripts have all run and `load` fired.
  void Function()? onDocumentComplete;

  /// Holds the window's `load` until what the document waits for besides
  /// its scripts, its pictures, has arrived or failed: the host calls the
  /// function it is given then. Without it `load` follows the scripts.
  void Function(void Function() fire)? beforeLoad;

  /// Makes the rendering context of a `<canvas>` for `getContext(type)`;
  /// `null` for a type the host does not draw.
  Object? Function(int node, String type)? onGetContext;

  /// The `data:` URL of a `<canvas>`'s pixels for `toDataURL(type)`.
  String? Function(int node, String type)? onCanvasDataUrl;

  /// Called when script sets an image's `src`.
  void Function(int node, String source)? onImageSource;

  void Function()? onStyleSheetsChanged;
  void Function(int node)? onFocusRequest;

  /// Clicks [node] the way a pointer would, with the page's default
  /// actions; returns whether it did. Without it, or when it declines, the
  /// engine dispatches the click itself.
  bool Function(int node)? onClickRequest;

  void Function(int node)? onSubmitRequest;
  void Function(String title)? onTitleChanged;

  int Function()? activeElement;

  /// The element in [root] a dialog or popover that opens gives focus to:
  /// the host knows which elements can hold it.
  int Function(int root, {bool autofocusOnly})? focusDelegate;
  int Function(double x, double y)? hitTest;

  /// Resolves `<script src>` to source text, or `null` when it is not at
  /// hand.
  String? Function(String src)? resolveScript;

  /// Fetches a script or module file that [resolveScript] could not supply;
  /// calls back with its text, or `null` when it failed. Without it a file
  /// The same for a module file, which a host may hold to a stricter check
  /// than a classic script; [resolveScript] answers when it is not set.
  String? Function(String src)? resolveModule;

  /// that is not at hand is an error.
  void Function(String src, void Function(String? text) done)? loadScriptAsync;

  /// Whether inline script may run, as the page's Content-Security-Policy
  /// decides: [node] is the `<script>` without `src`, or the element whose
  /// `on…` attribute holds [source]. Unset, all inline script runs.
  bool Function(int node, String source)? allowsInlineScript;

  /// The directive of the page's Content-Security-Policy that refuses to
  /// compile strings as script (`eval`, `new Function`, string handlers of
  /// `setTimeout` and `setInterval`), as written, or `null` while it allows
  /// them. Unset, every string compiles.
  String? Function()? get evalDirective => _evalDirective;

  set evalDirective(String? Function()? value) {
    _evalDirective = value;
    vm.refusesStringCompile = switch (value) {
      null => null,
      _ => _evalRefusal,
    };
  }

  String? Function()? _evalDirective;

  /// The message of the `EvalError` that refuses a string, reported as a
  /// browser reports the violation, or `null` when the policy allows it.
  String? _evalRefusal() {
    final directive = _evalDirective?.call();
    if (directive == null) return null;
    report(
      "Refused to evaluate a string as JavaScript because 'unsafe-eval' is "
      'not an allowed source of script in the following Content Security '
      'Policy directive: "$directive".',
      isError: true,
    );
    return 'Evaluating a string as JavaScript violates the following Content '
        "Security Policy directive because 'unsafe-eval' is not an allowed "
        'source of script: $directive';
  }

  /// Whether the inline [source] of [node] may run; a refusal is reported
  /// as a browser reports a policy violation.
  bool _inlineAllowed(int node, String source) {
    final allowed = allowsInlineScript?.call(node, source) ?? true;
    if (!allowed) {
      report(
        'Refused to run inline script: the Content-Security-Policy does '
        'not allow it',
        isError: true,
      );
    }
    return allowed;
  }

  /// How a module's file is fetched, when the host fetches modules other
  /// than classic scripts, such as to compile them as modules elsewhere;
  /// [loadScriptAsync] otherwise.
  void Function(String src, void Function(String? text) done)? loadModuleAsync;

  /// Takes code compiled on a [ScriptCompileWorker], so running its source
  /// compiles nothing here.
  void adoptCompiled(CompiledScript compiled) {
    final cache = vm.codeCache;
    if (cache != null) compiled.storeIn(cache);
  }

  /// Document time in milliseconds, advanced by the host's [tick].
  double _virtualMs = 0;

  final Set<int> _ranScripts = {};

  // ───────────── running scripts ─────────────

  /// Runs [source] as a script, reporting errors instead of throwing.
  void runScript(String source, {String name = 'script'}) {
    _task(scriptBudget, () => vm.runScriptThen(source), name: name);
  }

  /// Runs the scripts of a parsed document the way a browser orders them,
  /// then fires `DOMContentLoaded` and `load`. Files that are not at hand
  /// are fetched through [loadScriptAsync], if set, and the scripts that
  /// wait for them run when they arrive; without it a missing file is an
  /// error and the page goes on.
  ///
  /// With [parsing] set the page is still arriving: the parser adds what it
  /// reaches with [documentGrew], is told through [onParserUnblocked] when
  /// the scripts it waits for have run, and calls [parsingDone] at the end.
  void runDocument(HtmlParseResult parsed, {bool parsing = false}) {
    ctx.readyState = 'loading';
    ctx.quirks = parsed.quirksMode;
    _attachInlineHandlers();
    _addImportMaps(parsed.scriptNodes);
    _page?.cancel();
    final loader = loadScriptAsync;
    final page = PageScripts(
      arena: arena,
      nodes: parsed.scriptNodes,
      readText: (src) => resolveScript?.call(src),
      fetchText: switch (loader) {
        null => null,
        _ => (src, done) => loader(src, (text) {
          if (_disposed) return;
          done(text);
        }),
      },
      prepareModule: _prepareModuleElement,
      runClassic: _executeClassic,
      runModule: _runModuleElement,
      failed: (node, src) => _scriptFailed(node, src),
      ended: () => _afterStopped(() {
        ctx.readyState = 'interactive';
        _fireDocumentEvent('readystatechange');
      }),
      parsed: () => _afterStopped(() {
        observers.deliverParsedContent();
        _fireDocumentEvent('DOMContentLoaded', bubbles: true);
      }),
      complete: () => _afterStopped(() {
        void finish() {
          if (_disposed) return;
          ctx.readyState = 'complete';
          _fireDocumentEvent('readystatechange');
          _fireWindowEvent('load');
          _firePageTransition('pageshow', persisted: false);
          // After the load listeners, which a slice may have stopped.
          _afterStopped(() => onDocumentComplete?.call());
        }

        switch (beforeLoad) {
          case final wait?:
            wait(() => _afterStopped(finish));
          case null:
            finish();
        }
      }),
      slice: scriptSlice,
      parsing: parsing,
      parserUnblocked: () => onParserUnblocked?.call(),
      busy: () => _gate.isBusy,
      whenIdle: whenIdle,
    );
    _page = page;
    page.start();
  }

  void _addImportMaps(Iterable<int> scripts) {
    for (final node in scripts) {
      final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
      if (type == 'importmap') {
        modules.addImportMap(arena.textContent(node));
      }
    }
  }

  /// Told, while the page is parsed, each time the scripts the parser waits
  /// for have run, so the host adds the next nodes.
  void Function()? onParserUnblocked;

  /// Whether a script the parser waits for has not run yet.
  bool get blocksParser => _gate.isBusy || (_page?.blocksParser ?? false);

  /// The parser added the nodes from [from] to the end of the arena, with
  /// the [scripts] among them, while the document is still parsing: their
  /// inline handlers are attached, custom elements among them upgraded and
  /// the scripts queued in document order.
  void documentGrew(int from, List<int> scripts) {
    for (var node = from; node < arena.length; node++) {
      if (!arena.isElement(node)) continue;
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final name = arena.atoms.resolve(arena.attrName[slot]);
        if (name.startsWith('on') && name.length > 2) {
          _markInlineHandler(node, name.substring(2));
          if (name == 'onload') _parsedLinkLoads(node);
        }
        slot = arena.attrNext[slot];
      }
    }
    customElements.parsedRange(from, arena.length);
    customElements.drain();
    _addImportMaps(scripts);
    _page?.addNodes(scripts);
  }

  /// The parser reached the end of the page.
  void parsingDone() => _page?.parsingDone();

  /// Time spent running the document's scripts, in microseconds, whichever
  /// event-loop task each ran in.
  int get documentScriptMicros => _page?.runMicros ?? 0;

  /// Whether the scripts of the document have all run and `load` fired.
  bool get isDocumentComplete => _page?.isDone ?? false;

  /// The style text of `document.adoptedStyleSheets`, in order.
  List<String> adoptedStyleText() => cssom.adoptedStyleText();

  @override
  bool styleSheetDisabled(int node) => cssom.sheetDisabled(node);

  /// The style text adopted into each shadow root, by root node.
  Map<int, List<String>> adoptedScopedText() => cssom.adoptedScopedText();

  /// Writes pending changes made through `insertRule` and friends back to
  /// the style elements, before a host re-reads them.
  void flushStyleSheets() => cssom.flush();

  var _reports = 0;

  /// Tells a script element's listeners that its code ran or failed.
  void _scriptSettled(int node, {required bool loaded}) {
    final type = switch (loaded) {
      true => 'load',
      false => 'error',
    };
    ctx.schedule?.call(() => fireEvent(node, type), 0);
  }

  final Map<int, String> _inlineModuleNames = {};

  /// Fetches the module [node] names and its imports, then calls [ready].
  void _prepareModuleElement(int node, void Function() ready) {
    final src = arena.attribute(node, Atoms.srcAttr);
    if (src != null) {
      modules.prepare(src, ready);
      return;
    }
    final text = arena.textContent(node);
    if (text.trim().isEmpty || !_inlineAllowed(node, text)) {
      _ranScripts.add(node);
      ready();
      return;
    }
    final name = 'inline-module-${++_inlineModules}.js';
    _inlineModuleNames[node] = name;
    modules.prepare(name, ready, given: text);
  }

  void _runModuleElement(int node) {
    if (!_ranScripts.add(node)) return;
    final src = arena.attribute(node, Atoms.srcAttr);
    if (src != null) {
      final before = _reports;
      _task(scriptBudget, () => modules.run(src), name: src);
      _gate.whenDone(() => _scriptSettled(node, loaded: _reports == before));
      return;
    }
    final text = arena.textContent(node);
    if (text.trim().isEmpty) return;
    final name = _inlineModuleNames.remove(node);
    if (name == null && !_inlineAllowed(node, text)) return;
    if (name == null) {
      // Added by script: fetch what it imports first, then run it.
      final dynamicName = 'inline-module-${++_inlineModules}.js';
      modules.prepare(
        dynamicName,
        () => _task(
          scriptBudget,
          () => modules.runSource(dynamicName, text),
          name: dynamicName,
        ),
        given: text,
      );
      return;
    }
    _task(scriptBudget, () => modules.runSource(name, text), name: name);
  }

  /// Runs a classic script's [code], for the element [node].
  void _executeClassic(int node, String? src, String code) {
    if (!_ranScripts.add(node)) return;
    if (code.trim().isEmpty) return;
    if (src == null && !_inlineAllowed(node, code)) return;
    final previous = ctx.currentScript;
    ctx.currentScript = node;
    try {
      runScript(code, name: src ?? 'inline script');
    } finally {
      // A script its slice stopped keeps `currentScript` until it is done.
      _gate.whenDone(() {
        ctx.currentScript = previous;
        if (src != null) _scriptSettled(node, loaded: true);
      });
    }
  }

  void _scriptFailed(int node, String src) {
    if (!_ranScripts.add(node)) return;
    report('Could not load script "$src"', isError: false);
    _scriptSettled(node, loaded: false);
  }

  /// Runs a script added after the page was parsed, such as one a script
  /// created; a file it needs is fetched first, as for an `async` script.
  void _runScriptElement(int node) {
    if (_ranScripts.contains(node)) return;
    final type = (arena.attribute(node, Atoms.typeAttr) ?? '').toLowerCase();
    if (type == 'module') {
      _runModuleElement(node);
      return;
    }
    final isScript = type.isEmpty || type.contains('javascript');
    if (!isScript) return;
    if (arena.hasAttribute(node, arena.atoms.intern('nomodule'))) return;
    final src = arena.attribute(node, Atoms.srcAttr);
    if (src == null) {
      _executeClassic(node, null, arena.textContent(node));
      return;
    }
    final code = resolveScript?.call(src);
    if (code != null) {
      _executeClassic(node, src, code);
      return;
    }
    final loader = loadScriptAsync;
    if (loader == null || src.trim().isEmpty) {
      _scriptFailed(node, src);
      return;
    }
    // Claimed now so a second insertion of the element does not fetch again.
    if (!_loadingScripts.add(node)) return;
    loader(src, (text) {
      _loadingScripts.remove(node);
      if (_disposed) return;
      switch (text) {
        case final loaded?:
          _executeClassic(node, src, loaded);
          onChanged?.call();
        case null:
          _scriptFailed(node, src);
      }
    });
  }

  final Set<int> _loadingScripts = {};

  void _nodeInserted(int node) {
    if (arena.tagAtom[node] == Atoms.script) {
      _runScriptElement(node);
      return;
    }
    _linkInserted(node);
    for (final inner in ctx.elementsUnderLive(node)) {
      if (arena.tagAtom[inner] == Atoms.script) _runScriptElement(inner);
      _linkInserted(inner);
    }
    _attachInlineHandlersUnder(node);
  }

  /// A stylesheet link added by script reports that it loaded.
  void _linkInserted(int node) {
    if (arena.tagAtom[node] != Atoms.link) return;
    final rel = (arena.attribute(node, Atoms.relAttr) ?? '').toLowerCase();
    if (!rel.contains('stylesheet') ||
        !arena.hasAttribute(node, Atoms.hrefAttr)) {
      return;
    }
    ctx.schedule?.call(() => fireEvent(node, 'load'), 0);
  }

  /// A parsed `<link>` that loads a style sheet or preloads a file tells
  /// its `onload` handler it loaded: pages load their sheets late by turning
  /// a preload into a stylesheet there.
  void _parsedLinkLoads(int node) {
    if (arena.tagAtom[node] != Atoms.link ||
        !arena.hasAttribute(node, Atoms.hrefAttr)) {
      return;
    }
    final kinds = (arena.attribute(node, Atoms.relAttr) ?? '')
        .toLowerCase()
        .split(_spaces);
    if (!kinds.contains('stylesheet') && !kinds.contains('preload')) return;
    ctx.schedule?.call(() => fireEvent(node, 'load'), 0);
  }

  static final RegExp _spaces = RegExp(r'\s+');

  void _fireDocumentEvent(String type, {bool bubbles = false}) {
    if (_gate.hold(() => _fireDocumentEvent(type, bubbles: bubbles))) return;
    _dispatchLifecycle(
      DomEvent(arena.atoms.intern(type), 0, bubbles: bubbles),
      atWindow: false,
    );
    _task(callbackBudget, () => vm.runMicrotasks(), name: type);
  }

  void _fireWindowEvent(String type) {
    if (_gate.hold(() => _fireWindowEvent(type))) return;
    final source = DomEvent(arena.atoms.intern(type), 0, bubbles: false);
    _dispatchLifecycle(source, atWindow: true);
  }

  /// Fires an event of the page's own lifecycle, which nothing waits on
  /// to read what its listeners did, with each listener a task its time
  /// slice may stop; the listeners after it, and what the page does next,
  /// wait for it. `DOMContentLoaded` and `load` listeners of a large page
  /// held the main isolate for 15 to 25 ms each in one go.
  void _dispatchLifecycle(DomEvent source, {required bool atWindow}) {
    final event = _eventFor(source);
    SlicedDispatch(
      arena: arena,
      registry: dispatcher.registry,
      shadow: dispatcher.shadow,
      source: source,
      event: event,
      runThen: _runListenerThen,
      done: _ignoreDone,
      steps: switch (atWindow) {
        true => SlicedDispatch.atWindow(),
        false => SlicedDispatch.pathOf(
          arena,
          dispatcher.registry,
          source,
          event,
        ),
      },
    ).start();
  }

  static void _ignoreDone() {}

  /// Runs [action] now, or after the task a slice stopped and what waits
  /// for it, so a lifecycle step does not overtake listeners of the last.
  void _afterStopped(void Function() action) {
    if (_gate.hold(action)) return;
    action();
  }

  /// [_runListener] as a task its slice may stop, calling [done] once the
  /// listener has finished.
  void _runListenerThen(
    Listener listener,
    int node,
    JsEvent event,
    void Function() done,
  ) {
    var finished = false;
    var inline = true;
    void finish(Object? result) {
      if (finished) return;
      finished = true;
      // A listener its slice stopped finished in a later turn: its
      // microtasks run before the next listener, as a task's would.
      if (!inline) _checkpoint();
      // An `on<type>` handler that returns false cancels the event.
      final cancels =
          (listener.isInline || listener.isHandler) &&
          identical(result, false) &&
          event.cancelable &&
          !event.inPassiveListener;
      if (cancels) event.defaultPrevented = true;
      done();
    }

    final isWindow = node == DocumentArena.noNode;
    final Object? thisValue = switch (isWindow) {
      true => vm.globalObject,
      false => ctx.wrap(node),
    };
    _task(callbackBudget, () {
      final (function, receiver) = switch (listener.isInline) {
        true => (_attributeHandler(node, event.type), thisValue),
        false => switch (listener.callback) {
          final JsFunction callback => (callback, thisValue),
          final JsObject object => (vm.getProp(object, 'handleEvent'), object),
          _ => (null, null),
        },
      };
      if (function is! JsFunction) {
        finish(undefined);
        return;
      }
      vm.callThen(
        function,
        receiver,
        [event],
        finish,
        onError: (error) {
          _uncaught(error);
          finish(undefined);
        },
      );
    }, name: 'event handler');
    inline = false;
    // A listener that threw before it ran, or found nothing to call.
    if (!finished && !_gate.isBusy) finish(undefined);
  }

  void _firePageTransition(String type, {required bool persisted}) {
    final source = DomEvent(arena.atoms.intern(type), 0, bubbles: false);
    final event =
        eventTargets.make(
            type,
            eventClass: 'PageTransitionEvent',
            properties: {'persisted': persisted},
          )
          ..target = source.target
          ..origin = source.target
          ..currentTarget = source.target;
    _task(
      callbackBudget,
      () => _gate.atomically(() => dispatcher.dispatchAtWindow(source, event)),
      name: type,
    );
  }

  // ───────────── page lifecycle ─────────────

  /// Whether the page must not be kept for back and forward, as browsers
  /// decide: it listens for `unload` or holds a socket open.
  bool get blocksPageCache =>
      registry.hasWindowListeners('unload') ||
      _bodyHandles('onunload') ||
      realm.blocksPageCache;

  bool _bodyHandles(String attribute) {
    final name = arena.atoms.lookup(attribute);
    if (name < 0) return false;
    for (final node in arena.descendants(0)) {
      if (arena.isElement(node) && arena.tagAtom[node] == Atoms.body) {
        return arena.attribute(node, name) != null;
      }
    }
    return false;
  }

  var _frozen = false;

  /// Moves the script clock on resume, so time spent frozen does not count.
  var _rebase = false;
  var _timeOffset = 0.0;

  /// Whether the page is kept for back and forward and runs nothing.
  bool get isFrozen => _frozen;

  /// Puts the page away for back and forward: it is hidden, hears
  /// `pagehide` with `persisted` set, and its timers, animation frames and
  /// the answers of requests still on their way wait until [thaw].
  void freeze() {
    if (_frozen) return;
    setVisible(visible: false);
    _firePageTransition('pagehide', persisted: true);
    _frozen = true;
  }

  var _leaving = false;

  /// Whether a navigation away from the page started, see [leave].
  bool get isLeaving => _leaving;

  /// A navigation away from the page started: its timers, animation
  /// frames and observers wait from now on, as the page is about to be
  /// replaced, so the frames until the next page shows are not spent on
  /// it. Events, answers to requests and the page's own script still run.
  /// A page kept for back and forward carries on once it is thawed.
  void leave() => _leaving = true;

  /// Brings a frozen page back: it is shown, hears `pageshow` with
  /// `persisted` set, and its timers carry on from where they stopped once
  /// the next [tick] has started the clock again.
  void thaw() {
    if (!_frozen) return;
    _frozen = false;
    _leaving = false;
    _rebase = true;
    setVisible(visible: true);
    // Time spent frozen does not count.
    _rebaseCountsGap = false;
    _firePageTransition('pageshow', persisted: true);
    final waiting = List.of(_deferred);
    _deferred.clear();
    waiting.forEach(_runLater);
    if (_gate.isBusy || _gate.hasHeld) _gate.scheduleResume();
    if (timers.hasDue) _wake.wake();
  }

  /// Shows or hides the page, as a host does for a tab in the background:
  /// `document.visibilityState` and a `visibilitychange` when it changes.
  ///
  /// A page out of sight runs no animation frames, and its `setTimeout` and
  /// `setInterval` wait for [backgroundTick], which the host calls at a
  /// throttled rate, as browsers do for background tabs. Each change starts
  /// the clock again from the next tick, whichever clock that tick reads.
  void setVisible({required bool visible}) {
    if (ctx.visible == visible) return;
    ctx.visible = visible;
    _rebase = true;
    _rebaseCountsGap = true;
    if (!visible) _hiddenAtMs = _virtualMs + _gapMs;
    _fireDocumentEvent('visibilitychange', bubbles: true);
  }

  /// Tells scripts the viewport size changed.
  void notifyResize() => _fireWindowEvent('resize');

  /// Tells scripts the page scrolled.
  void notifyScroll() => dispatchEvent(
    DomEvent(arena.atoms.intern('scroll'), 0),
  );

  // ───────────── events ─────────────

  void _attachInlineHandlers() => _attachInlineHandlersUnder(0, parsed: true);

  void _attachInlineHandlersUnder(int root, {bool parsed = false}) {
    void visit(int node) {
      var slot = arena.firstAttr[node];
      while (slot != DocumentArena.noNode) {
        final atom = arena.attrName[slot];
        if (_namesHandler(atom)) {
          final name = arena.atoms.resolve(atom);
          _markInlineHandler(node, name.substring(2));
          if (parsed && name == 'onload') _parsedLinkLoads(node);
        }
        slot = arena.attrNext[slot];
      }
    }

    if (arena.isElement(root)) visit(root);
    // Marking a handler runs no script and moves no node, so the walk need
    // not read the links afresh at each step: on a page of 10,000 elements
    // the nested walk that does took a millisecond, most of the page's
    // script time.
    for (final node in ctx.elementsUnder(root)) {
      visit(node);
    }
  }

  /// Per attribute-name atom: 0 not yet asked, 1 an event handler (`on`
  /// and a name), 2 anything else.
  var _handlerAtoms = Uint8List(0);

  bool _namesHandler(int atom) {
    if (atom >= _handlerAtoms.length) {
      final grown = Uint8List(math.max(atom + 1, arena.atoms.length));
      grown.setRange(0, _handlerAtoms.length, _handlerAtoms);
      _handlerAtoms = grown;
    }
    final known = _handlerAtoms[atom];
    if (known != 0) return known == 1;
    final name = arena.atoms.resolve(atom);
    final handler = name.length > 2 && name.startsWith('on');
    _handlerAtoms[atom] = switch (handler) {
      true => 1,
      false => 2,
    };
    return handler;
  }

  void _markInlineHandler(int node, String eventName) {
    final atom = arena.atoms.intern(eventName);
    if (arena
        .listenersOf(node, atom)
        .contains(ListenerRegistry.inlineAttributeId)) {
      return;
    }
    arena.addEventListener(node, atom, ListenerRegistry.inlineAttributeId);
  }

  JsEvent? _lastEvent;
  DomEvent? _lastSource;

  JsEvent _eventFor(DomEvent source) {
    if (identical(_lastSource, source)) {
      final cached = _lastEvent;
      if (cached != null) return cached;
    }
    final type = arena.atoms.resolve(source.type);
    final proto = switch (type) {
      'click' ||
      'dblclick' ||
      'auxclick' ||
      'contextmenu' ||
      'mousedown' ||
      'mouseup' ||
      'mousemove' ||
      'mouseover' ||
      'mouseout' ||
      'mouseenter' ||
      'mouseleave' => events.mouseProto,
      'pointerdown' ||
      'pointerup' ||
      'pointermove' ||
      'pointerrawupdate' ||
      'pointerover' ||
      'pointerout' ||
      'pointerenter' ||
      'pointerleave' ||
      'pointercancel' ||
      'gotpointercapture' ||
      'lostpointercapture' => events.pointerProto,
      'touchstart' ||
      'touchmove' ||
      'touchend' ||
      'touchcancel' => events.touchProto,
      'keydown' || 'keyup' || 'keypress' => events.keyboardProto,
      'beforeinput' || 'input' => events.inputProto,
      'compositionstart' ||
      'compositionupdate' ||
      'compositionend' => events.compositionProto,
      'focus' || 'blur' || 'focusin' || 'focusout' => events.focusProto,
      _ => events.eventProto,
    };
    final event =
        events.stamp(
            JsEvent(
              proto,
              type,
              bubbles: source.bubbles,
              cancelable: source.cancelable,
            ),
          )
          ..target = source.target
          ..origin = source.target
          ..composed = true
          ..currentTarget = source.target;
    event.put('\u0000trusted', true);
    event.nonEnumerable = {'\u0000trusted'};
    void putModifiers() {
      event.put('ctrlKey', source.ctrl);
      event.put('shiftKey', source.shift);
      event.put('altKey', source.alt);
      event.put('metaKey', source.meta);
    }

    final isMouse = proto == events.mouseProto || proto == events.pointerProto;
    if (isMouse) {
      event.put('clientX', source.clientX);
      event.put('clientY', source.clientY);
      event.put('x', source.clientX);
      event.put('y', source.clientY);
      event.put('pageX', source.clientX);
      event.put('pageY', source.clientY + environment.scrollY);
      event.put('screenX', source.clientX);
      event.put('screenY', source.clientY);
      event.put('offsetX', source.clientX);
      event.put('offsetY', source.clientY);
      event.put('button', source.button);
      event.put('buttons', source.buttons);
      event.put('detail', switch (source.detail) {
        0 => switch (type) {
          'click' || 'mousedown' || 'mouseup' || 'auxclick' => 1,
          'dblclick' => 2,
          _ => 0,
        },
        final count => count,
      });
      event.put('relatedTarget', switch (source.relatedTarget) {
        -1 => null,
        final node => ctx.wrap(node),
      });
      putModifiers();
      if (source.pointer case final data?) pointerApi.fill(event, source, data);
    }
    if (proto == events.touchProto) {
      if (source.touches case final lists?) {
        final (touches, targetTouches, changedTouches) = events.touchApi.fill(
          lists,
          environment.scrollY,
        );
        event
          ..touches = touches
          ..targetTouches = targetTouches
          ..changedTouches = changedTouches
          ..touchModifiers = source.modifiers;
      }
    }
    if (proto == events.keyboardProto) {
      final code = switch (source.code.isEmpty) {
        true => _codeFor(source.key),
        false => source.code,
      };
      event.put('key', source.key);
      event.put('code', code);
      final keyCode = _keyCode(source.key, code);
      event.put('keyCode', keyCode);
      event.put('which', keyCode);
      event.put('charCode', switch (type == 'keypress') {
        true => switch (source.key.length) {
          1 => source.key.codeUnitAt(0),
          _ => 0,
        },
        false => 0,
      });
      event.put('repeat', source.repeat);
      event.put('isComposing', source.isComposing);
      event.put('location', _locationOf(code));
      putModifiers();
    }
    if (proto == events.inputProto) {
      event.put('inputType', source.inputType);
      event.put('data', source.data);
      event.put('isComposing', source.isComposing);
    }
    if (proto == events.compositionProto) {
      event.put('data', source.data ?? '');
    }
    _lastSource = source;
    _lastEvent = event;
    return event;
  }

  String _codeFor(String key) {
    if (key.length == 1) {
      final unit = key.toUpperCase().codeUnitAt(0);
      if (unit >= 0x41 && unit <= 0x5A) return 'Key${key.toUpperCase()}';
      if (unit >= 0x30 && unit <= 0x39) return 'Digit$key';
      if (key == ' ') return 'Space';
    }
    return key;
  }

  static const _namedKeyCodes = {
    'Backspace': 8,
    'Tab': 9,
    'Enter': 13,
    'Shift': 16,
    'Control': 17,
    'Alt': 18,
    'Pause': 19,
    'CapsLock': 20,
    'Escape': 27,
    ' ': 32,
    'PageUp': 33,
    'PageDown': 34,
    'End': 35,
    'Home': 36,
    'ArrowLeft': 37,
    'ArrowUp': 38,
    'ArrowRight': 39,
    'ArrowDown': 40,
    'Insert': 45,
    'Delete': 46,
    'Meta': 91,
    'ContextMenu': 93,
    'Process': 229,
  };

  static const _codeKeyCodes = {
    'Semicolon': 186,
    'Equal': 187,
    'Comma': 188,
    'Minus': 189,
    'Period': 190,
    'Slash': 191,
    'Backquote': 192,
    'BracketLeft': 219,
    'Backslash': 220,
    'BracketRight': 221,
    'Quote': 222,
  };

  /// The legacy `keyCode`, which follows the physical key for letters,
  /// digits and punctuation, as browsers report it.
  int _keyCode(String key, String code) {
    if (_namedKeyCodes[key] case final named?) return named;
    if (code.length == 4 && code.startsWith('Key')) return code.codeUnitAt(3);
    if (code.length == 6 && code.startsWith('Digit')) {
      return code.codeUnitAt(5);
    }
    if (code.startsWith('Numpad') && code.length == 7) {
      final digit = code.codeUnitAt(6) - 0x30;
      if (digit >= 0 && digit <= 9) return 96 + digit;
    }
    if (_codeKeyCodes[code] case final punctuation?) return punctuation;
    if (key.length > 1 && key.startsWith('F')) {
      final number = int.tryParse(key.substring(1));
      if (number != null && number >= 1 && number <= 24) return 111 + number;
    }
    if (key.length == 1) return key.toUpperCase().codeUnitAt(0);
    return 0;
  }

  /// `KeyboardEvent.location`: left and right modifiers and the numpad.
  int _locationOf(String code) {
    if (code.endsWith('Left') && !code.startsWith('Arrow')) {
      return switch (code) {
        'ShiftLeft' || 'ControlLeft' || 'AltLeft' || 'MetaLeft' => 1,
        _ => 0,
      };
    }
    if (code.endsWith('Right') && !code.startsWith('Arrow')) {
      return switch (code) {
        'ShiftRight' || 'ControlRight' || 'AltRight' || 'MetaRight' => 2,
        _ => 0,
      };
    }
    if (code.startsWith('Numpad')) return 3;
    return 0;
  }

  @override
  void userSelected(
    int anchorNode,
    int anchorOffset,
    int focusNode,
    int focusOffset,
  ) => ranges.selectFromUser(anchorNode, anchorOffset, focusNode, focusOffset);

  @override
  void userClearedSelection() => ranges.clearFromUser();

  @override
  void listenForScriptSelection(
    void Function(BoundaryPoint? anchor, BoundaryPoint? focus)? listener,
  ) => ranges.onScriptChange = listener;

  @override
  void setDevicePixelRatio(double ratio) {
    if (ratio > 0) ctx.devicePixelRatio = ratio;
  }

  @override
  void dispatchEvent(DomEvent event) {
    if (_gate.hold(() => dispatchEvent(event))) return;
    if (_activationTypes.contains(event.type)) window.noteActivation();
    _gate.atomically(() => dispatcher.dispatch(event, _eventFor(event)));
    _afterInput(event);
  }

  late final int _keyDown = arena.atoms.intern('keydown');

  /// What the page's dialogs and popovers do with a key once its listeners
  /// have run: any key but Escape counts as the page acting.
  void _afterInput(DomEvent event) {
    if (event.type != _keyDown || event.key == 'Escape') return;
    topLayer.keyPressed();
  }

  @override
  void pointerPressed(
    int target, {
    required bool primary,
    required double x,
    required double y,
  }) => topLayer.pointerPressed(target, primary: primary, x: x, y: y);

  @override
  void pointerReleased(
    int target, {
    required bool primary,
    required double x,
    required double y,
  }) => topLayer.pointerReleased(target, primary: primary, x: x, y: y);

  @override
  bool get hasTopLayer => topLayer.hasTopLayer;

  @override
  bool activateInvoker(int node) => topLayer.activateInvoker(node);

  @override
  bool closeRequest() => topLayer.closeRequest();

  /// The input events that give the page a user's gesture, for opening a
  /// window; a script's own `click()` is not one.
  late final Set<int> _activationTypes = {
    for (final name in const [
      'keydown',
      'mousedown',
      'mouseup',
      'pointerdown',
      'pointerup',
      'touchend',
    ])
      arena.atoms.intern(name),
  };

  @override
  void invokeListeners(DomEvent event) {
    if (_gate.hold(() => invokeListeners(event))) return;
    _gate.atomically(
      () => dispatcher.deliverToNode(event, _eventFor(event)),
    );
  }

  @override
  void invokeWindowListeners(DomEvent event) {
    if (_gate.hold(() => invokeWindowListeners(event))) return;
    _gate.atomically(
      () => dispatcher.deliverToWindow(event, _eventFor(event)),
    );
  }

  void _runListener(Listener listener, int node, JsEvent event) {
    final isWindow = node == DocumentArena.noNode;
    _task(callbackBudget, () {
      final result = switch (listener.isInline) {
        true => _runInlineHandler(node, event.type, event),
        false => _callListener(listener.callback, switch (isWindow) {
          true => vm.globalObject,
          false => ctx.wrap(node),
        }, event),
      };
      // An `on<type>` handler that returns false cancels the event.
      final cancels =
          (listener.isInline || listener.isHandler) &&
          identical(result, false) &&
          event.cancelable &&
          !event.inPassiveListener;
      if (cancels) event.defaultPrevented = true;
    }, name: 'event handler');
  }

  Object? _callListener(Object? callback, Object? thisValue, JsEvent event) {
    if (callback is JsFunction) return vm.call1(callback, thisValue, event);
    if (callback is! JsObject) return undefined;
    final handle = vm.getProp(callback, 'handleEvent');
    if (handle is JsFunction) return vm.call1(handle, callback, event);
    return undefined;
  }

  final Map<(int, String), JsFunction?> _inlineCache = {};

  Object? _runInlineHandler(int node, String type, JsEvent event) {
    final handler = _attributeHandler(node, type);
    if (handler == null) return undefined;
    return vm.call1(handler, ctx.wrap(node), event);
  }

  /// The function the `on<type>` attribute of [node] compiles to.
  JsFunction? _attributeHandler(int node, String type) {
    final code = arena.attribute(node, arena.atoms.intern('on$type'));
    if (code == null) return null;
    final key = (node, code);
    if (_inlineCache.containsKey(key)) return _inlineCache[key];
    if (!_inlineAllowed(node, code)) return _inlineCache[key] = null;
    return _inlineCache[key] = _compileInline(code);
  }

  JsFunction? _compileInline(String code) {
    try {
      vm.runScript('globalThis.__fluffyInline = function(event) {\n$code\n};');
      final value = vm.globalObject.lookup('__fluffyInline');
      vm.globalObject.delete('__fluffyInline');
      return value is JsFunction ? value : null;
    } on JsSyntaxError catch (error) {
      report('SyntaxError in inline handler: ${error.message}', isError: true);
      return null;
    }
  }

  static const _violationDefaults = <String, Object?>{
    'documentURI': '',
    'referrer': '',
    'blockedURI': '',
    'violatedDirective': '',
    'effectiveDirective': '',
    'originalPolicy': '',
    'disposition': 'enforce',
    'sourceFile': '',
    'statusCode': 0,
    'lineNumber': 0,
    'columnNumber': 0,
    'sample': '',
  };

  /// Queues a `securitypolicyviolation` event described by [fields] (the
  /// members of `SecurityPolicyViolationEvent`) at [node], the document
  /// when it is 0. It is a task of its own, as in browsers, and it bubbles
  /// to the window.
  void firePolicyViolation(int node, Map<String, Object?> fields) {
    final complete = {..._violationDefaults, ...fields};
    if (ctx.violationSink case final sink?) {
      sink(complete);
      return;
    }
    ctx.schedule?.call(() {
      final event = eventTargets.make(
        'securitypolicyviolation',
        eventClass: 'SecurityPolicyViolationEvent',
        bubbles: true,
        properties: complete,
      )..composed = true;
      _dispatchSynthetic(event, node);
    }, 0);
  }

  /// Fires a non-bubbling event at [node], such as an image's `load`.
  void fireEvent(int node, String type) {
    if (arena.stateFlags[node] & StateFlags.hasListener == 0) return;
    final event = DomEvent(arena.atoms.intern(type), node, bubbles: false)
      ..currentTarget = node;
    invokeListeners(event);
  }

  /// Delivers [event] to the window's listeners.
  void dispatchWindowEvent(JsEvent event) {
    if (_gate.hold(() => dispatchWindowEvent(event))) return;
    final source = DomEvent(arena.atoms.intern(event.type), 0, bubbles: false);
    event.targetObject = vm.globalObject;
    _gate.atomically(() => dispatcher.dispatchAtWindow(source, event));
  }

  void _dispatchSynthetic(JsEvent event, int target) {
    final source = DomEvent(
      arena.atoms.intern(event.type),
      target,
      bubbles: event.bubbles,
    );
    event
      ..origin = target
      ..target = target;
    dispatcher.dispatch(source, event);
  }

  void _windowHandlers() {
    for (final name in const [
      'load',
      'resize',
      'scroll',
      'error',
      'keydown',
      'keyup',
      'click',
      'beforeunload',
      'popstate',
      'hashchange',
      'message',
      'messageerror',
      'unhandledrejection',
      'rejectionhandled',
      'storage',
      'pageshow',
      'pagehide',
      'unload',
      'online',
      'offline',
      'focus',
      'blur',
      'input',
      'change',
      'submit',
      'mousedown',
      'mouseup',
      'mousemove',
      'pointerdown',
      'languagechange',
      'orientationchange',
      'visibilitychange',
      'dblclick',
      'contextmenu',
      'wheel',
      'keypress',
      'mouseover',
      'mouseout',
      'pointerup',
      'pointermove',
      'pointercancel',
      'pointerover',
      'pointerout',
      'pointerenter',
      'pointerleave',
      'pointerrawupdate',
      'gotpointercapture',
      'lostpointercapture',
      'focusin',
      'focusout',
      'select',
      'reset',
      'invalid',
      'dragstart',
      'dragend',
      'dragover',
      'drop',
      'copy',
      'cut',
      'paste',
      'animationstart',
      'animationend',
      'animationiteration',
      'transitionend',
      'transitionstart',
      'transitionrun',
      'transitioncancel',
      'devicemotion',
      'deviceorientation',
      'beforeinput',
      'selectionchange',
      'cancel',
      'close',
      'toggle',
      'readystatechange',
    ]) {
      Object? current;
      vm.accessor(vm.globalObject, 'on$name', (_, _) => current, (_, args) {
        if (current != null) registry.removeWindow(name, current);
        current = switch (args.isEmpty) {
          true => null,
          false => args.first,
        };
        if (current is JsFunction) {
          registry.addWindow(
            name,
            current,
            handler: true,
            passive: registry.passiveByDefault(name, 0, true),
          );
        }
        return undefined;
      });
    }
  }

  // ───────────── tasks, timers, reporting ─────────────

  var _taskDepth = 0;

  void _task(int budget, void Function() body, {String name = 'script'}) {
    if (_gate.hold(() => _task(budget, body, name: name))) return;
    final saved = vm.fuel;
    vm.fuel = budget;
    final outermost = _taskDepth == 0;
    if (outermost) {
      _gate.arm();
      vm.allocationLeft = allocationBudget;
      arena.nodeCeiling = _nodeCeiling();
    }
    final startedAt = scriptClockMicros();
    final hostAt = switch (outermost) {
      true => _hostWork,
      false => 0,
    };
    _taskDepth++;
    try {
      body();
      // Microtasks wait for the outermost task, so an event a script
      // dispatches does not run promise callbacks in the middle of it.
      if (_taskDepth == 1) _checkpoint();
    } on Object catch (error, stack) {
      _failed(error, stack, name);
    } finally {
      _taskDepth--;
      vm.fuel = saved;
      if (outermost) {
        _scriptMicros += scriptClockMicros() - startedAt - (_hostWork - hostAt);
        arena.nodeCeiling = DocumentArena.noCeiling;
        _gate.disarm();
        if (_gate.isBusy) {
          _stoppedName = name;
          _gate.scheduleResume();
        }
      }
    }
  }

  /// The most nodes the document may hold while the task that starts now
  /// runs: what it adds is limited, and so is the document as a whole.
  int _nodeCeiling() {
    final room = math.min(arena.length + nodesPerTask, PageLimits.nodes);
    return math.max(room, arena.length);
  }

  /// The name of the task its slice stopped, for its reports.
  var _stoppedName = 'script';

  /// Custom element reactions, then microtasks, unless a slice stopped one.
  void _checkpoint() {
    if (_gate.isBusy) return;
    ctx.flushReactions();
    if (_gate.isBusy) return;
    vm.runMicrotasks();
  }

  /// Carries on with the task its slice stopped, then with what waited.
  void _resumeTask() {
    if (_disposed || _frozen) return;
    if (_gate.isBusy) {
      final saved = vm.fuel;
      final startedAt = scriptClockMicros();
      final hostAt = _hostWork;
      _gate.arm();
      _taskDepth++;
      try {
        vm.resumeSuspended();
        if (!_gate.isBusy) _checkpoint();
      } on Object catch (error, stack) {
        _failed(error, stack, _stoppedName);
      } finally {
        _taskDepth--;
        vm.fuel = saved;
        _scriptMicros += scriptClockMicros() - startedAt - (_hostWork - hostAt);
        _gate.disarm();
      }
      onChanged?.call();
      if (_gate.isBusy) {
        _gate.scheduleResume();
        return;
      }
    }
    _gate.drain();
    if (_gate.isBusy || _gate.hasHeld) return;
    // What the stopped task held back may run now.
    if (timers.hasDue) _wake.wake();
    onParserUnblocked?.call();
  }

  /// Reports what a task threw, as a browser reports it.
  void _failed(Object error, StackTrace stack, String name) {
    switch (error) {
      case JsThrow(:final value):
        _uncaught(value);
      case JsSyntaxError(:final message, :final line):
        report(
          'SyntaxError: $message (line $line) in $name',
          isError: true,
        );
      case FuelExhausted():
        report(
          'Script stopped: it ran too long without yielding ($name).',
          isError: true,
        );
      case BudgetExceeded(:final message):
        report('$message ($name).', isError: true);
      case ScriptLimit(:final type, :final message):
        report('Uncaught $type: $message ($name).', isError: true);
      case Error():
        // A bug in the engine must not take the page down with it.
        report('Internal engine error in $name: $error', isError: true);
      default:
        Error.throwWithStackTrace(error, stack);
    }
  }

  var _firingErrorEvent = false;

  /// Fires a cancelable window event for an error nobody caught and reports
  /// it unless a listener called `preventDefault`.
  void _failure(
    String eventName,
    String eventClass,
    Map<String, Object?> properties,
    String message,
  ) {
    var prevented = false;
    if (!_firingErrorEvent) {
      _firingErrorEvent = true;
      try {
        final event = eventTargets.make(
          eventName,
          eventClass: eventClass,
          cancelable: true,
          properties: properties,
        );
        dispatchWindowEvent(event);
        prevented = event.defaultPrevented;
      } finally {
        _firingErrorEvent = false;
      }
    }
    if (!prevented) report(message, isError: true);
  }

  void _uncaught(Object? value) {
    final description = _describeError(value);
    _failure('error', 'ErrorEvent', {
      'message': 'Uncaught $description',
      'error': value,
    }, 'Uncaught $description');
  }

  void _unhandledRejection(Object? reason) => _failure(
    'unhandledrejection',
    'PromiseRejectionEvent',
    {'reason': reason},
    'Uncaught (in promise) ${_describeError(reason)}',
  );

  void _runLater(void Function() action) {
    if (_frozen) {
      _deferred.add(action);
      return;
    }
    _task(callbackBudget, action, name: 'async result');
    onChanged?.call();
  }

  /// Answers the host delivered while the page was frozen, such as a fetch
  /// that was on its way when the page was left, run when it is thawed.
  final List<void Function()> _deferred = [];

  String _describeError(Object? value) {
    if (value is JsErrorObject) {
      final stack = value.lookup('stack');
      if (stack is String && stack.isNotEmpty) return stack;
    }
    return vm.inspect(value, top: false);
  }

  /// Sends a message to the host and the console.
  void report(String message, {required bool isError}) {
    if (isError) _reports++;
    onReport?.call(message, isError: isError);
    _console(isError ? 'error' : 'warn', message);
  }

  void _console(String level, String text) => onConsole?.call(level, text);

  String? _inspectHost(JsObject object) {
    if (object is! JsDomNode) return null;
    final node = object.id;
    final tag = arena.tagAtom[node];
    if (tag == Atoms.text) return '#text "${arena.textOf(node)}"';
    if (tag == Atoms.document) return '#document';
    final buffer = StringBuffer('<${ctx.tagName(node)}');
    final id = arena.attribute(node, Atoms.idAttr);
    if (id != null) buffer.write(' id="$id"');
    final cls = arena.attribute(node, Atoms.classAttr);
    if (cls != null) buffer.write(' class="$cls"');
    buffer.write('>');
    return buffer.toString();
  }

  // ───────────── host interface ─────────────

  /// Whether the next rebase counts the time since the last tick, as for a
  /// page that changed visibility and is ticked by another clock now, unlike
  /// one thawed from the back/forward cache.
  var _rebaseCountsGap = false;
  final Stopwatch _sinceTick = Stopwatch();

  /// The script clock when the page went out of sight, which
  /// [backgroundTick] counts from.
  var _hiddenAtMs = 0.0;

  double get _gapMs => switch (_sinceTick.isRunning) {
    true => _sinceTick.elapsedMicroseconds / 1000,
    false => 0.0,
  };

  void _advanceClock(Duration now) {
    final hostMs = now.inMicroseconds / 1000;
    if (_rebase) {
      _rebase = false;
      final gap = switch (_rebaseCountsGap) {
        true => _gapMs,
        false => 0.0,
      };
      _rebaseCountsGap = false;
      _timeOffset = _virtualMs + gap - hostMs;
    }
    final elapsed = hostMs + _timeOffset;
    if (elapsed > _virtualMs) _virtualMs = elapsed;
    _sinceTick
      ..reset()
      ..start();
  }

  var _mediaChanged = false;

  /// Tells the page that what its media queries see changed (the colour
  /// scheme, say). The next tick re-evaluates every `matchMedia` result and
  /// fires `change` on those that differ, so a page with no timer hears of
  /// it too, and no script runs inside the call that reported the change.
  void mediaEnvironmentChanged() => _mediaChanged = true;

  @override
  bool get needsFrame =>
      !_frozen &&
      !_leaving &&
      (timers.hasWork || observers.hasWork || _mediaChanged);

  @override
  void tick(Duration now) {
    if (_frozen || _leaving) return;
    _advanceClock(now);
    final frameTime = _virtualMs;
    _wake.frame();
    _gate.frame();
    timers.tick(_runTimer, frameTime);
    observers.check();
    _mediaChanged = false;
    window.checkMediaQueries();
  }

  /// Called when a page out of sight sets a timer, so a host that wakes it
  /// only while it has timers starts waking it.
  void Function()? onHiddenTimerSet;

  /// Whether [backgroundTick] has anything to run, now or later.
  bool get hasBackgroundWork =>
      !_frozen && !_leaving && !_disposed && timers.hasTimers;

  void _timerSet() {
    if (!ctx.visible) onHiddenTimerSet?.call();
  }

  /// Runs the timers due [hiddenFor] after the page went out of sight,
  /// without animation frames, observers or media queries, which wait until
  /// the page is shown and ticked by its view again.
  void backgroundTick(Duration hiddenFor) {
    if (_frozen || _leaving || _disposed) return;
    final at = _hiddenAtMs + hiddenFor.inMicroseconds / 1000;
    if (at > _virtualMs) _virtualMs = at;
    _sinceTick
      ..reset()
      ..start();
    _wake.frame();
    timers.runDue(_runTimer);
  }

  void _runTimer(Object? callback, List<Object?> arguments) {
    _task(callbackBudget, () {
      switch (callback) {
        case final JsFunction function:
          vm.callThen(function, vm.globalObject, arguments, _ignore);
        case final String source:
          vm.runScriptThen(source);
      }
    }, name: 'timer');
  }

  late final TaskWake _wake;

  /// Whether timers that are due now, zero delays, `setImmediate`, messages
  /// and the answers of requests, run as soon as the event loop is free, as
  /// in a browser, rather than at the host's next [tick]. A host that draws
  /// frames turns it on; tests that step the clock by hand leave it off.
  bool get runsTasksBetweenFrames => _wake.enabled;

  set runsTasksBetweenFrames(bool value) {
    _wake.enabled = value;
    if (value && timers.hasDue) _wake.wake();
  }

  var _disposed = false;
  PageScripts? _page;

  @override
  void dispose() {
    _disposed = true;
    _gate.clear();
    _page?.cancel();
    modules.close();
    arena.onMutation = null;
    timers.clearAll();
    fonts.dispose();
  }

  /// Loads persisted `localStorage` contents.
  void loadLocalStorage(Map<String, String> items) {
    window.local
      ..clear()
      ..addAll(items);
  }

  Map<String, String> get localStorageItems => window.local;
}

void _ignore(Object? _) {}
