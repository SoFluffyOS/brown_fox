import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_page_extras/src/clipboard_api.dart';
import 'package:fluffy_page_extras/src/compression/compression.dart';
import 'package:fluffy_page_extras/src/fullscreen_api.dart';
import 'package:fluffy_page_extras/src/view_transition_api.dart';

/// The Fullscreen API, view transitions, `navigator.clipboard` and
/// `CompressionStream`/`DecompressionStream`. The host reaches the
/// clipboard through [ClipboardApi] and tells [FullscreenApi] when the
/// window leaves fullscreen, both found with `ScriptRuntime.extension`.
final class PageExtrasExtension implements ScriptExtension {
  const PageExtrasExtension();

  @override
  void install(ScriptRealm realm) {
    final ctx = realm.ctx;
    final arena = ctx.arena;
    ViewTransitionApi(ctx, realm.exceptions, realm.timers).install();
    CompressionStreams(ctx, realm.network.writers).install();
    final clipboard = ClipboardApi(
      ctx,
      realm.eventTargets,
      realm.exceptions,
      window: realm.window,
      runLater: realm.runLater,
    )..install();
    final fullscreen = FullscreenApi(
      ctx,
      realm.exceptions,
      window: realm.window,
      runLater: realm.runLater,
      dispatchChange: (node) => realm.dispatchEvent(
        DomEvent(arena.atoms.intern('fullscreenchange'), node, bubbles: true),
      ),
    )..install();
    _shadowRootFullscreen(realm);
    realm
      ..provide(clipboard)
      ..provide(fullscreen);
  }

  /// `ShadowRoot.fullscreenElement`: no element inside a shadow tree is
  /// shown fullscreen on its own.
  void _shadowRootFullscreen(ScriptRealm realm) {
    final vm = realm.vm;
    final shadowRoot = vm.globalObject.lookup('ShadowRoot');
    if (shadowRoot is! JsObject) return;
    final proto = shadowRoot.getOwn('prototype');
    if (proto is! JsObject) return;
    vm.accessor(proto, 'fullscreenElement', (_, _) => null);
  }
}
