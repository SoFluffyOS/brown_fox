import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:fluffy_storage/fluffy_storage.dart';

/// Every optional web API group, for a host that wants its pages to have
/// them all; pass it as `PreviewSession.extensions`.
const List<ScriptExtension> allScriptExtensions = [
  NetExtension(),
  StorageExtension(),
];
