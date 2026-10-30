/// What asked a document for a layout pass.
enum LayoutTrigger {
  /// A frame of the view, laying out what is in sight and a margin past it.
  frame,

  /// A pump with no view, laying out the whole page.
  whole,

  /// Idle time laying out past what the last pass reached.
  ahead,

  /// A script's geometry read.
  read,
}

/// Layout passes of a document since it was parsed, by what asked for them:
/// how many ran, how long they took, how many blocks they laid out and how
/// many they found clean and kept. A load that lays the same boxes out
/// again and again shows here as many blocks laid out for few nodes.
final class LayoutTally {
  final List<int> _passes = List.filled(LayoutTrigger.values.length, 0);
  final List<int> _micros = List.filled(LayoutTrigger.values.length, 0);
  final List<int> _laidOut = List.filled(LayoutTrigger.values.length, 0);
  final List<int> _reused = List.filled(LayoutTrigger.values.length, 0);

  /// Adds a pass that [trigger] asked for.
  void record(
    LayoutTrigger trigger, {
    required int micros,
    required int laidOut,
    required int reused,
  }) {
    final index = trigger.index;
    _passes[index]++;
    _micros[index] += micros;
    _laidOut[index] += laidOut;
    _reused[index] += reused;
  }

  /// Passes [trigger] asked for.
  int passes(LayoutTrigger trigger) => _passes[trigger.index];

  /// Time in microseconds of the passes [trigger] asked for.
  int micros(LayoutTrigger trigger) => _micros[trigger.index];

  /// Blocks the passes [trigger] asked for laid out.
  int laidOut(LayoutTrigger trigger) => _laidOut[trigger.index];

  /// Blocks the passes [trigger] asked for found clean and kept.
  int reused(LayoutTrigger trigger) => _reused[trigger.index];

  /// Every pass, whatever asked for it.
  int get totalPasses => _sum(_passes);

  /// Every block laid out, whatever asked for it.
  int get totalLaidOut => _sum(_laidOut);

  /// Every block found clean, whatever asked for it.
  int get totalReused => _sum(_reused);

  static int _sum(List<int> values) => values.fold(0, (sum, v) => sum + v);

  /// Starts counting again, as for a new document.
  void reset() {
    _passes.fillRange(0, _passes.length, 0);
    _micros.fillRange(0, _micros.length, 0);
    _laidOut.fillRange(0, _laidOut.length, 0);
    _reused.fillRange(0, _reused.length, 0);
  }

  @override
  String toString() {
    final parts = [
      for (final trigger in LayoutTrigger.values)
        if (passes(trigger) > 0)
          '${trigger.name} ${passes(trigger)} passes '
              '${(micros(trigger) / 1000).toStringAsFixed(1)} ms '
              '${laidOut(trigger)} laid out ${reused(trigger)} kept',
    ];
    return 'LayoutTally(${parts.join(', ')})';
  }
}
