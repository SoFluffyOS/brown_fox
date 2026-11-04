import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_css/fluffy_css.dart';
import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';

/// A parsed document with a script runtime on a fake clock, no rendering,
/// with the optional API groups a test names.
final class DomHarness {
  DomHarness(
    String html, {
    Map<String, String> scripts = const {},
    String baseUrl = 'about:blank',
    List<ScriptExtension> extensions = const [],
  }) {
    Interpreter.checkFrames = true;
    arena = DocumentArena(AtomTable());
    parsed = HtmlParser(arena).parse(StringSourceText(html));
    styles = StyleEngine(arena);
    for (final node in parsed.styleNodes) {
      styles.addAuthorSheet(arena.textContent(node));
    }
    styles.resolveAll();
    runtime = ScriptRuntime(
      arena: arena,
      environment: environment,
      styles: styles,
      clock: () => now,
      baseUrl: baseUrl,
      extensions: extensions,
    );
    runtime.resolveScript = (src) => scripts[src];
    runtime.onConsole = (level, text) => logs.add(text);
    runtime.onReport = (message, {required isError}) => reports.add(message);
    runtime.onChanged = () => mutations++;
    runtime.onStyleSheetsChanged = _reloadStyleSheets;
    arena.clearDirty();
  }

  late final DocumentArena arena;
  late final HtmlParseResult parsed;
  late final StyleEngine styles;
  late final ScriptRuntime runtime;
  final HeadlessEnvironment environment = HeadlessEnvironment();
  final List<String> logs = [];
  final List<String> reports = [];
  double now = 0;
  var mutations = 0;

  Interpreter get vm => runtime.vm;

  /// Reads every `<style>` again after a script changed one, at once, the
  /// way a host does before its next frame.
  void _reloadStyleSheets() {
    runtime.flushStyleSheets();
    styles.clearAuthorSheets();
    for (var node = 0; node < arena.length; node++) {
      final isStyle =
          arena.isElement(node) &&
          arena.tagAtom[node] == Atoms.style &&
          arena.isInside(node, 0) &&
          !runtime.styleSheetDisabled(node);
      if (isStyle) styles.addAuthorSheet(arena.textContent(node));
    }
    runtime.adoptedStyleText().forEach(styles.addAuthorSheet);
    styles.resolveAll();
  }

  /// Runs the document's own scripts, then its load events.
  DomHarness load() {
    runtime.runDocument(parsed);
    return this;
  }

  /// Runs [source] and returns the global `result`.
  Object? run(String source) {
    runtime.runScript(source);
    final value = vm.globalObject.lookup('result');
    if (identical(value, missing)) return undefined;
    return value;
  }

  String show(String source) => vm.inspect(run(source), top: false);

  /// Moves the clock forward and runs what is due.
  void advance(double milliseconds) {
    now += milliseconds;
    runtime.tick(Duration(milliseconds: now.toInt()));
  }

  int byId(String id) => arena.elementById(arena.atoms.intern(id));

  /// Delivers an event the way the interaction controller does.
  void dispatch(
    String type,
    int target, {
    bool bubbles = true,
    String key = '',
  }) {
    final event = DomEvent(
      arena.atoms.intern(type),
      target,
      bubbles: bubbles,
      key: key,
    );
    runtime.dispatchEvent(event);
    // The controller tells light dismiss about the buttons itself.
    switch (type) {
      case 'mousedown':
        runtime.pointerPressed(target, primary: true, x: 0, y: 0);
      case 'mouseup':
        runtime.pointerReleased(target, primary: true, x: 0, y: 0);
    }
  }
}
