import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_page_extras/fluffy_page_extras.dart';
import 'package:fluffy_storage/fluffy_storage.dart';
import 'package:fluffy_workers/fluffy_workers.dart';

/// Every optional web API group, as Chrome has them all, for the tools that
/// compare pages with Chrome.
const List<ScriptExtension> allScriptExtensions = [
  NetExtension(),
  StorageExtension(),
  WorkersExtension(),
  PageExtrasExtension(),
];
