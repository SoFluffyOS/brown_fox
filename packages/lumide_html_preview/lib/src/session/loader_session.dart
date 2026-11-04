import 'dart:typed_data';

import 'package:fluffy_html/fluffy_html.dart';
import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:lumide_html_preview/src/session/detached_page.dart';
import 'package:lumide_html_preview/src/session/load_ticket.dart';
import 'package:lumide_html_preview/src/session/preview_images.dart';
import 'package:lumide_html_preview/src/session/remote_resources.dart';
import 'package:lumide_html_preview/src/session/staged_page.dart';

/// Fills the document of a page being staged and returns the addresses of
/// the files its first paint waits for besides its stylesheets.
typedef StageFill =
    List<String> Function(
      FluffyDocument document,
      PreviewImages images,
      String baseUrl,
    );

/// What a session lets its [PageLoader] do: begin and stage a page it
/// brings in itself, grow the page on screen as more of it is parsed, and
/// take the page on screen away whole or show one again.
abstract interface class LoaderSession {
  String get entryPath;
  bool get isRemoteDocument;

  /// What relative references of the page on screen resolve against.
  String get baseUrl;

  /// What the host named the page on screen by.
  Object? get pageKey;

  /// The page on screen, once one is.
  FluffyDocument? get shownDocument;

  /// The script engine of the page on screen, once it has one.
  ScriptRuntime? get shownRuntime;

  /// The page's file cache, for a session that reaches the web.
  RemoteResources? get remote;

  /// Files asked for and files that came in, for the page loading.
  ({int requested, int arrived}) get files;

  /// The web address [reference] stands for against [from], or the page's
  /// base address; `null` for a local file.
  String? remoteUrl(String reference, String? from);

  /// Starts the download of a file the page names, a font's too, and
  /// returns its web address; `null` for a local file.
  String? requestFile(
    String reference,
    String baseUrl, {
    required String destination,
  });

  /// Begins a load that replaces the page on screen, as `reload` does.
  LoadTicket beginLoad({
    String? entryPath,
    bool resetScroll = false,
    double? scroll,
    Object? pageKey,
  });

  /// Whether no newer load replaced [ticket]'s.
  bool isCurrent(LoadTicket ticket);

  /// Loads a page whose body is all here, as `reloadBytes` does.
  void loadBytes(Uint8List bytes, HtmlDecoder decode, LoadTicket ticket);

  /// Makes a page of [text], whose document [fill] parses, and requests its
  /// files; [show] shows it.
  StagedPage stage(String text, LoadTicket ticket, {required StageFill fill});

  /// Shows [page] now when what its first paint waits for is in, or once it
  /// is.
  void show(StagedPage page);

  /// Shows [page] if it still waits and what its first paint waits for is
  /// in now.
  void reconsider(StagedPage page);

  /// Whether [document] is the page on screen.
  bool isShown(FluffyDocument document);

  /// The page on screen grew from [first] on: [scripts] and [sheets] are
  /// among its new nodes.
  void grew(
    FluffyDocument document, {
    required int first,
    required List<int> scripts,
    required List<int> sheets,
  });

  /// Takes the title of [document] if it has one now, and tells whether it
  /// does.
  bool retitle(FluffyDocument document);

  /// The parse of the page on screen ended.
  void parsingDone({required bool declarativeShadow});

  /// Takes the page on screen away with its scripts frozen, leaving none
  /// shown; `null` when it cannot be taken whole.
  DetachedPage? detachShown();

  /// Shows [page] again in place of the page on screen, as back and forward
  /// do; a load waiting to be shown is dropped.
  void restore(DetachedPage page);
}
