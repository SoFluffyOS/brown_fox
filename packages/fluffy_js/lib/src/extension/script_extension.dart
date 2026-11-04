import 'package:fluffy_js/src/extension/script_realm.dart';

/// A group of web APIs a host may add to a page's script world, such as
/// sockets or IndexedDB. A page whose host leaves it out finds those APIs
/// absent, as in a browser that lacks them, and takes its fallback path.
abstract interface class ScriptExtension {
  /// Defines the group's globals and prototype members in [realm]. It runs
  /// once per page, after the built-in APIs and before interfaces are
  /// tagged, so its constructors are tagged like the built-in ones.
  void install(ScriptRealm realm);
}
