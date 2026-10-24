import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:test/test.dart';

void main() {
  test('battery', () {
    final dom = DomHarness('<html><body></body></html>', baseUrl: 'https://site.test/app/');
    final names = '''performance.mark performance.measure performance.clearMarks performance.clearMeasures performance.getEntries performance.getEntriesByName performance.getEntriesByType performance.toJSON performance.timeOrigin performance.navigation performance.timing performance.clearResourceTimings performance.setResourceTimingBufferSize performance.eventCounts performance.memory performance.addEventListener
PerformanceObserver PerformanceObserver.supportedEntryTypes PerformanceEntry PerformanceMark PerformanceMeasure PerformanceNavigationTiming PerformanceResourceTiming PerformancePaintTiming
ResizeObserver IntersectionObserver MutationObserver IntersectionObserverEntry ResizeObserverEntry MutationRecord
requestIdleCallback cancelIdleCallback queueMicrotask structuredClone requestAnimationFrame cancelAnimationFrame
AbortController AbortSignal AbortSignal.timeout AbortSignal.any AbortSignal.abort AbortSignal.prototype.throwIfAborted
URL URLSearchParams URL.canParse URL.createObjectURL URL.revokeObjectURL URLPattern
TextEncoder TextDecoder TextEncoderStream TextDecoderStream CompressionStream DecompressionStream
Blob File FileReader FileList FormData Headers Request Response fetch
BroadcastChannel MessageChannel MessagePort MessageEvent
matchMedia navigator.clipboard navigator.clipboard.writeText navigator.clipboard.readText navigator.serviceWorker navigator.serviceWorker.register navigator.serviceWorker.getRegistrations navigator.serviceWorker.ready navigator.sendBeacon navigator.userAgentData navigator.userAgent navigator.language navigator.languages navigator.onLine navigator.hardwareConcurrency navigator.deviceMemory navigator.connection navigator.platform navigator.cookieEnabled navigator.maxTouchPoints navigator.vendor navigator.mediaDevices navigator.permissions navigator.permissions.query navigator.storage navigator.storage.estimate navigator.locks navigator.share navigator.geolocation navigator.webdriver navigator.doNotTrack navigator.getBattery navigator.mediaSession navigator.credentials navigator.wakeLock navigator.vibrate navigator.plugins navigator.mimeTypes navigator.pdfViewerEnabled navigator.appVersion navigator.product navigator.userActivation
history.pushState history.replaceState history.back history.forward history.go history.length history.state history.scrollRestoration
location.href location.assign location.replace location.reload location.origin location.hash location.ancestorOrigins location.toString
CSS CSS.supports CSS.escape CSS.registerProperty CSS.px CSS.paintWorklet CSS.highlights Highlight
Intl.DateTimeFormat Intl.NumberFormat Intl.PluralRules Intl.RelativeTimeFormat Intl.Collator Intl.ListFormat Intl.Segmenter Intl.DisplayNames Intl.Locale Intl.getCanonicalLocales Intl.supportedValuesOf Intl.DurationFormat
screen screen.width screen.orientation screen.colorDepth visualViewport visualViewport.width visualViewport.addEventListener
customElements crypto crypto.getRandomValues crypto.randomUUID crypto.subtle crypto.subtle.digest
atob btoa escape unescape encodeURIComponent
getSelection document.getSelection
Worker SharedWorker WebSocket EventSource XMLHttpRequest
indexedDB IDBKeyRange caches Notification Image Audio Option HTMLElement HTMLImageElement HTMLCanvasElement OffscreenCanvas ImageData ImageBitmap createImageBitmap DOMParser XMLSerializer DOMException DOMRect DOMRectReadOnly DOMPoint DOMMatrix DOMTokenList NodeList HTMLCollection NamedNodeMap Event CustomEvent KeyboardEvent MouseEvent PointerEvent TouchEvent FocusEvent InputEvent WheelEvent UIEvent AnimationEvent TransitionEvent ErrorEvent PromiseRejectionEvent ProgressEvent StorageEvent HashChangeEvent PopStateEvent PageTransitionEvent CloseEvent SubmitEvent ClipboardEvent DragEvent DataTransfer CompositionEvent BeforeUnloadEvent
reportError onerror onunhandledrejection addEventListener dispatchEvent setImmediate clearImmediate
globalThis.WeakRef FinalizationRegistry WeakMap Symbol.asyncIterator Atomics SharedArrayBuffer WebAssembly
ReadableStream WritableStream TransformStream ReadableStreamDefaultReader CountQueuingStrategy
document.fonts document.fonts.ready document.fonts.load FontFace document.timeline document.visibilityState document.hidden document.hasFocus document.readyState document.referrer document.cookie document.currentScript document.scrollingElement document.documentElement.scrollTop document.elementFromPoint document.elementsFromPoint document.createRange document.createTreeWalker document.createNodeIterator document.execCommand document.adoptedStyleSheets document.startViewTransition document.activeElement document.designMode document.title document.domain document.compatMode document.characterSet document.contentType document.lastModified document.implementation document.implementation.createHTMLDocument document.createEvent document.styleSheets document.querySelectorAll document.body.animate document.body.getAnimations document.body.attachShadow document.body.closest document.body.matches document.body.checkVisibility document.body.scrollIntoView document.body.requestFullscreen document.body.insertAdjacentHTML document.body.setHTMLUnsafe document.body.getRootNode document.body.after document.body.replaceChildren document.body.togglePopover document.body.showPopover document.body.inert document.body.focus document.body.setPointerCapture document.body.getBoundingClientRect document.body.getClientRects document.body.computedStyleMap document.body.attributeStyleMap document.body.ariaLabel document.body.dataset document.body.isContentEditable document.body.innerText document.body.outerHTML
trustedTypes TrustedHTML Sanitizer scheduler scheduler.postTask scheduler.yield isSecureContext crossOriginIsolated origin name length closed opener frameElement parent postMessage structuredClone alert confirm prompt find getMatchedCSSRules requestFileSystem
ScrollTimeline ViewTimeline Animation KeyframeEffect AnimationTimeline DocumentTimeline CSSStyleSheet CSSStyleDeclaration CSSRule CSSMediaRule CSSKeyframesRule CSSStyleRule StyleSheet MediaQueryList MediaQueryListEvent CSSStyleValue CSSUnitValue CSSTransition
getComputedStyle Navigator Location History Screen Performance Window Document Node Element Text Comment DocumentFragment ShadowRoot HTMLTemplateElement HTMLSlotElement HTMLFormElement HTMLInputElement HTMLSelectElement HTMLTextAreaElement HTMLButtonElement HTMLAnchorElement HTMLScriptElement HTMLStyleElement HTMLLinkElement HTMLIFrameElement HTMLVideoElement HTMLAudioElement HTMLMediaElement HTMLDialogElement HTMLDetailsElement HTMLTableElement HTMLElement SVGElement SVGSVGElement SVGPathElement
EventTarget AbortError DOMStringList Selection Range StaticRange AbstractRange TreeWalker NodeFilter NodeIterator XPathResult XPathEvaluator Attr CharacterData ProcessingInstruction CDATASection DocumentType HTMLDocument XMLDocument
VideoFrame AudioContext webkitAudioContext speechSynthesis SpeechSynthesisUtterance Gamepad RTCPeerConnection MediaRecorder MediaSource MediaStream Touch ontouchstart Option
PushManager PaymentRequest PublicKeyCredential TaskController Scheduler BarcodeDetector ReportingObserver EyeDropper LaunchQueue Lock LockManager WebTransport CookieStore cookieStore navigation Navigation NavigateEvent CloseWatcher ViewTransition CSSLayerBlockRule CSSContainerRule CSSScopeRule CSSSupportsRule CSSImportRule CSSFontFaceRule CSSPageRule CSSNamespaceRule CSSCounterStyleRule CSSPropertyRule CSSConditionRule CSSGroupingRule CSSRuleList MediaList StylePropertyMap
'''.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toSet();
    final missing = <String>[];
    for (final n in names) {
      final r = dom.run('(function(){ try { return typeof ($n); } catch (e) { return "throw"; } })()');
      if ('$r' == 'undefined' || '$r' == 'throw') missing.add(n);
    }
    print(missing.join(' '));
  });
}
