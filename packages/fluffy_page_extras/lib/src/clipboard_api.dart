import 'package:fluffy_js/fluffy_js.dart';

/// `navigator.clipboard`: the async clipboard over the host's
/// [HostServices.clipboard]. Writes need a user gesture; without a host the
/// clipboard takes writes and answers reads with an empty string, as a page
/// in a harness sees it.
final class ClipboardApi {
  ClipboardApi(
    this.ctx,
    this.targets,
    this.exceptions, {
    required this.host,
    required this.window,
    required this.runLater,
  });

  final DomContext ctx;
  final EventTargets targets;
  final DomExceptionApi exceptions;

  /// The window whose user gestures gate the clipboard.
  final WindowApi window;

  /// Runs what a host answer settles, inside a task of the page.
  final void Function(void Function() action) runLater;

  /// Where the host's clipboard is, read when a call comes in so a host can
  /// set it after the page started.
  final HostServices host;

  Interpreter get vm => ctx.vm;

  JsPromise _rejected(String name, String message) {
    final promise = vm.newPromise();
    vm.rejectPromise(promise, exceptions.make(name, message));
    return promise;
  }

  JsPromise _resolved(Object? value) => vm.promiseResolveValue(value);

  /// A promise settled when [answer] completes: with what [value] makes of
  /// it, or rejected with `NotAllowedError` [denied] when it fails or
  /// [refusal] says it is a refusal.
  JsPromise _fromHost<T>(
    Future<T> answer,
    Object? Function(T result) value,
    String denied, {
    bool Function(T result)? refusal,
  }) {
    final promise = vm.newPromise();
    void reject() => runLater(
      () =>
          vm.rejectPromise(promise, exceptions.make('NotAllowedError', denied)),
    );
    answer.then((result) {
      if (refusal != null && refusal(result)) {
        reject();
        return;
      }
      runLater(() => vm.resolvePromise(promise, value(result)));
    }, onError: (Object _) => reject());
    return promise;
  }

  void install() {
    final navigator = vm.globalObject.lookup('navigator');
    if (navigator is! JsObject) return;
    final proto = JsObject(targets.proto)..hidesFromEnumeration = true;
    vm.defineConstructor(
      'Clipboard',
      proto,
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
      (_, _) => vm.throwError('TypeError', 'Illegal constructor'),
    );
    final clipboard = JsEventTarget(proto);
    navigator.put('clipboard', clipboard);
    vm.method(clipboard, 'writeText', (_, args) {
      final text = vm.toStringValue(argAt(args, 0));
      final access = host.clipboard;
      if (access == null) return _resolved(undefined);
      if (!window.hasTransientActivation) {
        return _rejected(
          'NotAllowedError',
          "Failed to execute 'writeText' on 'Clipboard': Write permission denied.",
        );
      }
      return _fromHost(
        access.writeText(text),
        (_) => undefined,
        "Failed to execute 'writeText' on 'Clipboard': Write permission denied.",
      );
    }, arity: 1);
    vm.method(clipboard, 'readText', (_, _) {
      final access = host.clipboard;
      if (access == null) return _resolved('');
      return _fromHost(
        access.readText(userGesture: window.hasTransientActivation),
        (text) => text,
        "Failed to execute 'readText' on 'Clipboard': Read permission denied.",
        refusal: (text) => text == null,
      );
    });
    vm.method(clipboard, 'write', (_, _) => _resolved(undefined));
    vm.method(clipboard, 'read', (_, _) => _resolved(vm.newArray()));
  }
}
