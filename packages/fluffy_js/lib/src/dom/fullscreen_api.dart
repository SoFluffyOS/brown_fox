import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/src/dom/dom_context.dart';
import 'package:fluffy_js/src/dom/dom_exception.dart';
import 'package:fluffy_js/src/dom/window_api.dart';
import 'package:fluffy_js/src/vm/interpreter.dart';
import 'package:fluffy_js/src/vm/values.dart';

/// The Fullscreen API: `element.requestFullscreen()`, `document.exitFullscreen()`,
/// `document.fullscreenElement` and the `fullscreenchange` event. The host
/// decides whether and how the window goes fullscreen; the page gets the
/// element styled by `:fullscreen` while it is.
final class FullscreenApi {
  FullscreenApi(
    this.ctx,
    this.exceptions, {
    required this.window,
    required this.runLater,
    required this.dispatchChange,
  });

  final DomContext ctx;
  final DomExceptionApi exceptions;

  /// The window whose user gestures a request needs.
  final WindowApi window;

  /// Runs what a host answer settles, inside a task of the page.
  final void Function(void Function() action) runLater;

  /// Fires `fullscreenchange` at an element; it bubbles to the document.
  final void Function(int node) dispatchChange;

  Interpreter get vm => ctx.vm;
  DocumentArena get arena => ctx.arena;

  var _element = DocumentArena.noNode;

  /// The element shown fullscreen, or [DocumentArena.noNode].
  int get element => _element;

  void install() {
    final document = ctx.documentProto;
    for (final name in const ['fullscreenElement', 'webkitFullscreenElement']) {
      vm.accessor(document, name, (_, _) {
        if (_element == DocumentArena.noNode) return null;
        return ctx.wrap(_element);
      });
    }
    for (final name in const ['fullscreen', 'webkitIsFullScreen']) {
      vm.accessor(document, name, (_, _) => _element != DocumentArena.noNode);
    }
    for (final name in const ['fullscreenEnabled', 'webkitFullscreenEnabled']) {
      vm.accessor(document, name, (_, _) => ctx.environment.supportsFullscreen);
    }
    for (final name in const ['exitFullscreen', 'webkitExitFullscreen']) {
      vm.method(document, name, (_, _) => _exit());
    }
    for (final name in const [
      'requestFullscreen',
      'webkitRequestFullscreen',
    ]) {
      vm.method(ctx.elementProto, name, (thisValue, _) {
        final node = ctx.unwrap(thisValue);
        if (node == DocumentArena.noNode) {
          vm.throwError('TypeError', 'Illegal invocation');
        }
        return _request(node);
      });
    }
  }

  JsPromise _rejected(String message) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, vm.makeError('TypeError', message));
    return promise;
  }

  JsPromise _request(int node) {
    if (!ctx.environment.supportsFullscreen) {
      return _rejected('Fullscreen is not supported');
    }
    if (!window.hasTransientActivation && _element == DocumentArena.noNode) {
      return _rejected('API can only be initiated by a user gesture.');
    }
    if (node == _element) return vm.promiseResolveValue(undefined);
    if (_element != DocumentArena.noNode) {
      _show(node);
      return vm.promiseResolveValue(undefined);
    }
    final promise = vm.newPromise();
    ctx.environment
        .setFullscreen(on: true)
        .then(
          (entered) => runLater(() {
            if (!entered) {
              vm.rejectPromise(
                promise,
                vm.makeError('TypeError', 'fullscreen error'),
              );
              return;
            }
            _show(node);
            vm.resolvePromise(promise, undefined);
          }),
          onError: (Object _) => runLater(
            () => vm.rejectPromise(
              promise,
              vm.makeError('TypeError', 'fullscreen error'),
            ),
          ),
        );
    return promise;
  }

  JsPromise _exit() {
    if (_element == DocumentArena.noNode) {
      return _rejected('Document not active');
    }
    final promise = vm.newPromise();
    void done() => runLater(() {
      _clear();
      vm.resolvePromise(promise, undefined);
    });
    ctx.environment
        .setFullscreen(on: false)
        .then((_) => done(), onError: (Object _) => done());
    return promise;
  }

  /// The host left fullscreen by itself, as Esc does: the page is told as if
  /// it had called `exitFullscreen`.
  void hostLeft() {
    final was = _element;
    if (was == DocumentArena.noNode) return;
    // The state goes at once, so a request that follows is not taken for a
    // second element; the event waits for the page to be able to run it.
    _mark(was, on: false);
    _element = DocumentArena.noNode;
    runLater(() => dispatchChange(was));
  }

  void _show(int node) {
    _mark(_element, on: false);
    _element = node;
    _mark(node, on: true);
    dispatchChange(node);
  }

  void _clear() {
    final was = _element;
    if (was == DocumentArena.noNode) return;
    _mark(was, on: false);
    _element = DocumentArena.noNode;
    dispatchChange(was);
  }

  void _mark(int node, {required bool on}) {
    if (node == DocumentArena.noNode) return;
    switch (on) {
      case true:
        // Styled first, so rules waiting on the state cannot be missed by an
        // element whose style is still being put off.
        ctx.styles?.styleOf(node);
        arena.stateFlags[node] |= StateFlags.fullscreen;
      case false:
        arena.stateFlags[node] &= ~StateFlags.fullscreen;
    }
    arena.markDirty(node, DirtyFlags.style);
    arena.markDirty(node, DirtyFlags.paint);
    ctx.environment.requestUpdate();
  }
}
