import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:fluffy_workers/fluffy_workers.dart';

/// Every optional web API group, for a host that wants its pages to have
/// them all; pass it as `PreviewSession.extensions`.
const List<ScriptExtension> allScriptExtensions = [
  NetExtension(),
  StorageExtension(),
  WorkersExtension(),
  PageExtrasExtension(),
];
