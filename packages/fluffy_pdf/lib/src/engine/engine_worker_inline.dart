import 'package:fluffy_pdf/src/engine/engine_host.dart';
import 'package:fluffy_pdf/src/raster/raster_inbox.dart';

/// Answers calls where there are no isolates: on the web.
final class EngineWorker {
  final EngineHost _host = EngineHost();

  /// Stays empty: without isolates, the GPU draws heavy pages.
  final RasterInbox rasters = RasterInbox();

  /// Answers [call] after giving the page a chance to draw a frame.
  Future<Object?> call(EngineCall call) =>
      Future.delayed(Duration.zero, () => _host.answer(call));
}
