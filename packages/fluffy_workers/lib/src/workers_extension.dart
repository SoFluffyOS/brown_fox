import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_workers/src/channel_messaging.dart';
import 'package:fluffy_workers/src/worker_api.dart';

/// `Worker`, `MessageChannel`, `MessagePort` and `BroadcastChannel`.
/// `window.postMessage` is the page's own and stays without it.
final class WorkersExtension implements ScriptExtension {
  const WorkersExtension();

  @override
  void install(ScriptRealm realm) {
    final network = realm.network;
    WorkerApi(
      realm.ctx,
      realm.eventTargets,
      network.fetch,
      network.data,
    ).install();
    ChannelMessaging(realm.ctx, realm.eventTargets).install();
  }
}
