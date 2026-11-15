import 'dart:async';
import 'dart:typed_data';

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/load_milestone.dart';
import 'package:lumide_html_preview/src/session/loader_session.dart';
import 'package:lumide_html_preview/src/session/staged_page.dart';

/// A page whose body is still arriving, as `PreviewSession.reloadStream`
/// was asked for it.
typedef StreamLoad = ({
  HtmlChunkDecoderFactory decoder,
  HtmlDecoder decodeWhole,
  Duration? streamAfter,
  String? entryPath,
  bool resetScroll,
  double? scroll,
  Object? pageKey,
});

/// How a session brings its pages in. This one does all its work on the
/// isolate that shows the page: it parses a page there up to each script the
/// parser waits for and goes on once the script ran, in slices, compiles
/// scripts where they run, waits for a streamed body to end and disposes a
/// page that is left. The engine already slices style, script and layout
/// over frames, so a large page does not hold the editor.
///
/// A host that wants more passes a loader of its own, one per session; its
/// hooks are asked at the points named below and the defaults keep the
/// plain behaviour.
class PageLoader {
  PageLoader();

  /// The session this loader serves, called once when it is made.
  void attach(LoaderSession session) {}

  /// The session is being disposed.
  void dispose() {}

  /// A parse of [html] somewhere else, or `null` to parse it here.
  Future<ParsedHtml?>? parse(String html) => null;

  /// A decode and parse of [bytes] somewhere else, or `null` to decode and
  /// parse them here.
  Future<ParsedHtml?>? parseBytes(Uint8List bytes, HtmlDecoder decode) => null;

  /// Takes over a page whose [body] is still arriving; `false` leaves it
  /// to the session, which loads it once it is all here.
  bool loadStream(Stream<List<int>> body, StreamLoad load) => false;

  /// Whether the loader is still bringing a page in.
  bool get isLoading => false;

  /// Whether [page] waits for more of itself before its first paint.
  bool holdsFirstPaint(StagedPage page) => false;

  /// [page] is on screen now.
  void pageShown(StagedPage page) {}

  /// What brings back the parser of [document] after a script it waited
  /// for, while the loader still parses it; `null` when the loader does not
  /// parse it, as a page parsed on the session's isolate.
  void Function()? parserResumer(FluffyDocument document) => null;

  /// The load in progress is dropped for a newer one.
  void abandon() {}

  /// A new page begins: the files of the last one are forgotten.
  void pageBegins() {}

  /// A load began.
  void loadStarted() {}

  /// The page of the load was parsed, [here] of it on this isolate.
  void parsed(Duration here) {}

  /// The load reached [milestone].
  void milestone(LoadMilestone milestone) {}

  /// Page scripts ran for [spent].
  void scriptRan(Duration spent) {}

  /// The page is about to run script for the first time.
  void scriptsStarting() {}

  /// The page names the script at [address], as a [module] or not.
  void scriptRequested(String address, {required bool module}) {}

  /// A file the page asked for arrived, or failed.
  void fileArrived(String address, String destination) {}

  /// Whether the script at [address] is compiled somewhere else, so it is
  /// not read here.
  bool compilesElsewhere(String address) => false;

  /// A compile of the script at [address] somewhere else, or `null` to
  /// compile it here.
  Future<CompiledScript?>? compile(
    String address,
    Uint8List bytes, {
    required bool module,
    required int lazyThreshold,
  }) => null;

  /// A parse of a stylesheet that arrived, whose text [prepared] gives,
  /// somewhere else so styling the page adopts it; `null` parses it when
  /// the page is styled.
  Future<void>? parseSheetAhead(String? Function() prepared) => null;

  /// The head of the page being staged is [html], its references resolving
  /// against [baseUrl].
  void headRead(String html, String baseUrl) {}

  /// The pointer is over a link to [href].
  void linkHovered(String href) {}

  /// A page of [nextKey] replaces the one on screen, which had everything
  /// it asked for when [idle]: whether the loader took it away whole
  /// through [LoaderSession.detachShown]; otherwise it is disposed.
  bool keepLeavingPage(Object? nextKey, {required bool idle}) => false;
}
